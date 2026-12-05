`timescale 1ns/1ps
`default_nettype none

module mov_source (
    input wire [1:0] operation,
    input wire [2:0] source,
    input wire [31:0] src_pins,
    input wire [31:0] src_x,
    input wire [31:0] src_y,
    input wire [31:0] src_status,
    input wire [31:0] src_isr,
    input wire [31:0] src_osr,

    output reg [31:0] mov_data
);
    localparam SRC_PINS = 3'b000, SRC_X = 3'b001, SRC_Y = 3'b010, SRC_NULL = 3'b011,
               SRC_STATUS = 3'b101, SRC_ISR = 3'b110, SRC_OSR = 3'b111;  

    localparam NONE = 2'b00, INV = 2'b01, REV = 2'b10;

    reg [31:0] selected;
    integer i;

    always @(*) begin
        case (source)
            SRC_PINS: selected = src_pins;
            SRC_X: selected = src_x;
            SRC_Y: selected = src_y;
            SRC_NULL: selected = 32'd0;
            SRC_STATUS: selected = src_status;
            SRC_ISR: selected = src_isr;
            SRC_OSR: selected = src_osr;
            default: selected = 32'd0;
        endcase
        case (operation)
            INV: mov_data = ~selected;
            REV: begin
                for (i = 0; i < 32; i = i + 1)
                    mov_data[i] = selected[31 - i];
            end 
            default: mov_data = selected;
        endcase
    end
endmodule