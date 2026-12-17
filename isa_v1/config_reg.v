// ============================================================================
// config_reg.v  --  per-state-machine configuration bank for the mini-PIO
//
// The host writes it through program_loader with CMD_CFG (0x02):
//     CS low, 0x02, ADDR, {HI, LO}, {HI, LO}, ..., CS high
// program_loader turns each {HI, LO} pair into one cfg_wr_en pulse with a
// 5-bit wr_addr (auto-incrementing) and a 16-bit wr_data.
//
// Address = {SM[1:0], REG[2:0]}: 8 registers per SM, up to 4 SMs.
// Instantiate one config_reg per SM with SM_ID = 0..3.
//
// REG  name          bits                                          reset
// ---  ------------  --------------------------------------------  -----
//  0   CTRL          [0]   sm_en          enable this SM (level)     0
//                    [1]   sm_restart     1-cycle pulse when 1       -
//                    [2]   clkdiv_restart 1-cycle pulse when 1       -
//  1   CLKDIV_FRAC   [7:0] fractional divider -- STAGED only         0
//  2   CLKDIV_INT    [15:0] integer divider. Writing it applies      1
//                    div_int AND the staged fraction on the same
//                    clock, so the divider never runs with a half-
//                    updated value. Write FRAC first, then INT.
//  3   EXECCTRL      [4:0]   wrap_bottom                             0
//                    [9:5]   wrap_top                                31
//                    [10]    sideset_opt   (side-set has enable bit) 0
//                    [11]    sideset_pindir (side-set drives dirs)   0
//                    [15:12] jmp_pin  (input pin index for JMP PIN)  0
//  4   SHIFTCTRL     [0]     autopush                                0
//                    [1]     autopull                                0
//                    [2]     in_shift_right                          1
//                    [3]     out_shift_right                         1
//                    [8:4]   push_thresh  (0 means 32)               0
//                    [13:9]  pull_thresh  (0 means 32)               0
//                    [14]    status_sel   (0: TX level, 1: RX level) 0
//  5   PINCTRL_A     [3:0]   out_base                                0
//                    [8:4]   out_count  0..16 (larger -> 16, error)  0
//                    [12:9]  set_base                                0
//                    [15:13] set_count  0..5  (larger -> 5, error)   0
//  6   PINCTRL_B     [3:0]   sideset_base                            0
//                    [6:4]   sideset_cnt 0..5 (larger -> 5, error)   0
//                            (counts the enable bit when sideset_opt)
//                    [10:7]  in_base                                 0
//                    [14:11] status_n   (FIFO level threshold)       0
//  7   CTRL_ALL      BROADCAST, address 0x07 only (SM0's REG 7): every
//                    bank acts on it. Bit n refers to SM n.
//                    [3:0]   sm_en mask     (sets ALL SMs' enables)
//                    [7:4]   sm_restart mask      (pulses)
//                    [11:8]  clkdiv_restart mask  (pulses)
//                    Use it to start several SMs on the same clock
//                    with their dividers in phase, e.g. 0x0333 =
//                    enable + restart + divider-restart SM0 and SM1.
//
// REG 7 of SM1..SM3 is not a config register: 0x0F is IRQ_CTRL (handled by
// irq_flags: [7:0] clear mask, [15:8] force mask), 0x17 and 0x1F are reserved.
//
// Reserved bits are ignored. An out-of-range count is clamped and sets
// the sticky cfg_err flag (cleared only by reset); route it to a debug pin,
// because the SPI link has no read-back.
//
// Writes take effect immediately, even while the SM runs (as on RP2040).
// Recommended host order: stop (CTRL=0) -> configure -> start (CTRL=7 or
// CTRL_ALL). Keep per-SM bursts to REG 0..6 (7 words): an 8th word runs
// into address 0x07/0x0F/0x17 (CTRL_ALL from SM0, IRQ_CTRL from SM1).
// ============================================================================

`timescale 1ns/1ps
`default_nettype none

module config_reg #(
    parameter SM_ID = 0,                // 0..3
    parameter ADDR_WIDTH = 5            // must match program_loader
) (
    input wire clk,
    input wire rst_n,

    // from program_loader
    input wire cfg_wr_en,
    input wire [ADDR_WIDTH - 1: 0] wr_addr,
    input wire [15:0] wr_data,

    // CTRL / CTRL_ALL
    output reg sm_en,
    output reg sm_restart,              // 1-cycle pulse
    output reg clkdiv_restart,          // 1-cycle pulse

    // clock divider
    output reg [15:0] div_int,
    output reg [7:0] div_frac,

    // EXECCTRL
    output reg [4:0] wrap_bottom,
    output reg [4:0] wrap_top,
    output reg sideset_opt,
    output reg sideset_pindir,
    output reg [3:0] jmp_pin,

    // SHIFTCTRL
    output reg autopush,
    output reg autopull,
    output reg in_shift_right,
    output reg out_shift_right,
    output reg [4:0] push_thresh,
    output reg [4:0] pull_thresh,
    output reg status_sel,

    // PINCTRL
    output reg [3:0] out_base,
    output reg [4:0] out_count,
    output reg [3:0] set_base,
    output reg [2:0] set_count,
    output reg [3:0] sideset_base,
    output reg [2:0] sideset_cnt,
    output reg [3:0] in_base,
    output reg [3:0] status_n,

    output reg cfg_err                  // sticky: an out-of-range value was clamped
);
    // ------------------------------------------------------------------
    // Parameter check: SM_ID must fit the address map and the 4-bit masks.
    // An illegal value instantiates a module that does not exist, so the
    // build fails at elaboration instead of silently aliasing onto SM0.
    // ------------------------------------------------------------------
    generate
        if (ADDR_WIDTH < 4 || SM_ID < 0 || SM_ID > 3 || SM_ID >= (1 << (ADDR_WIDTH - 3))) begin : g_bad_param
            config_reg_ERROR_SM_ID_or_ADDR_WIDTH_out_of_range u_param_error ();
        end
    endgenerate

    localparam [2:0] R_CTRL = 3'd0, R_CLKDIV_FRAC = 3'd1, R_CLKDIV_INT = 3'd2, R_EXECCTRL = 3'd3,
                     R_SHIFTCTRL = 3'd4, R_PINCTRL_A = 3'd5, R_PINCTRL_B = 3'd6, R_CTRL_ALL = 3'd7;
    localparam [ADDR_WIDTH - 4: 0] SM_SEL = SM_ID[ADDR_WIDTH - 4: 0];

    wire [2:0] rsel = wr_addr[2:0];
    wire hit = cfg_wr_en && (wr_addr[ADDR_WIDTH - 1: 3] == SM_SEL) && (rsel != R_CTRL_ALL);  // this SM's REG 0..6
    wire hit_all = cfg_wr_en && (wr_addr == {{(ADDR_WIDTH - 3){1'b0}}, R_CTRL_ALL});  // only at 0x07

    reg [7:0] frac_stage;

    // range checks on incoming fields
    wire [4:0] out_count_in = wr_data[8:4];
    wire [2:0] set_count_in = wr_data[15:13];
    wire [2:0] side_cnt_in = wr_data[6:4];
    wire out_count_bad = out_count_in > 5'd16;
    wire set_count_bad = set_count_in > 3'd5;
    wire side_cnt_bad = side_cnt_in > 3'd5;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sm_en <= 1'b0;
            sm_restart <= 1'b0;
            clkdiv_restart <= 1'b0;
            frac_stage <= 8'd0;
            div_int <= 16'd1;
            div_frac <= 8'd0;
            wrap_bottom <= 5'd0;
            wrap_top <= 5'd31;
            sideset_opt <= 1'b0;
            sideset_pindir <= 1'b0;
            jmp_pin <= 4'd0;
            autopush <= 1'b0;
            autopull <= 1'b0;
            in_shift_right <= 1'b1;
            out_shift_right <= 1'b1;
            push_thresh <= 5'd0;
            pull_thresh <= 5'd0;
            status_sel <= 1'b0;
            out_base <= 4'd0;
            out_count <= 5'd0;
            set_base <= 4'd0;
            set_count <= 3'd0;
            sideset_base <= 4'd0;
            sideset_cnt <= 3'd0;
            in_base <= 4'd0;
            status_n <= 4'd0;
            cfg_err <= 1'b0;
        end else begin
            // strobes are high for exactly one clock after the write
            sm_restart <= 1'b0;
            clkdiv_restart <= 1'b0;

            if (hit_all) begin
                sm_en <= wr_data[SM_ID];
                sm_restart <= wr_data[4 + SM_ID];
                clkdiv_restart <= wr_data[8 + SM_ID];
            end else if (hit) begin
                case (rsel)
                    R_CTRL: begin
                        sm_en <= wr_data[0];
                        sm_restart <= wr_data[1];
                        clkdiv_restart <= wr_data[2];
                    end
                    R_CLKDIV_FRAC: frac_stage <= wr_data[7:0];
                    R_CLKDIV_INT: begin
                        div_int <= wr_data;
                        div_frac <= frac_stage;
                    end
                    R_EXECCTRL: begin
                        wrap_bottom <= wr_data[4:0];
                        wrap_top <= wr_data[9:5];
                        sideset_opt <= wr_data[10];
                        sideset_pindir <= wr_data[11];
                        jmp_pin <= wr_data[15:12];
                    end
                    R_SHIFTCTRL: begin
                        autopush <= wr_data[0];
                        autopull <= wr_data[1];
                        in_shift_right <= wr_data[2];
                        out_shift_right <= wr_data[3];
                        push_thresh <= wr_data[8:4];
                        pull_thresh <= wr_data[13:9];
                        status_sel <= wr_data[14];
                    end
                    R_PINCTRL_A: begin
                        out_base <= wr_data[3:0];
                        out_count <= out_count_bad ? 5'd16 : out_count_in;
                        set_base <= wr_data[12:9];
                        set_count <= set_count_bad ? 3'd5 : set_count_in;
                        if (out_count_bad || set_count_bad) cfg_err <= 1'b1;
                    end
                    R_PINCTRL_B: begin
                        sideset_base <= wr_data[3:0];
                        sideset_cnt <= side_cnt_bad ? 3'd5 : side_cnt_in;
                        in_base <= wr_data[10:7];
                        status_n <= wr_data[14:11];
                        if (side_cnt_bad) cfg_err <= 1'b1;
                    end
                    default: ;          // R_CTRL_ALL handled above
                endcase
            end
        end
    end

endmodule
`default_nettype wire
