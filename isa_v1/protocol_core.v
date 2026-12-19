`timescale 1ns/1ps
`default_nettype none

module protocol_core #(
    parameter ADDR_WIDTH = 5
) (
    input wire clk,
    input wire rst_n,

    // configuration
    input wire sm_en,
    input wire [15:0] clkdiv_int,
    input wire [7:0] clkdiv_frac,
    input wire [ADDR_WIDTH-1:0] wrap_top,
    input wire [ADDR_WIDTH-1:0] wrap_bottom,
    input wire [2:0] sideset_cnt,
    input wire sideset_opt,
    input wire in_shift_right,
    input wire out_shift_right,
    input wire [4:0] push_thresh,
    input wire [4:0] pull_thresh,

    input wire status_sel,
    input wire [3:0] status_n,

    // instruction memory write port (from program_loader) 
    input wire imem_wr_en,
    input wire [ADDR_WIDTH-1:0] imem_wr_addr,
    input wire [15:0] imem_wr_data,

    input wire tx_wr_en,           // host -> TX FIFO
    input wire [31:0] tx_wr_data,
    input wire rx_rd_en,           // RX FIFO -> host
    output wire [31:0] rx_rd_data,
    output wire tx_full,
    output wire rx_empty,
    output wire rx_lost,            // pulse: non-blocking PUSH dropped a word

    // ---- pins (a pin-mapping block applies bases/counts later) ----
    input wire [31:0] pins_in,
    input wire [4:0] in_base,
    input wire jmp_pin,
    output wire out_pins_wr_en,
    output wire out_pindirs_wr_en,
    output wire [31:0] out_pins_data,      // OUT data, or MOV data for MOV PINS
    output wire set_pins_wr_en,
    output wire set_pindirs_wr_en,
    output wire [4:0] set_pins_data,
    output wire sideset_en,
    output wire [4:0] sideset_data
);
    `include "pio_defs.vh"

    // internal wires
    wire tick, advance;
    wire delay_active;
    wire [ADDR_WIDTH-1:0] pc;
    wire [15:0] instruction;
    wire [2:0] rx_level, tx_level;
    reg wait_condn_met;

    // decoder outputs (raw)
    wire dec_sideset_en;
    wire [4:0] dec_delay, dec_sideset;
    wire is_jmp, is_wait, is_in, is_out, is_push, is_pull, is_mov, is_set;
    wire dec_if_fullempty, dec_block;
    wire dec_x_wr_en, dec_y_wr_en, dec_x_dec, dec_y_dec;
    wire dec_out_pins_wr_en, dec_set_pins_wr_en, dec_set_pindirs_wr_en, dec_out_pindirs_wr_en;
    wire dec_isr_shift_en, dec_osr_shift_en;
    wire dec_pc_wr_en, dec_isr_wr_en, dec_osr_wr_en, dec_exec_wr_en;
    wire [1:0] mov_op;
    wire [2:0] mov_src, field;
    wire [4:0] imm5;
    wire [1:0] wr_sel;
    wire [5:0] shift_cnt;
    wire legal;

    // gated enables (from execution)
    wire x_wr_en, y_wr_en, x_dec, y_dec;
    wire isr_shift_en, osr_shift_en, isr_load_en, osr_load_en, isr_clear;
    wire [1:0] osr_load_src;
    wire rx_wr_en, tx_rd_en, exec_wr_en;

    // datapath
    wire [31:0] x, y, isr, osr, out_data, mov_data, tx_rd_data;
    wire jump_condn, push_due, osr_not_empty;
    wire rx_full, tx_empty;

    // CLK DIV 
    clock_divider u_clkdiv (
        .clk(clk), .rst_n(rst_n),
        .en(sm_en), .restart(1'b0),
        .div_int(clkdiv_int), .div_frac(clkdiv_frac),
        .tick(tick)
    );

    // DELAY
    delay_counter u_delay (
        .clk(clk), .rst_n(rst_n),
        .tick(tick), .advance(advance),
        .delay_time(dec_delay),
        .delay_active(delay_active)
    );

    // FETCH
    instruction_memory #(.ADDR_WIDTH(ADDR_WIDTH), .DEPTH(1 << ADDR_WIDTH)) u_imem (
        .clk(clk),
        .wr_en(imem_wr_en), .wr_addr(imem_wr_addr), .wr_data(imem_wr_data),
        .rd_addr(pc), .rd_data(instruction)
    );

    // DECODER 
    instruction_decoder u_dec (
        .instruction(instruction), .sideset_cnt(sideset_cnt), .sideset_opt(sideset_opt),
        .instruction_sideset(dec_sideset_en), .delay(dec_delay), .sideset(dec_sideset),
        .is_jmp(is_jmp), .is_wait(is_wait), .is_in(is_in), .is_out(is_out),
        .is_push(is_push), .is_pull(is_pull), .is_mov(is_mov), .is_set(is_set),
        .if_fullempty_cond(dec_if_fullempty), .block(dec_block),
        .x_wr_en(dec_x_wr_en), .y_wr_en(dec_y_wr_en),
        .x_dec(dec_x_dec), .y_dec(dec_y_dec),
        .outgrp_pins_wr_en(dec_out_pins_wr_en), .setgrp_pins_wr_en(dec_set_pins_wr_en),
        .setgrp_pindirs_wr_en(dec_set_pindirs_wr_en), .outgrp_pindirs_wr_en(dec_out_pindirs_wr_en),
        .isr_shift_en(dec_isr_shift_en), .osr_shift_en(dec_osr_shift_en),
        .pc_wr_en(dec_pc_wr_en), .isr_wr_en(dec_isr_wr_en), .osr_wr_en(dec_osr_wr_en),
        .exec_wr_en(dec_exec_wr_en),
        .mov_op(mov_op), .mov_src(mov_src), .field(field), .imm5(imm5),
        .wr_sel(wr_sel), .shift_cnt(shift_cnt), .legal(legal)
    );

    // EXECUTION 
    execution u_exec (
        .tick(tick), .delay_active(delay_active),
        .is_wait(is_wait), .wait_condn_met(wait_condn_met),
        .is_push(is_push), .is_pull(is_pull),
        .block(dec_block), .if_fullempty_cond(dec_if_fullempty),
        .x_dec_in(dec_x_dec), .y_dec_in(dec_y_dec),
        .x_wr_en_in(dec_x_wr_en), .y_wr_en_in(dec_y_wr_en),
        .push_due(push_due), .osr_not_empty(osr_not_empty),
        .osr_wr_en(dec_osr_wr_en), .isr_wr_en(dec_isr_wr_en),
        .isr_shift_ena(dec_isr_shift_en), .osr_shift_ena(dec_osr_shift_en),
        .exec_wr_ena(dec_exec_wr_en),
        .outgrp_pins_wr_ena(dec_out_pins_wr_en), .setgrp_pins_wr_ena(dec_set_pins_wr_en),
        .setgrp_pindirs_wr_ena(dec_set_pindirs_wr_en), .outgrp_pindirs_wr_ena(dec_out_pindirs_wr_en),
        .rx_full(rx_full), .tx_empty(tx_empty),

        .advance(advance),
        .rx_wr_en(rx_wr_en), .isr_clear(isr_clear), .rx_lost(rx_lost),
        .tx_rd_en(tx_rd_en), .osr_load_en(osr_load_en), .osr_load_src(osr_load_src),
        .x_dec(x_dec), .y_dec(y_dec), .x_wr_en(x_wr_en), .y_wr_en(y_wr_en),
        .isr_load_en(isr_load_en), .isr_shift_en(isr_shift_en), .osr_shift_en(osr_shift_en),
        .exec_wr_en(exec_wr_en),
        .outgrp_pins_wr_en(out_pins_wr_en), .setgrp_pins_wr_en(set_pins_wr_en),
        .setgrp_pindirs_wr_en(set_pindirs_wr_en), .outgrp_pindirs_wr_en(out_pindirs_wr_en)
    );

    // X / Y 
    scratch_register #(.WIDTH(32)) u_xy (
        .clk(clk), .rst_n(rst_n),
        .x_wr_en(x_wr_en), .y_wr_en(y_wr_en), .x_dec(x_dec), .y_dec(y_dec),
        .out_data(out_data), .mov_data(mov_data), .imm5(imm5), .wr_sel(wr_sel),
        .jmp_field(field), .jmp_pin(jmp_pin), .osr_not_empty(osr_not_empty),
        .x(x), .y(y), .jump_condn(jump_condn)
    );

    // MOV SOURCE
    wire [31:0] status_source = status_sel ? (rx_level >= status_n ? {32{1'b0}} : {32{1'b1}}) : (tx_level >= status_n ? {32{1'b0}} : {32{1'b1}});

    mov_source u_movsrc (
        .operation(mov_op), .source(mov_src),
        .src_pins(pins_in), .src_x(x), .src_y(y),
        .src_status(status_source),
        .src_isr(isr), .src_osr(osr),
        .mov_data(mov_data)
    );

    // ISR
    wire [31:0] isr_load_data = (wr_sel == WR_DATA_OUT) ? out_data : mov_data;
    wire [5:0] isr_load_cnt = (wr_sel == WR_DATA_OUT) ? shift_cnt : 6'd0;

    input_shift_register u_isr (
        .clk(clk), .rst_n(rst_n),
        .shift_en(isr_shift_en), .shift_cnt(shift_cnt), .shift_right(in_shift_right),
        .in_data(mov_data),
        .clear(isr_clear),
        .load_en(isr_load_en), .load_data(isr_load_data), .load_cnt(isr_load_cnt),
        .push_thresh(push_thresh),
        .isr_shifted(), .isr(isr), .count(), .push_due(push_due)
    );

    // OSR
    reg [31:0] osr_load_data;
    always @(*) begin
        case (osr_load_src)
            OSR_MOV: osr_load_data = mov_data;
            OSR_X: osr_load_data = x;
            default: osr_load_data = tx_rd_data;       
        endcase
    end

    output_shift_register u_osr (
        .clk(clk), .rst_n(rst_n),
        .shift_en(osr_shift_en), .shift_cnt(shift_cnt), .shift_right(out_shift_right),
        .load_en(osr_load_en), .load_data(osr_load_data),
        .pull_thresh(pull_thresh),
        .out_data(out_data), .osr(osr), .count(), .osr_not_empty(osr_not_empty)
    );

    // FIFOs
    fifo #(.WIDTH(32), .DEPTH(4)) u_tx_fifo (       // host writes, SM reads (PULL)
        .clk(clk), .rst_n(rst_n),
        .wr_en(tx_wr_en), .wr_data(tx_wr_data),
        .rd_en(tx_rd_en), .flush(1'b0),
        .rd_data(tx_rd_data), .full(tx_full), .empty(tx_empty),
        .level(tx_level), .overflow(), .underflow()
    );

    fifo #(.WIDTH(32), .DEPTH(4)) u_rx_fifo (       // SM writes (PUSH), host reads
        .clk(clk), .rst_n(rst_n),
        .wr_en(rx_wr_en), .wr_data(isr),
        .rd_en(rx_rd_en), .flush(1'b0),
        .rd_data(rx_rd_data), .full(rx_full), .empty(rx_empty),
        .level(rx_level), .overflow(), .underflow()
    );

    // PC
    wire jump = (is_jmp & jump_condn) | dec_pc_wr_en;

    program_counter #(.ADDR_WIDTH(ADDR_WIDTH)) u_pc (
        .clk(clk), .rst_n(rst_n),
        .advance(advance), .jump(jump),
        .wrap_top(wrap_top), .wrap_bottom(wrap_bottom),
        .jump_addr(imm5), .out_data(out_data), .mov_data(mov_data),
        .data_sel(wr_sel),
        .pc(pc)
    );

    always @(*) begin
        case (field[1:0])
            2'd0: wait_condn_met = field[2] == pins_in[imm5];
            2'd1: wait_condn_met = field[2] == pins_in[in_base + imm5];
            2'd2: wait_condn_met = 1;                                      // TODO: from irq module
            default: wait_condn_met = 1;
        endcase
    end

    // ======================= pins =======================
    assign out_pins_data = (wr_sel == WR_DATA_MOV) ? mov_data : out_data;
    assign set_pins_data = imm5;
    assign sideset_data = dec_sideset;
    // Side-set is not held back by a stall (check datasheet 3.5.1), so this
    // uses tick, not advance. It must not fire during delay cycles, though.
    assign sideset_en = tick & ~delay_active & dec_sideset_en;

    // TODO: WAIT IRQ source (needs irq module), EXEC (exec_wr_en)
    wire _unused = &{1'b0, is_in, is_out, is_mov, is_set, legal, exec_wr_en};

    
endmodule
`default_nettype wire