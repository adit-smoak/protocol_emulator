`timescale 1ns/1ps
`default_nettype none

module delay_counter (
    input wire clk,
    input wire rst_n,
    input wire tick,
    input wire [4:0] delay_time,
    input wire advance,

    output wire delay_active
);
    reg [4:0] delay_counter;

    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) 
            delay_counter <= 0;
        else if (advance) 
            delay_counter <= delay_time;
        else if (tick && delay_counter >= 1)
            delay_counter <= delay_counter - 1;
    end

    assign delay_active = (delay_counter != 0); 
endmodule
`default_nettype wire