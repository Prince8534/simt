`timescale 1ns/1ps

module simt_stack_overflow_tb;

    reg clk;
    reg reset;

    wire [31:0] current_pc;
    wire [31:0] instruction;
    wire [7:0] thread_mask;
    wire [7:0] predicate_mask;

    wire branch_instr;
    wire divergence;
    wire split;
    wire stack_push;
    wire stack_pop;
    wire [63:0] total_cycles;
    wire [63:0] useful_lane_cycles;
    wire [63:0] masked_lane_cycles;
    wire [31:0] efficiency_percent;
    wire halted;
    wire illegal_instruction;

    // An 8-lane core can nest at most 7 non-trivial divergent splits (8->7->...->1),
    // so we instantiate simt_top with STACK_DEPTH=4 and execute 5 real nested
    // divergent branches end-to-end without forcing any stack internals.
    simt_top #(
        .STACK_DEPTH(4)
    ) dut (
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

    initial begin
        reset = 1'b1;

        $display("");
        $display("========================================");
        $display(" SIMT IPDOM STACK OVERFLOW TEST");
        $display(" (STACK_DEPTH=4, 5 nested divergent BNEs)");
        $display("========================================");

        // Load 5-level nested divergent kernel assembled with tools/assembler.py.
        dut.frontend.instruction_memory.memory[0]  = 32'h0000308b; // 0x00: laneid x1
        dut.frontend.instruction_memory.memory[1]  = 32'h00000113; // 0x04: addi x2, x0, 0
        dut.frontend.instruction_memory.memory[2]  = 32'h00209863; // 0x08: bne  x1, x2, 0x18 (push 1)
        dut.frontend.instruction_memory.memory[3]  = 32'h00000013; // 0x0c: nop
        dut.frontend.instruction_memory.memory[4]  = 32'h00000013; // 0x10: nop
        dut.frontend.instruction_memory.memory[5]  = 32'h0000200b; // 0x14: join

        dut.frontend.instruction_memory.memory[6]  = 32'h00100113; // 0x18: addi x2, x0, 1
        dut.frontend.instruction_memory.memory[7]  = 32'h00209863; // 0x1c: bne  x1, x2, 0x2c (push 2)
        dut.frontend.instruction_memory.memory[8]  = 32'h00000013; // 0x20: nop
        dut.frontend.instruction_memory.memory[9]  = 32'h00000013; // 0x24: nop
        dut.frontend.instruction_memory.memory[10] = 32'h0000200b; // 0x28: join

        dut.frontend.instruction_memory.memory[11] = 32'h00200113; // 0x2c: addi x2, x0, 2
        dut.frontend.instruction_memory.memory[12] = 32'h00209863; // 0x30: bne  x1, x2, 0x40 (push 3)
        dut.frontend.instruction_memory.memory[13] = 32'h00000013; // 0x34: nop
        dut.frontend.instruction_memory.memory[14] = 32'h00000013; // 0x38: nop
        dut.frontend.instruction_memory.memory[15] = 32'h0000200b; // 0x3c: join

        dut.frontend.instruction_memory.memory[16] = 32'h00300113; // 0x40: addi x2, x0, 3
        dut.frontend.instruction_memory.memory[17] = 32'h00209863; // 0x44: bne  x1, x2, 0x54 (push 4 -> full)
        dut.frontend.instruction_memory.memory[18] = 32'h00000013; // 0x48: nop
        dut.frontend.instruction_memory.memory[19] = 32'h00000013; // 0x4c: nop
        dut.frontend.instruction_memory.memory[20] = 32'h0000200b; // 0x50: join

        dut.frontend.instruction_memory.memory[21] = 32'h00400113; // 0x54: addi x2, x0, 4
        dut.frontend.instruction_memory.memory[22] = 32'h00209863; // 0x58: bne  x1, x2, 0x68 (OVERFLOW)
        dut.frontend.instruction_memory.memory[23] = 32'h00000013; // 0x5c: nop
        dut.frontend.instruction_memory.memory[24] = 32'h00000013; // 0x60: nop
        dut.frontend.instruction_memory.memory[25] = 32'h0000200b; // 0x64: join

        dut.frontend.instruction_memory.memory[26] = 32'h00100073; // 0x68: ebreak

        // Provide branch IPDOM metadata for all 5 divergent branches.
        dut.ipdom_lookup.branch_metadata[0] = {32'h00000008, 32'h00000068};
        dut.ipdom_lookup.branch_metadata[1] = {32'h0000001c, 32'h00000068};
        dut.ipdom_lookup.branch_metadata[2] = {32'h00000030, 32'h00000068};
        dut.ipdom_lookup.branch_metadata[3] = {32'h00000044, 32'h00000068};
        dut.ipdom_lookup.branch_metadata[4] = {32'h00000058, 32'h00000068};

        @(posedge clk);
        #1;
        reset = 1'b0;

        repeat (30) @(posedge clk);

        $display("ERROR: Expected IPDOM stack overflow fatal did not occur");
        $finish;
    end

endmodule
