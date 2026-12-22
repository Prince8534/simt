`timescale 1ns/1ps

module simt_lsu_tb;

    reg clk;
    reg reset;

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

    simt_top dut (
        .clk(clk),
        .reset(reset),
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

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    integer errors;
    integer lane;
    integer cycles;

    initial begin
        errors = 0;
        reset = 1'b1;

        $display("");
        $display("========================================");
        $display(" SIMT SCRATCHPAD LW/SW TEST");
        $display("========================================");

        // Load kernels/simt_lsu_kernel.asm assembled with tools/assembler.py
        dut.frontend.instruction_memory.memory[0]  = 32'h0000308b; // 0x00: laneid x1
        dut.frontend.instruction_memory.memory[1]  = 32'h00209113; // 0x04: slli x2, x1, 2
        dut.frontend.instruction_memory.memory[2]  = 32'h06408193; // 0x08: addi x3, x1, 100
        dut.frontend.instruction_memory.memory[3]  = 32'h00312023; // 0x0c: sw x3, 0(x2)
        dut.frontend.instruction_memory.memory[4]  = 32'h00012203; // 0x10: lw x4, 0(x2)
        dut.frontend.instruction_memory.memory[5]  = 32'h04010293; // 0x14: addi x5, x2, 64
        dut.frontend.instruction_memory.memory[6]  = 32'h00120333; // 0x18: add x6, x4, x1
        dut.frontend.instruction_memory.memory[7]  = 32'h0062a023; // 0x1c: sw x6, 0(x5)
        dut.frontend.instruction_memory.memory[8]  = 32'h0002a383; // 0x20: lw x7, 0(x5)
        dut.frontend.instruction_memory.memory[9]  = 32'h00000413; // 0x24: addi x8, x0, 0
        dut.frontend.instruction_memory.memory[10] = 32'h30900493; // 0x28: addi x9, x0, 777
        dut.frontend.instruction_memory.memory[11] = 32'h00809663; // 0x2c: bne x1, x8, 0x38
        dut.frontend.instruction_memory.memory[12] = 32'h00000013; // 0x30: nop
        dut.frontend.instruction_memory.memory[13] = 32'h0000200b; // 0x34: join
        dut.frontend.instruction_memory.memory[14] = 32'h00912023; // 0x38: sw x9, 0(x2)
        dut.frontend.instruction_memory.memory[15] = 32'h00012503; // 0x3c: lw x10, 0(x2)
        dut.frontend.instruction_memory.memory[16] = 32'h0000200b; // 0x40: join
        dut.frontend.instruction_memory.memory[17] = 32'h00100073; // 0x44: ebreak

        // IPDOM metadata for divergent branch 0x2c -> reconvergence 0x44
        dut.ipdom_lookup.branch_metadata[0] = {32'h0000002c, 32'h00000044};
        dut.ipdom_lookup.join_metadata[0]   = {32'h00000034, 32'h0000002c, 32'h00000044};
        dut.ipdom_lookup.join_metadata[1]   = {32'h00000040, 32'h0000002c, 32'h00000044};

        @(posedge clk);
        #1;
        reset = 1'b0;

        cycles = 0;
        while (!halted && cycles < 40) begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;
        end

        if (!halted) begin
            $display("[FAIL] Kernel did not halt on EBREAK");
            errors = errors + 1;
        end
        if (illegal_instruction) begin
            $display("[FAIL] Unexpected illegal_instruction fault during LW/SW kernel");
            errors = errors + 1;
        end

        // Verify lane 0 protected memory[0] == 100, lanes 1..7 overwrote memory[lane] == 777
        if (dut.data_memory.memory[0] !== 32'd100) begin
            $display("[FAIL] Masked store corrupted lane 0 scratchpad word: got %0d expected 100",
                     dut.data_memory.memory[0]);
            errors = errors + 1;
        end
        for (lane = 1; lane < 8; lane = lane + 1) begin
            if (dut.data_memory.memory[lane] !== 32'd777) begin
                $display("[FAIL] Lane %0d masked SW mismatch: got %0d expected 777",
                         lane, dut.data_memory.memory[lane]);
                errors = errors + 1;
            end
        end

        // Verify second array (offset 64 = word index 16) holds 100 + 2*lane
        for (lane = 0; lane < 8; lane = lane + 1) begin
            if (dut.data_memory.memory[16 + lane] !== (32'd100 + 2 * lane)) begin
                $display("[FAIL] Lane %0d array2 SW mismatch: got %0d expected %0d",
                         lane, dut.data_memory.memory[16 + lane], 100 + 2 * lane);
                errors = errors + 1;
            end
        end

        // Verify loaded register values in each lane
        if (dut.core.LANES[0].lane_unit.registers[4] !== 32'd100 ||
            dut.core.LANES[0].lane_unit.registers[7] !== 32'd100) begin
            $display("[FAIL] Lane 0 LW register mismatch");
            errors = errors + 1;
        end
        if (dut.core.LANES[1].lane_unit.registers[4] !== 32'd101 ||
            dut.core.LANES[1].lane_unit.registers[7] !== 32'd102 ||
            dut.core.LANES[1].lane_unit.registers[10] !== 32'd777) begin
            $display("[FAIL] Lane 1 LW register mismatch");
            errors = errors + 1;
        end
        if (dut.core.LANES[7].lane_unit.registers[4] !== 32'd107 ||
            dut.core.LANES[7].lane_unit.registers[7] !== 32'd114 ||
            dut.core.LANES[7].lane_unit.registers[10] !== 32'd777) begin
            $display("[FAIL] Lane 7 LW register mismatch");
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("ALL LW/SW SCRATCHPAD TESTS PASSED (%0d cycles)", cycles);
            $finish;
        end
        else begin
            $fatal(1, "LW/SW scratchpad test failed with %0d errors", errors);
        end
    end

endmodule
