`timescale 1ns/1ps
`default_nettype none

module protocol_core(
    input wire clk,
    input wire rst_n,
    
    input wire [1:0] wr_sel,
    input_wire [5:0] shift_cnt,

    output wire [5:0] load_cnt
);
    assign load_cnt = wr_sel == WR_DATA_OUT ? shift_cnt : 6'd0;
endmodule