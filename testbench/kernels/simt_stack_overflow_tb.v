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
    wire halted;
    wire illegal_instruction;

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
        $display("========================================");

        @(posedge clk);
        #1;
        reset = 1'b0;

        // PC 0x00: BEQ x1, x2, +16
        dut.frontend.instruction_memory.memory[0] = 32'h00208863;

        // Provide valid IPDOM metadata for branch PC 0x00 -> reconvergence 0x18.
        dut.ipdom_lookup.branch_metadata[0] = {32'h00000000, 32'h00000018};

        // Pre-fill the IPDOM stack pointer to depth 8 (stack_full = 1)
        // to exercise explicit overflow handling on a divergent split.
        dut.divergence_controller.ipdom.stack_pointer = 4'd8;

        // Create divergent BEQ results across the lanes.
        dut.core.LANES[0].lane_unit.registers[1] = 10;
        dut.core.LANES[0].lane_unit.registers[2] = 10;
        dut.core.LANES[1].lane_unit.registers[1] = 20;
        dut.core.LANES[1].lane_unit.registers[2] = 99;
        dut.core.LANES[2].lane_unit.registers[1] = 30;
        dut.core.LANES[2].lane_unit.registers[2] = 30;
        dut.core.LANES[3].lane_unit.registers[1] = 40;
        dut.core.LANES[3].lane_unit.registers[2] = 99;
        dut.core.LANES[4].lane_unit.registers[1] = 50;
        dut.core.LANES[4].lane_unit.registers[2] = 50;
        dut.core.LANES[5].lane_unit.registers[1] = 60;
        dut.core.LANES[5].lane_unit.registers[2] = 99;
        dut.core.LANES[6].lane_unit.registers[1] = 70;
        dut.core.LANES[6].lane_unit.registers[2] = 70;
        dut.core.LANES[7].lane_unit.registers[1] = 80;
        dut.core.LANES[7].lane_unit.registers[2] = 99;

        repeat (5) @(posedge clk);

        $display("ERROR: Expected IPDOM stack overflow fatal did not occur");
        $finish;
    end

endmodule
