`timescale 1ns/1ps
`default_nettype none

module output_shift_register (
    input wire clk,
    input wire rst_n,

    input wire shift_en,
    input wire [5:0] shift_cnt,
    input wire shift_right,
    input wire load_en,
    input wire [31:0] load_data,
    input wire [4:0] pull_thresh,

    output wire [31:0] out_data,
    output reg [31:0] osr,
    output reg [5:0] count,
    output wire osr_not_empty
);
    wire [7:0] total_cnt = count + shift_cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            osr <= 32'b0;
            count <= 6'd32;
        end else if (load_en) begin
            osr <= load_data;
            count <= 6'd0;
        end else if (shift_en) begin
            if (shift_right) 
                osr <= osr >> shift_cnt;
            else 
                osr <= osr << shift_cnt;
            count <= count + shift_cnt;
            if(total_cnt > 32) count <= 32;
        end
    end

    wire [31:0] mask_right = ~(32'hFFFF_FFFF << shift_cnt);
    wire [5:0] thres_size = pull_thresh == 0 ? 6'd32 : pull_thresh;
    assign osr_not_empty = count < thres_size;

    assign out_data = shift_right ? osr & mask_right : osr >> (32 - shift_cnt);

endmodule