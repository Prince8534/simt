
module ipdom_stack #(
    parameter DEPTH = 8
) (
    input  wire        clk,
    input  wire        reset,

    input  wire        push,
    input  wire        pop,

    input  wire        update_top_path_state,
    input  wire        new_path_state,

    input  wire [31:0] push_branch_pc,
    input  wire [7:0]  push_deferred_mask,
    input  wire [31:0] push_deferred_pc,
    input  wire [31:0] push_reconvergence_pc,
    input  wire [7:0]  push_reconvergence_mask,
    input  wire        push_path_state,

    output reg  [31:0] top_branch_pc,
    output reg  [7:0]  top_deferred_mask,
    output reg  [31:0] top_deferred_pc,
    output reg  [31:0] top_reconvergence_pc,
    output reg  [7:0]  top_reconvergence_mask,
    output reg         top_path_state,

    output wire        empty,
    output wire        full
);

    reg [31:0] branch_pc_stack         [0:DEPTH-1];
    reg [7:0]  deferred_mask_stack     [0:DEPTH-1];
    reg [31:0] deferred_pc_stack       [0:DEPTH-1];
    reg [31:0] reconvergence_pc_stack  [0:DEPTH-1];
    reg [7:0]  reconvergence_mask_stack[0:DEPTH-1];
    reg        path_state_stack        [0:DEPTH-1];

    localparam PTR_WIDTH = $clog2(DEPTH + 1);

    reg [PTR_WIDTH-1:0] stack_pointer;

    assign empty = (stack_pointer == {PTR_WIDTH{1'b0}});
    assign full  = (stack_pointer == DEPTH[PTR_WIDTH-1:0]);

    always @(*) begin
        if (stack_pointer != 0) begin
            top_branch_pc =
                branch_pc_stack[stack_pointer - 1];

            top_deferred_mask =
                deferred_mask_stack[stack_pointer - 1];

            top_deferred_pc =
                deferred_pc_stack[stack_pointer - 1];

            top_reconvergence_pc =
                reconvergence_pc_stack[stack_pointer - 1];

            top_reconvergence_mask =
                reconvergence_mask_stack[stack_pointer - 1];

            top_path_state =
                path_state_stack[stack_pointer - 1];
        end
        else begin
            top_branch_pc = 32'b0;
            top_deferred_mask = 8'b0;
            top_deferred_pc = 32'b0;
            top_reconvergence_pc = 32'b0;
            top_reconvergence_mask = 8'b0;
            top_path_state = 1'b0;
        end
    end

    integer i;

    always @(posedge clk) begin
        if (reset) begin
            stack_pointer <= {PTR_WIDTH{1'b0}};

            for (i = 0; i < DEPTH; i = i + 1) begin
                branch_pc_stack[i] <= 32'b0;
                deferred_mask_stack[i] <= 8'b0;
                deferred_pc_stack[i] <= 32'b0;
                reconvergence_pc_stack[i] <= 32'b0;
                reconvergence_mask_stack[i] <= 8'b0;
                path_state_stack[i] <= 1'b0;
            end
        end
        else if (push && !full) begin
            branch_pc_stack[stack_pointer] <= push_branch_pc;
            deferred_mask_stack[stack_pointer] <= push_deferred_mask;
            deferred_pc_stack[stack_pointer] <= push_deferred_pc;
            reconvergence_pc_stack[stack_pointer] <= push_reconvergence_pc;
            reconvergence_mask_stack[stack_pointer] <= push_reconvergence_mask;
            path_state_stack[stack_pointer] <= push_path_state;

            stack_pointer <= stack_pointer + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
        end
        else if (pop && !empty) begin
            stack_pointer <= stack_pointer - {{(PTR_WIDTH-1){1'b0}}, 1'b1};
        end
        else if (update_top_path_state && !empty) begin
            path_state_stack[stack_pointer - 1] <= new_path_state;
        end
    end

endmodule
