`timescale 1ns/1ps
`default_nettype none

module instruction_decoder (
    input wire [15:0] instruction,
    input wire [2:0] sideset_cnt,
    input wire sideset_opt,
    output wire instruction_sideset,
    output reg [4: 0] delay,
    output reg [4: 0] sideset,
    output wire is_set,
    output wire is_jmp,
    output wire is_wait,
    output reg x_wr_en,
    output reg y_wr_en,
    output reg x_dec,
    output reg y_dec,
    output wire [2:0] jmp_field,
    output wire [4:0] imm5,
    output reg [1:0] wr_sel,
    output wire legal
);
    localparam OP_JUMP = 3'b000, OP_OUT = 3'b011, OP_MOV = 3'b101, OP_SET = 3'b111;
    localparam WR_DATA_IMM = 2'b00, WR_DATA_OUT = 2'b01, WR_DATA_MOV = 2'b10;
    localparam C_XDEC = 3'b010, C_YDEC = 3'b100;   
    localparam DST_X  = 3'b001, DST_Y  = 3'b010;  

    assign instruction_sideset = sideset_cnt != 0 ? (sideset_opt ? instruction[12] : 1'b1) : 1'b0;
    assign jmp_field  = instruction[7:5];             // JMP: condition / SET,OUT,MOV: destination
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
        x_dec = 1'b0;
        y_dec = 1'b0;
        wr_sel = 2'b11;

        case (opcode)
            OP_JUMP: begin
                x_dec = (jmp_field == C_XDEC);
                y_dec = (jmp_field == C_YDEC);
            end
            OP_SET: begin
                wr_sel = WR_DATA_IMM;
                x_wr_en = (jmp_field == DST_X);
                y_wr_en = (jmp_field == DST_Y);
            end
            OP_OUT: begin
                wr_sel = WR_DATA_OUT;
                x_wr_en = (jmp_field == DST_X);
                y_wr_en = (jmp_field == DST_Y);
            end
            OP_MOV: begin
                wr_sel = WR_DATA_MOV;
                x_wr_en = (jmp_field == DST_X);
                y_wr_en = (jmp_field == DST_Y);
            end
        endcase
    end

    assign is_jmp = (opcode == 3'd0);
    assign is_wait = (opcode == 3'd1);
    assign is_set = (opcode == 3'd7);

    assign legal = (is_set && (instruction[7:5] == 3'd0 || instruction[7:5] == 3'd1 || instruction[7:5] == 3'd2 || instruction[7:5] == 3'd4)) || 
                   (is_wait && instruction[6:5] != 2'd3) ||
                   (is_jmp);
endmodule