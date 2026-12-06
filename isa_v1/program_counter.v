`timescale 1ns/1ps
`default_nettype none

module program_counter #(
    parameter ADDR_WIDTH = 5
) (
    input wire clk,
    input wire rst_n,
    input wire advance,
    input wire jump,
    input wire [ADDR_WIDTH - 1:0] wrap_top,
    input wire [ADDR_WIDTH - 1:0] wrap_bottom,
    input wire [ADDR_WIDTH - 1:0] jump_addr,
    input wire [31:0] out_data,
    input wire [31:0] mov_data,
    input wire [1:0] data_sel,
    output reg [ADDR_WIDTH - 1:0] pc
);
    localparam JMP_ADDR = 2'b00, OUT_ADDR = 2'b01, MOV_ADDR = 2'b10;

    reg [ADDR_WIDTH - 1:0] selected_addr;

    always @(*) begin
        case (data_sel)
            JMP_ADDR: selected_addr = jump_addr;
            OUT_ADDR: selected_addr = out_data[ADDR_WIDTH - 1:0];
            MOV_ADDR: selected_addr = mov_data[ADDR_WIDTH - 1:0];
            default: selected_addr = 0;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            pc <= 0;
        else if (advance) begin
            if (jump)
                pc <= selected_addr;
            else begin
                if (pc == wrap_top)
                    pc <= wrap_bottom;
                else
                    pc <= pc + 1;
            end
        end
    end

    
endmodule
`default_nettype wire
