// ============================================================================
// irq_flags.v  --  PIO interrupt flags shared by all state machines
//
// Eight flags, IRQ 0..7, shared by up to 4 SMs (RP2040 PIO behaviour).
// Flags 0..3 also leave the chip on irq_out[3:0] as interrupt lines to the
// host; flags 4..7 are for SM-to-SM synchronisation only.
//
// Instructions handled (decoded here straight from each SM's instruction):
//
//   IRQ   110 ddddd 0 C W IIIII     C = Clr, W = Wait, IIIII = index
//         C=1      : clear flag
//         C=0, W=0 : set flag
//         C=0, W=1 : set flag, then stall until something else clears it
//   WAIT  001 ddddd P 10 IIIII      source 10 = IRQ, P = polarity
//         P=1      : stall until flag is set, then clear it ("consume")
//         P=0      : stall until flag is clear
//
//   Index IIIII: bit 4 = REL, bit 3 must be 0, bits 2:0 = flag number.
//   REL adds the SM number to bits 1:0, modulo 4, keeping bit 2:
//       flag = REL ? {I[2], I[1:0] + sm} : I[2:0]
//   so one program can run on several SMs and use a different flag each.
//
// Timing: an SM's effects happen on a clock edge where issue[sm] = 1
// (issue = the clock divider's tick and no delay cycles pending: the cycle
// the SM tries to execute its current instruction). The stall output goes
// to execution.irq_stall, which removes `advance` while waiting.
//
// Same-cycle conflicts: if one source sets a flag while another clears it,
// SET WINS, so a new event is never lost. Two SMs doing WAIT 1 IRQ n on the
// same edge both see the flag and both proceed (one event, two consumers).
//
// Host access: a config-bus write (program_loader CMD_CFG) to address
// IRQ_CTRL_ADDR (0x0F) does:  wr_data[7:0]  = clear mask (1 clears flag n)
//                             wr_data[15:8] = force mask (1 sets flag n)
// Force wins over clear in the same write. config_reg answers CTRL_ALL only
// at 0x07, so 0x0F is free for this.
//
// sm_restart[sm] cancels that SM's pending IRQ WAIT (it does not touch flags,
// as on RP2040; clear them from the host if needed).
// ============================================================================

`timescale 1ns/1ps
`default_nettype none

module irq_flags #(
    parameter NUM_SM = 4,                       // 1..4
    parameter ADDR_WIDTH = 5,                   // must match program_loader
    parameter [ADDR_WIDTH - 1: 0] IRQ_CTRL_ADDR = 5'h0F
) (
    input wire clk,
    input wire rst_n,

    // per state machine (SM n uses bits [16n+15:16n] / [n])
    input wire [16 * NUM_SM - 1: 0] instr,      // current instruction of each SM
    input wire [NUM_SM - 1: 0] issue,           // SM executes this cycle: tick & ~delay_active
    input wire [NUM_SM - 1: 0] sm_restart,      // from config_reg: cancel a pending IRQ WAIT
    output wire [NUM_SM - 1: 0] irq_stall,      // to execution.irq_stall

    // host clear / force, from program_loader's config bus
    input wire cfg_wr_en,
    input wire [ADDR_WIDTH - 1: 0] wr_addr,
    input wire [15:0] wr_data,

    output reg [7:0] flags,                     // all eight flags (debug / status)
    output wire [3:0] irq_out                   // flags 0..3: interrupt lines to the host
);
    generate
        if (NUM_SM < 1 || NUM_SM > 4) begin : g_bad_param
            irq_flags_ERROR_NUM_SM_must_be_1_to_4 u_param_error ();
        end
    endgenerate

    localparam [2:0] OP_WAIT = 3'b001, OP_IRQ = 3'b110;
    localparam [1:0] WAIT_SRC_IRQ = 2'b10;

    reg [NUM_SM - 1: 0] armed;                  // IRQ WAIT has set its flag and is now waiting
    reg [7:0] sm_set, sm_clr;                   // per-cycle requests from all SMs (combined)
    reg [NUM_SM - 1: 0] stall_r;
    reg [NUM_SM - 1: 0] armed_next;

    wire host_hit = cfg_wr_en && (wr_addr == IRQ_CTRL_ADDR);
    wire [7:0] host_clr = host_hit ? wr_data[7:0] : 8'h00;
    wire [7:0] host_set = host_hit ? wr_data[15:8] : 8'h00;

    integer i;
    /* verilator lint_off UNUSEDSIGNAL */
    reg [15:0] ins;                             // delay/side-set bits [12:8] are not used here
    /* verilator lint_on UNUSEDSIGNAL */
    reg [1:0] sm_num;
    reg is_irq, is_wait_irq, irq_wait_op, pol, flag;
    reg [2:0] idx;
    reg [7:0] onehot;

    always @(*) begin
        sm_set = 8'h00;
        sm_clr = 8'h00;
        stall_r = {NUM_SM{1'b0}};
        armed_next = {NUM_SM{1'b0}};
        for (i = 0; i < NUM_SM; i = i + 1) begin
            ins = instr[16 * i +: 16];
            sm_num = i[1:0];
            is_irq = (ins[15:13] == OP_IRQ);
            is_wait_irq = (ins[15:13] == OP_WAIT) && (ins[6:5] == WAIT_SRC_IRQ);
            irq_wait_op = is_irq && !ins[6] && ins[5];        // IRQ WAIT (Clr has priority)
            pol = ins[7];
            idx = ins[4] ? {ins[2], ins[1:0] + sm_num} : ins[2:0];
            onehot = 8'b0000_0001 << idx;
            flag = |(flags & onehot);

            // stall: IRQ WAIT waits on its first execution and while its flag is set;
            // WAIT IRQ waits for the flag to reach the requested polarity
            if (irq_wait_op)
                stall_r[i] = !armed[i] || flag;
            else if (is_wait_irq)
                stall_r[i] = pol ? !flag : flag;

            // effects, only on a cycle where this SM executes
            if (issue[i]) begin
                if (is_irq && ins[6])
                    sm_clr = sm_clr | onehot;                 // IRQ CLEAR
                else if (is_irq && (!ins[5] || !armed[i]))
                    sm_set = sm_set | onehot;                 // IRQ SET / first cycle of IRQ WAIT
                if (is_wait_irq && pol && flag)
                    sm_clr = sm_clr | onehot;                 // WAIT 1 IRQ consumes the flag
            end

            // IRQ WAIT bookkeeping: armed after its first execution, released
            // when it finally advances, dropped if the instruction changes
            if (sm_restart[i] || !irq_wait_op)
                armed_next[i] = 1'b0;
            else if (issue[i])
                armed_next[i] = !armed[i] || flag;
            else
                armed_next[i] = armed[i];
        end
    end

    assign irq_stall = stall_r;
    assign irq_out = flags[3:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            flags <= 8'h00;
            armed <= {NUM_SM{1'b0}};
        end else begin
            // set (from SMs or host force) wins over clear
            flags <= (flags & ~(sm_clr | host_clr)) | sm_set | host_set;
            armed <= armed_next;
        end
    end

endmodule
`default_nettype wire
