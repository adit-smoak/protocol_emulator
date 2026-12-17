`timescale 1ns/1ps
`default_nettype none

module instruction_decoder (
    input wire [15:0] instruction,
    input wire [2:0] sideset_cnt,
    input wire sideset_opt,
    
    output wire instruction_sideset,
    output reg [4: 0] delay,
    output reg [4: 0] sideset,
    output wire is_jmp,
    output wire is_wait,
    output wire is_in,
    output wire is_out,
    output wire is_push,
    output reg if_fullempty_cond,
    output wire is_pull,
    output reg block,
    output wire is_mov,
    output wire is_irq,
    output wire is_set,
    output reg x_wr_en,
    output reg y_wr_en,
    output reg outgrp_pins_wr_en,
    output reg setgrp_pins_wr_en,
    output reg setgrp_pindirs_wr_en,
    output reg outgrp_pindirs_wr_en,
    output reg isr_shift_en,
    output reg osr_shift_en,
    output reg pc_wr_en,
    output reg isr_wr_en,
    output reg osr_wr_en,
    output reg exec_wr_en,
    output reg [1:0] mov_op,
    output reg [2:0] mov_src,
    output reg x_dec,
    output reg y_dec,
    output wire [2:0] field,
    output wire [4:0] imm5,
    output reg [1:0] wr_sel,
    output reg [5:0] shift_cnt,
    output wire legal
);
    localparam OP_JUMP = 3'b000, OP_IN = 3'b010, OP_OUT = 3'b011, OP_PUSHPULL = 3'b100, OP_MOV = 3'b101, OP_SET = 3'b111;
    `include "pio_defs.vh"
    localparam C_XDEC = 3'b010, C_YDEC = 3'b100;   
    localparam DST_PINS = 3'b000, DST_X = 3'b001, DST_Y = 3'b010, MOV_DST_EXEC = 3'b100,
               OUT_DST_EXEC = 3'b111, DST_PC = 3'b101, DST_ISR = 3'b110, DST_OSR = 3'b111,
               OUT_DST_NULL = 3'b011, DST_PINDIRS = 3'b100;  

    assign instruction_sideset = sideset_cnt != 0 ? (sideset_opt ? instruction[12] : 1'b1) : 1'b0;
    assign field  = instruction[7:5];                 // JMP: condition / SET,OUT,MOV: destination
    assign imm5 = instruction[4:0];                   // SET data

    wire [2:0] opcode = instruction[15:13];

    always @(*) begin
        case (sideset_cnt)
            3'd0: delay = instruction[12: 8];
            3'd1: delay = {1'b0, instruction[11: 8]};
            3'd2: delay = {2'b00, instruction[10: 8]};
            3'd3: delay = {3'b000, instruction[9: 8]};
            3'd4: delay = {4'b0000, instruction[8]};
            default: delay = 5'd0;                           
        endcase
        if(sideset_opt) begin
            case (sideset_cnt)
                3'd2: sideset = {4'b0000, instruction[11]};
                3'd3: sideset = {3'b000, instruction[11: 10]};
                3'd4: sideset = {2'b00, instruction[11: 9]};
                3'd5: sideset = {1'b0, instruction[11: 8]};
                default: sideset = 0;
            endcase
        end else begin
            case (sideset_cnt)
                3'd0: sideset = 0;
                3'd1: sideset = {4'b0000, instruction[12]};
                3'd2: sideset = {3'b000, instruction[12: 11]};
                3'd3: sideset = {2'b00, instruction[12: 10]};
                3'd4: sideset = {1'b0, instruction[12: 9]};
                3'd5: sideset = instruction[12: 8];
                default: sideset = 0;
            endcase
        end
    end

    always @(*) begin
        x_wr_en = 1'b0;
        y_wr_en = 1'b0;
        outgrp_pins_wr_en = 1'b0;
        setgrp_pins_wr_en = 1'b0;
        pc_wr_en = 1'b0;
        isr_wr_en = 1'b0;
        osr_wr_en = 1'b0;
        exec_wr_en = 1'b0;
        outgrp_pindirs_wr_en = 1'b0;
        setgrp_pindirs_wr_en = 1'b0;
        isr_shift_en = 1'b0;
        osr_shift_en = 1'b0;
        if_fullempty_cond = 1'b0;
        block = 1'b0;
        x_dec = 1'b0;
        y_dec = 1'b0;
        wr_sel = 2'b11;
        mov_op = 2'b00;
        mov_src = 3'd0;
        shift_cnt = 6'd0;

        case (opcode)
            OP_JUMP: begin
                wr_sel = WR_DATA_IMM;
                x_dec = (field == C_XDEC);
                y_dec = (field == C_YDEC);
            end
            OP_IN: begin
                isr_shift_en = 1'b1;
                shift_cnt = (instruction[4:0] == 5'd0) ? 6'd32 : instruction[4:0];
                mov_src = field;
            end
            OP_SET: begin
                wr_sel = WR_DATA_IMM;
                x_wr_en = (field == DST_X);
                y_wr_en = (field == DST_Y);
                setgrp_pins_wr_en = (field == DST_PINS);
                setgrp_pindirs_wr_en = (field == DST_PINDIRS);
            end
            OP_OUT: begin
                wr_sel = WR_DATA_OUT;
                outgrp_pins_wr_en = (field == DST_PINS);
                x_wr_en = (field == DST_X);
                y_wr_en = (field == DST_Y);
                outgrp_pindirs_wr_en = (field == DST_PINDIRS);
                pc_wr_en = (field == DST_PC);
                isr_wr_en = (field == DST_ISR);
                exec_wr_en = (field == OUT_DST_EXEC);
                osr_shift_en = 1;
                shift_cnt = (instruction[4:0] == 5'd0) ? 6'd32 : instruction[4:0];
            end
            OP_PUSHPULL: begin
                if_fullempty_cond = instruction[6];
                block = instruction[5];
            end
            OP_MOV: begin
                wr_sel = WR_DATA_MOV;
                x_wr_en = (field == DST_X);
                y_wr_en = (field == DST_Y);
                outgrp_pins_wr_en = (field == DST_PINS);
                pc_wr_en = (field == DST_PC);
                isr_wr_en = (field == DST_ISR);
                osr_wr_en = (field == DST_OSR);
                exec_wr_en = (field == MOV_DST_EXEC);
                mov_op = instruction[4:3];
                mov_src = instruction[2:0];
            end
        endcase
    end

    assign is_jmp = (opcode == 3'd0);
    assign is_wait = (opcode == 3'd1);
    assign is_in = (opcode == 3'd2);
    assign is_out = (opcode == 3'd3);
    assign is_push = (opcode == 3'd4 & instruction[7] == 1'b0);
    assign is_pull = (opcode == 3'd4 & instruction[7] == 1'b1);
    assign is_mov = (opcode == 3'd5);
    assign is_set = (opcode == 3'd7);
    assign is_irq = (opcode == 3'd6);        // IRQ set / wait / clear, executed by irq_flags

    // IRQ index: bit 4 = REL, bit 3 must be 0, bits 2:0 = flag (0..7); IRQ bit 7 must be 0
    assign legal = (is_wait && instruction[6:5] != 2'd3 && !(instruction[6:5] == 2'd2 && instruction[3])) ||
                   (is_irq && !instruction[7] && !instruction[3]) ||
                   (is_in && instruction[7:5] != 3'd4 && instruction[7:5] != 3'd5) ||
                   (is_out) ||
                   (is_push && instruction[4:0] == 5'd0) ||
                   (is_pull && instruction[4:0] == 5'd0) ||
                   (is_mov && instruction[7:5] != 3'd3 && instruction[4:3] != 2'd3 && instruction[2:0] != 3'd4) ||
                   (is_jmp) ||
                   (is_set && (instruction[7:5] == 3'd0 || instruction[7:5] == 3'd1 || instruction[7:5] == 3'd2 || instruction[7:5] == 3'd4));
                   
endmodule