module simt_instruction_memory #(
    parameter INIT_FILE = ""
) (
    input  wire [31:0] address,
    output wire [31:0] instruction
);

    reg [31:0] memory [0:255];

    // Word-addressed instruction memory.
    // PC is byte-addressed, so divide by 4.
    assign instruction = memory[address[9:2]];

    integer i;

    initial begin
        for (i = 0; i < 256; i = i + 1)
            memory[i] = 32'h00000013; // NOP = ADDI x0,x0,0

        if (INIT_FILE != "")
            $readmemh(INIT_FILE, memory);
    end

endmodule
