
module simt_top #(
    parameter STACK_DEPTH          = 8,
    parameter DATA_MEM_WORDS       = 256,
    parameter ENABLE_EFFICIENCY_DIV = 1,
    parameter IMEM_INIT_FILE       = "",
    parameter BRANCH_METADATA_FILE = "build/metadata/simt_branch_metadata.mem",
    parameter JOIN_METADATA_FILE   = "build/metadata/simt_join_metadata.mem"
) (
    input wire clk,
    input wire reset,

    output wire [31:0] current_pc,
    output wire [31:0] instruction,
    output wire [7:0] thread_mask,

    output wire [7:0] predicate_mask,
    output wire branch_instr,
    output wire divergence,
    output wire split,
    output wire stack_push,
    output wire stack_pop,

    output wire [63:0] total_cycles,
    output wire [63:0] useful_lane_cycles,
    output wire [63:0] masked_lane_cycles,
    output wire [31:0] efficiency_percent,
    output reg halted,
    output reg illegal_instruction
);

    reg [7:0] thread_mask_reg;

    // Global kernel termination and sticky illegal/unsupported-instruction fault.
    // The PC is held combinationally on the faulting cycle below;
    // these status flags remain asserted until reset.
    wire unsupported_instruction;
    wire fault_illegal;
    wire stack_overflow;
    wire ebreak;

    always @(posedge clk) begin
        if (reset) begin
            halted              <= 1'b0;
            illegal_instruction <= 1'b0;
        end
        else if (!halted) begin
            if (fault_illegal) begin
                halted              <= 1'b1;
                illegal_instruction <= 1'b1;
            end
            else if (ebreak || stack_overflow) begin
                halted <= 1'b1;
            end
        end
    end

    wire [31:0] control_next_pc;
    // Alias retained for hierarchical inspection by kernel/integration testbenches.
    wire [31:0] next_pc;
    wire [7:0] control_next_mask;

    assign next_pc = control_next_pc;

    // --------------------------------------------------------
    // SHARED FRONTEND
    // --------------------------------------------------------

    simt_frontend #(
        .IMEM_INIT_FILE(IMEM_INIT_FILE)
    ) frontend (
        .clk(clk),
        .reset(reset),
        .next_pc(control_next_pc),
        .current_pc(current_pc),
        .instruction(instruction)
    );

    // --------------------------------------------------------
    // DECODER
    // --------------------------------------------------------

    wire [4:0] rs1;
    wire [4:0] rs2;
    wire [4:0] rd;

    wire [31:0] immediate;
    wire [3:0] instr_type;
    wire [4:0] alu_control;

    wire reg_write;
    wire mem_read;
    wire mem_write;

    wire branch;
    wire jump;
    wire jalr;

    wire [2:0] mem_type;

    wire tmc;
    wire split_instr;
    wire join_instr;
    wire lane_id_instr;

    wire fence;
    wire ecall;
    wire illegal;

    simt_decoder decoder (
        .instruction(instruction),
        .rs1(rs1),
        .rs2(rs2),
        .rd(rd),
        .immediate(immediate),
        .instr_type(instr_type),
        .alu_control(alu_control),
        .reg_write(reg_write),
        .mem_read(mem_read),
        .mem_write(mem_write),
        .branch(branch),
        .jump(jump),
        .jalr(jalr),
        .mem_type(mem_type),
        .tmc(tmc),
        .split(split_instr),
        .join_instr(join_instr),
        .lane_id_instr(lane_id_instr),
        .fence(fence),
        .ecall(ecall),
        .ebreak(ebreak),
        .illegal(illegal)
    );

    // Word-aligned LW and SW are supported end-to-end via the scratchpad data memory.
    wire is_lw;
    wire is_sw;
    wire unsupported_mem;

    assign is_lw = mem_read && (mem_type == 3'b010);
    assign is_sw = mem_write && (mem_type == 3'b010);
    assign unsupported_mem = (mem_read && !is_lw) || (mem_write && !is_sw);

    // Instructions decoded by simt_decoder but not implemented end-to-end in simt_top.
    assign unsupported_instruction =
        unsupported_mem ||
        jump ||
        jalr ||
        (instr_type == 4'd4) || // TYPE_U (lui, auipc)
        tmc ||
        split_instr ||
        fence ||
        ecall;

    assign fault_illegal = illegal || unsupported_instruction;

    assign branch_instr = branch && !halted && !fault_illegal;

    wire [2:0] branch_type;
    assign branch_type = instruction[14:12];

    // --------------------------------------------------------
    // SHARED EIGHT-LANE DATAPATH
    // --------------------------------------------------------

    wire [31:0] lane_result [0:7];
    wire [31:0] lane_rs1_data [0:7];
    wire [31:0] lane_rs2_data [0:7];
    wire [31:0] lane_mem_read_data [0:7];

    wire lane_alu_src_imm;
    // TYPE_I (ALU/LW) and TYPE_S (SW) both add immediate to rs1 for effective address/operand.
    assign lane_alu_src_imm = (instr_type == 4'd1) || (instr_type == 4'd2);

    wire core_reg_write;
    wire core_lane_id_write;

    assign core_reg_write =
        !halted &&
        !ebreak &&
        !fault_illegal &&
        reg_write &&
        !branch &&
        !join_instr &&
        !split_instr &&
        !tmc &&
        !lane_id_instr;

    assign core_lane_id_write =
        !halted &&
        !ebreak &&
        !fault_illegal &&
        lane_id_instr;

    simt_core core (
        .clk(clk),
        .reset(reset),
        .rs1(rs1),
        .rs2(rs2),
        .rd(rd),
        .alu_control(alu_control[3:0]), // simt_decoder emits ALU_ADD..ALU_AND (0..9)
        .alu_src_imm(lane_alu_src_imm),
        .immediate(immediate),
        .reg_write(core_reg_write),
        .lane_id_write(core_lane_id_write),
        .mem_to_reg(is_lw && !halted && !fault_illegal),
        .lane_mem_read_data(lane_mem_read_data),
        .thread_mask(thread_mask_reg),
        .lane_result(lane_result),
        .lane_rs1_data(lane_rs1_data),
        .lane_rs2_data(lane_rs2_data)
    );

    // --------------------------------------------------------
    // PER-LANE BRANCH COMPARISON
    // --------------------------------------------------------

    simt_branch_compare branch_compare (
        .rs1_data(lane_rs1_data),
        .rs2_data(lane_rs2_data),
        .branch_type(branch_type),
        .predicate_mask(predicate_mask)
    );

    // --------------------------------------------------------
    // COMPILER-GENERATED IPDOM + JOIN LOOKUP
    // --------------------------------------------------------

    wire [31:0] reconvergence_pc;
    wire metadata_found;

    wire [31:0] join_owner_branch_pc;
    wire [31:0] join_reconvergence_pc;
    wire join_metadata_found;

    simt_ipdom_lookup #(
        .BRANCH_METADATA_FILE(BRANCH_METADATA_FILE),
        .JOIN_METADATA_FILE(JOIN_METADATA_FILE)
    ) ipdom_lookup (
        .branch_pc(current_pc),
        .reconvergence_pc(reconvergence_pc),
        .metadata_found(metadata_found),

        .join_pc(current_pc),
        .join_owner_branch_pc(join_owner_branch_pc),
        .join_reconvergence_pc(join_reconvergence_pc),
        .join_metadata_found(join_metadata_found)
    );

    // --------------------------------------------------------
    // CFG / BRANCH CONTROL
    // --------------------------------------------------------

    wire [31:0] taken_pc;
    wire [31:0] deferred_pc;

    wire branch_taken;
    wire branch_fallthrough;

    wire cfg_divergence;
    wire cfg_split;

    simt_cfg_controller cfg_controller (
        .current_pc(current_pc),
        .branch_immediate(immediate),
        .thread_mask(thread_mask_reg),
        .predicate_mask(predicate_mask),
        .branch_instr(branch && !halted && !fault_illegal),
        .reconvergence_pc(reconvergence_pc),
        .taken_pc(taken_pc),
        .deferred_pc(deferred_pc),
        .divergence(cfg_divergence),
        .branch_taken(branch_taken),
        .branch_fallthrough(branch_fallthrough),
        .split(cfg_split)
    );

    // --------------------------------------------------------
    // DIVERGENCE CONTROLLER + IPDOM STACK
    // --------------------------------------------------------

    wire [7:0] divergence_next_mask;
    wire [31:0] divergence_next_pc;

    // --------------------------------------------------------
    // SHARED SCRATCHPAD DATA MEMORY (WORD-ALIGNED LW / SW)
    // --------------------------------------------------------

    wire data_mem_write;
    assign data_mem_write =
        is_sw &&
        !halted &&
        !ebreak &&
        !fault_illegal &&
        !stack_overflow;

    simt_data_memory #(
        .WORDS(DATA_MEM_WORDS)
    ) data_memory (
        .clk(clk),
        .reset(reset),
        .mem_write(data_mem_write),
        .thread_mask(thread_mask_reg),
        .lane_addr(lane_result),
        .lane_write_data(lane_rs2_data),
        .lane_read_data(lane_mem_read_data)
    );

    simt_divergence_controller #(
        .STACK_DEPTH(STACK_DEPTH)
    ) divergence_controller (
        .clk(clk),
        .reset(reset),

        .split(cfg_split),
        .join_instr(join_instr && !halted && !fault_illegal),

        .thread_mask(thread_mask_reg),
        .predicate_mask(predicate_mask),

        .current_pc(current_pc),
        .taken_pc(taken_pc),
        .deferred_pc(deferred_pc),
        .reconvergence_pc(reconvergence_pc),

        .join_owner_branch_pc(join_owner_branch_pc),
        .join_reconvergence_pc(join_reconvergence_pc),
        .join_metadata_found(join_metadata_found),

        .next_thread_mask(divergence_next_mask),
        .next_pc(divergence_next_pc),

        .stack_push(stack_push),
        .stack_pop(stack_pop),
        .stack_overflow(stack_overflow)
    );

    // --------------------------------------------------------
    // NEXT PC SELECTION
    // --------------------------------------------------------

    assign control_next_pc =
        (halted || ebreak || fault_illegal || stack_overflow)
            ? current_pc
        : cfg_split
            ? divergence_next_pc
        : join_instr
            ? divergence_next_pc
        : branch_taken
            ? taken_pc
        : branch_fallthrough
            ? deferred_pc
        : current_pc + 32'd4;

    // --------------------------------------------------------
    // NEXT THREAD MASK
    // --------------------------------------------------------

    assign control_next_mask =
        (cfg_split || join_instr)
            ? divergence_next_mask
            : thread_mask_reg;

    assign thread_mask = thread_mask_reg;

    always @(posedge clk) begin
        if (reset)
            thread_mask_reg <= 8'b11111111;
        else if (!halted && !ebreak && !fault_illegal && !stack_overflow)
            thread_mask_reg <= control_next_mask;
    end

    assign divergence = cfg_divergence && !halted;
    assign split = cfg_split && !halted;

    // --------------------------------------------------------
    // SIMULATION-TIME IPDOM SAFETY CHECK
    // --------------------------------------------------------

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!reset && !halted && cfg_split && !metadata_found) begin
            $display("");
            $display("========================================");
            $display("FATAL: MISSING IPDOM METADATA");
            $display("Branch PC:        0x%08h", current_pc);
            $display("Instruction:      0x%08h", instruction);
            $display("Thread mask:      %08b", thread_mask_reg);
            $display("Predicate mask:   %08b", predicate_mask);
            $display("Lookup PC:        0x%08h", current_pc);
            $display("========================================");
            $fatal(
                1,
                "Cannot execute divergent split without IPDOM metadata"
            );
        end
        else if (!reset && !halted && stack_overflow) begin
            $display("");
            $display("========================================");
            $display("FATAL: IPDOM STACK OVERFLOW");
            $display("Branch PC:        0x%08h", current_pc);
            $display("Instruction:      0x%08h", instruction);
            $display("Thread mask:      %08b", thread_mask_reg);
            $display("Predicate mask:   %08b", predicate_mask);
            $display("========================================");
            $fatal(
                1,
                "IPDOM stack overflow on divergent split"
            );
        end
    end
`endif

    // --------------------------------------------------------
    // PERFORMANCE METRICS
    // --------------------------------------------------------

    wire metrics_sample_enable;
    // Count the EBREAK instruction itself, but not halted cycles.
    assign metrics_sample_enable = !reset && !halted;

    simt_metrics #(
        .LANES(8),
        .COUNTER_WIDTH(64),
        .ENABLE_EFFICIENCY_DIV(ENABLE_EFFICIENCY_DIV)
    ) metrics (
        .clk(clk),
        .reset(reset),
        .sample_enable(metrics_sample_enable),
        .thread_mask(thread_mask_reg),
        .total_cycles(total_cycles),
        .useful_lane_cycles(useful_lane_cycles),
        .masked_lane_cycles(masked_lane_cycles),
        .efficiency_percent(efficiency_percent)
    );

endmodule
