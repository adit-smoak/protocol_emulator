`timescale 1ns/1ps
`default_nettype none

module execution #(
    parameter ADDR_WIDTH = 5
) (
    input wire tick,
    input wire delay_active,                // not built yet
    
    input wire is_push,
    input wire is_pull,
    input wire block,
    input wire if_fullempty_cond,

    input wire push_due,
    input wire osr_not_empty,

    input wire rx_full,
    input wire tx_empty,

    output wire advance,
    output wire rx_wr_en,
    output wire isr_clear,
    output wire rx_lost,
    output wire tx_rd_en,
    output wire osr_load_en,
    output wire osr_load_from_x 
);

    wire push_skip = if_fullempty_cond & ~push_due;
    wire push_real = is_push & ~push_skip;
    wire push_stall = push_real & block & rx_full;

    wire pull_skip = if_fullempty_cond & osr_not_empty; 
    wire pull_real = is_pull & ~pull_skip;
    wire pull_stall = pull_real & tx_empty & block;

    wire stall = push_stall | pull_stall;
    assign advance = tick & ~delay_active & ~stall;

    assign rx_wr_en = advance & push_real & ~rx_full;
    assign isr_clear = advance & push_real; 
    assign rx_lost = advance & push_real & rx_full;

    assign tx_rd_en = advance & pull_real & ~tx_empty;
    assign osr_load_en = advance & pull_real;
    assign osr_load_from_x = tx_empty;

endmodule
`default_nettype wire