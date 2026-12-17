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

    input wire x_dec_in,
    input wire y_dec_in,
    input wire x_wr_en_in,
    input wire y_wr_en_in,

    input wire push_due,
    input wire osr_not_empty,
    input wire osr_wr_en,
    input wire isr_wr_en,
    input wire isr_shift_ena,
    input wire osr_shift_ena,
    input wire exec_wr_ena,
    input wire outgrp_pins_wr_ena,
    input wire setgrp_pins_wr_ena,
    input wire setgrp_pindirs_wr_ena,
    input wire outgrp_pindirs_wr_ena,

    input wire irq_stall,                   // from irq_flags: IRQ WAIT / WAIT IRQ not satisfied

    input wire rx_full,
    input wire tx_empty,

    output wire advance,
    output wire rx_wr_en,
    output wire isr_clear,
    output wire rx_lost,
    output wire tx_rd_en,
    output wire osr_load_en,
    output wire [1:0] osr_load_src,
    output wire x_dec,
    output wire y_dec,
    output wire x_wr_en,
    output wire y_wr_en,
    output wire isr_load_en,
    output wire isr_shift_en,
    output wire osr_shift_en,
    output wire exec_wr_en,
    output wire outgrp_pins_wr_en,
    output wire setgrp_pins_wr_en,
    output wire setgrp_pindirs_wr_en,
    output wire outgrp_pindirs_wr_en
);
    `include "pio_defs.vh"

    wire push_skip = if_fullempty_cond & ~push_due;
    wire push_real = is_push & ~push_skip;
    wire push_stall = push_real & block & rx_full;

    wire pull_skip = if_fullempty_cond & osr_not_empty; 
    wire pull_real = is_pull & ~pull_skip;
    wire pull_stall = pull_real & tx_empty & block;

    wire stall = push_stall | pull_stall | irq_stall;
    assign advance = tick & ~delay_active & ~stall;

    assign rx_wr_en = advance & push_real & ~rx_full;
    assign isr_clear = advance & push_real; 
    assign rx_lost = advance & push_real & rx_full;

    assign tx_rd_en = advance & pull_real & ~tx_empty;
    assign osr_load_en = advance & (pull_real | osr_wr_en);
    assign osr_load_src = osr_wr_en ? OSR_MOV : (tx_empty ? OSR_X : OSR_FIFO);

    assign x_dec = advance & x_dec_in;
    assign y_dec = advance & y_dec_in;
    assign x_wr_en = advance & x_wr_en_in;
    assign y_wr_en = advance & y_wr_en_in;

    assign isr_load_en = advance & isr_wr_en;
    assign isr_shift_en = advance & isr_shift_ena;
    assign osr_shift_en = advance & osr_shift_ena;
    assign exec_wr_en = advance & exec_wr_ena;
    assign outgrp_pins_wr_en = advance & outgrp_pins_wr_ena;
    assign setgrp_pins_wr_en = advance & setgrp_pins_wr_ena;
    assign outgrp_pindirs_wr_en = advance & outgrp_pindirs_wr_ena;
    assign setgrp_pindirs_wr_en = advance & setgrp_pindirs_wr_ena;

endmodule
`default_nettype wire