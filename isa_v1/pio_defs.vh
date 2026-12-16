// pio_defs.vh -- encodings shared between modules.
//
// `include this INSIDE a module body (after the port list), never at the top
// of a file. localparams belong to the module they are declared in.
// No include guard on purpose: every module that includes this must get its
// own copy, and a guard would leave the second module with nothing.

// wr_sel: where a register write takes its data from
// (instruction_decoder drives it; scratch_register consumes it)
localparam WR_DATA_IMM = 2'b00,     // the instruction itself (SET data, JMP address)
           WR_DATA_OUT = 2'b01,     // bits shifted out of the OSR
           WR_DATA_MOV = 2'b10;     // MOV source after the operation

// osr_load_src: where the OSR loads from
// (execution drives it; the OSR load_data mux in protocol_core consumes it)
localparam OSR_MOV  = 2'b00,        // MOV OSR, <src>
           OSR_FIFO = 2'b01,        // PULL with data in the TX FIFO
           OSR_X    = 2'b10;        // non-blocking PULL with the TX FIFO empty
