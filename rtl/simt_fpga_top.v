module simt_fpga_top #(
    parameter STACK_DEPTH          = 8,
    parameter DATA_MEM_WORDS       = 256,
    parameter IMEM_INIT_FILE       = "testdata/simt_fpga_imem.hex",
    parameter BRANCH_METADATA_FILE = "testdata/simt_fpga_branch.mem",
    parameter JOIN_METADATA_FILE   = "testdata/simt_fpga_join.mem"
) (
    input  wire        clk,
    input  wire        reset,
    output reg  [31:0] current_pc_r,
    output reg  [31:0] instruction_r,
    output reg  [7:0]  thread_mask_r,
    output reg  [7:0]  predicate_mask_r,
    output reg         branch_instr_r,
    output reg         divergence_r,
    output reg         split_r,
    output reg         stack_push_r,
    output reg         stack_pop_r,
    output reg  [63:0] total_cycles_r,
    output reg  [63:0] useful_lane_cycles_r,
    output reg  [63:0] masked_lane_cycles_r,
    output reg  [31:0] efficiency_percent_r,
    output reg         halted_r,
    output reg         illegal_instruction_r
);

    wire [31:0] current_pc;
    wire [31:0] instruction;
    wire [7:0]  thread_mask;
    wire [7:0]  predicate_mask;
    wire        branch_instr;
    wire        divergence;
    wire        split;
    wire        stack_push;
    wire        stack_pop;
    wire [63:0] total_cycles;
    wire [63:0] useful_lane_cycles;
    wire [63:0] masked_lane_cycles;
    wire [31:0] efficiency_percent;
    wire        halted;
    wire        illegal_instruction;

    // Register reset inside the wrapper so all timing paths are anchored at FFs.
    reg reset_r;
    always @(posedge clk) begin
        reset_r <= reset;
    end

    simt_top #(
        .STACK_DEPTH(STACK_DEPTH),
        .DATA_MEM_WORDS(DATA_MEM_WORDS),
        .ENABLE_EFFICIENCY_DIV(0),
        .IMEM_INIT_FILE(IMEM_INIT_FILE),
        .BRANCH_METADATA_FILE(BRANCH_METADATA_FILE),
        .JOIN_METADATA_FILE(JOIN_METADATA_FILE)
    ) core_top (
        .clk(clk),
        .reset(reset_r),
        .current_pc(current_pc),
        .instruction(instruction),
        .thread_mask(thread_mask),
        .predicate_mask(predicate_mask),
        .branch_instr(branch_instr),
        .divergence(divergence),
        .split(split),
        .stack_push(stack_push),
        .stack_pop(stack_pop),
        .total_cycles(total_cycles),
        .useful_lane_cycles(useful_lane_cycles),
        .masked_lane_cycles(masked_lane_cycles),
        .efficiency_percent(efficiency_percent),
        .halted(halted),
        .illegal_instruction(illegal_instruction)
    );

    // Output registers ensure combinational paths (including simt_metrics)
    // are accurately captured by Vivado timing analysis.
    always @(posedge clk) begin
        current_pc_r          <= current_pc;
        instruction_r         <= instruction;
        thread_mask_r         <= thread_mask;
        predicate_mask_r      <= predicate_mask;
        branch_instr_r        <= branch_instr;
        divergence_r          <= divergence;
        split_r               <= split;
        stack_push_r          <= stack_push;
        stack_pop_r           <= stack_pop;
        total_cycles_r        <= total_cycles;
        useful_lane_cycles_r  <= useful_lane_cycles;
        masked_lane_cycles_r  <= masked_lane_cycles;
        efficiency_percent_r  <= efficiency_percent;
        halted_r              <= halted;
        illegal_instruction_r <= illegal_instruction;
    end

endmodule
