`timescale 1ns/1ps
`default_nettype none

module scratch_register #(
    parameter WIDTH = 32
) (
    input wire clk,
    input wire rst_n,

    input wire x_wr_en,
    input wire y_wr_en,
    input wire x_dec,
    input wire y_dec,

    input wire [WIDTH - 1: 0] out_data,
    input wire [WIDTH - 1: 0] mov_data,
    input wire [4:0] imm5,
    input wire [1:0] wr_sel,
    input wire [2:0] jmp_field,
    input wire jmp_pin,
    input wire osr_not_empty,

    output reg [WIDTH - 1: 0] x,
    output reg [WIDTH - 1: 0] y,
    output reg jump_condn
);        
    localparam C_ALWAYS = 3'b000, C_NOTX = 3'b001, C_XDEC = 3'b010,
               C_NOTY   = 3'b011, C_YDEC = 3'b100, C_XNEY = 3'b101,
               C_PIN    = 3'b110, C_OSRE = 3'b111;
               
    localparam WR_DATA_IMM = 2'b00, WR_DATA_OUT = 2'b01, WR_DATA_MOV = 2'b10;
               
    wire x_zero = (x == {WIDTH{1'b0}});
    wire y_zero = (y == {WIDTH{1'b0}});
    wire x_ne_y = (x != y);

    always @(*) begin
        case (jmp_field)
            C_ALWAYS: jump_condn = 1'b1;
            C_NOTX: jump_condn = x_zero;
            C_XDEC: jump_condn = ~x_zero;
            C_NOTY: jump_condn = y_zero;
            C_YDEC: jump_condn = ~y_zero;
            C_XNEY: jump_condn = x_ne_y;
            C_PIN: jump_condn = jmp_pin;
            default: jump_condn = osr_not_empty;
        endcase
    end

    reg [WIDTH-1:0] wr_data;

    always @(*) begin
        case (wr_sel)
            WR_DATA_IMM: wr_data = {{(WIDTH-5){1'b0}}, imm5};
            WR_DATA_OUT: wr_data = out_data;
            WR_DATA_MOV: wr_data = mov_data;
            default: wr_data = {WIDTH{1'b0}};
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            x <= {WIDTH{1'b0}};
            y <= {WIDTH{1'b0}};
        end else begin
            if (x_wr_en)    x <= wr_data;
            else if (x_dec) x <= x - 1'b1;

            if (y_wr_en)    y <= wr_data;
            else if (y_dec) y <= y - 1'b1;
        end
    end

endmodule

`default_nettype wire