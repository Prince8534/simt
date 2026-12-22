module simt_data_memory #(
    parameter WORDS = 256
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        mem_write,
    input  wire [7:0]  thread_mask,
    input  wire [31:0] lane_addr       [0:7],
    input  wire [31:0] lane_write_data [0:7],
    output wire [31:0] lane_read_data  [0:7]
);

    localparam ADDR_LSB = 2;
    localparam ADDR_MSB = ADDR_LSB + $clog2(WORDS) - 1;

    reg [31:0] memory [0:WORDS-1];

    genvar lane;
    generate
        for (lane = 0; lane < 8; lane = lane + 1) begin : READ_PORTS
            assign lane_read_data[lane] = memory[lane_addr[lane][ADDR_MSB:ADDR_LSB]];
        end
    endgenerate

    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < WORDS; i = i + 1)
                memory[i] <= 32'b0;
        end
        else if (mem_write) begin
            for (i = 0; i < 8; i = i + 1) begin
                if (thread_mask[i])
                    memory[lane_addr[i][ADDR_MSB:ADDR_LSB]] <= lane_write_data[i];
            end
        end
    end

endmodule
