`timescale 1ns/1ps
`default_nettype none

module input_shift_register (
    input wire clk,
    input wire rst_n,

    input wire shift_en,
    input wire [5:0] shift_cnt,
    input wire shift_right,
    input wire [31:0] in_data,
    input wire clear,
    input wire load_en,
    input wire [31:0] load_data,
    input wire [5:0] load_cnt,
    input wire [4:0] push_thresh,

    output wire [31:0] isr_shifted,
    output reg [31:0] isr,
    output reg [5:0] count,
    output wire push_due
);
    wire [7:0] total_cnt = count + shift_cnt;
    wire [31:0] low_mask = ~(32'hFFFF_FFFF << shift_cnt);
    assign isr_shifted = shift_right ? (isr >> shift_cnt) | (in_data << (32 - shift_cnt)) : (isr << shift_cnt) | (in_data & low_mask);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            isr <= 32'b0;
            count <= 6'b0;
        end else if (clear) begin
            isr <= 32'b0;
            count <= 6'b0;
        end else if (load_en) begin
            isr <= load_data;
            count <= load_cnt;
        end else if (shift_en) begin
            isr <= isr_shifted;
            count <= count + shift_cnt;
            if(total_cnt > 32) count <= 32;
        end
    end

    wire [5:0] thres_size = push_thresh == 0 ? 6'd32 : push_thresh;
    assign push_due = (count >= thres_size);
    
endmodule
`default_nettype wire