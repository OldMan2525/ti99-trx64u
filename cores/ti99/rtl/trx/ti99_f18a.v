// SPDX-License-Identifier: GPL-3.0-or-later
// TI-99/4A core: the F18A (Matthew Hagerty's enhanced TMS9918A replacement, rtl/src/f18a, BSD-3-Clause, see rtl/NOTICE) behind the VDP's CPU interface of Mega99's
// mainboard. Written for this project.
//   The machine runs in sys_clk (31.5-32.8 MHz, the host's System Mode clock); the F18A needs a clock of 100 MHz and its own 25 MHz pixel enable, and it keeps
//   its own 640 x 480 raster (59.97 Hz). So the F18A runs in f18a_clk (the host's 100 MHz cpu_clk) with a one-in-four clock enable (f18a_ce) for what the
//   original clocks with its 25 MHz clock, and this module is the bridge:
//     - a CPU access (csr / csw of the address decoder, mode, the data byte) is taken in sys_clk on its first cycle, handed over by a toggle, played to the
//       F18A as a #CSR / #CSW strobe that stays low until the F18A reports the access executed (cpu_done_o, added to f18a_cpu.vhd), and the byte the F18A
//       answers is handed back by a second toggle once it is idle again;
//     - the CPU is held (ready = 0) from the first cycle of the access until the answer is back, so a read gets its byte and a write is complete before the
//       next one (7 to 8 sys_clk cycles, about 0.25 us, measured in sim/tb_f18a.sv with the GPU idle); the mainboard ANDs ready into sysrdy;
//     - the F18A's interrupt (int_n_o, f18a_clk) goes into sys_clk through two flops (int_pending, high = pending, as the TMS9918's).
//   Idle (enable = 0) the F18A is held in reset and the module never stalls the CPU.
`timescale 1ns / 1ps
module ti99_f18a #(
    parameter TMO_BITS = 17      // an access the F18A does not execute within 2^TMO_BITS f18a_clk cycles (1.3 ms at 100 MHz) is dropped
) (
    input  wire        sys_clk,
    input  wire        reset,                   // machine reset (sys_clk)
    input  wire        enable,                  // the F18A is the chip (static while the machine runs)
    input  wire [0:7]  cd,                      // the CPU's byte (bit 0 = D0 = MSB)
    output wire [0:7]  cq,
    input  wire        csr,
    input  wire        csw,
    input  wire        mode,
    output wire        int_pending,
    output wire        ready,

    input  wire        f18a_clk,                // 100 MHz
    output wire        f18a_ce,                 // 25 MHz enable of f18a_clk
    output wire        blank,
    output wire        hsync,
    output wire        vsync,
    output wire [0:3]  red,
    output wire [0:3]  grn,
    output wire [0:3]  blu
);
    // ---------------------------------------------------------------- sys_clk side: the access
    wire acc = enable & (csr | csw);
    reg        acc_q = 1'b0, fin = 1'b0, req_tgl = 1'b0, wr_l = 1'b0, mode_l = 1'b0;
    reg [0:7]  cd_l = 8'h00;
    (* ASYNC_REG = "TRUE" *) reg [1:0] done_s = 2'b00;
    (* ASYNC_REG = "TRUE" *) reg [1:0] int_s = 2'b11;
    (* ASYNC_REG = "TRUE" *) reg [0:7] cq_s1 = 8'h00, cq_s2 = 8'h00;
    wire        int_n;
    wire [0:7]  rd_q;
    wire        done_tgl;                                 // the request toggle the F18A side has finished (equal to req_tgl when nothing is on its way)

    always @(posedge sys_clk) begin
        acc_q  <= acc;
        done_s <= {done_s[0], done_tgl};
        int_s  <= {int_s[0], int_n};
        cq_s1  <= rd_q;
        cq_s2  <= cq_s1;
        if (acc && !acc_q) begin                      // the first cycle of an access
            cd_l    <= cd;
            mode_l  <= mode;
            wr_l    <= csw;
            req_tgl <= ~req_tgl;
            fin     <= 1'b0;
        end
        else if (acc_q && done_s[1] == req_tgl) fin <= 1'b1;     // the access is finished when the F18A side's answer toggle has caught up with the request's
        if (!acc) fin <= 1'b0;
    end
    assign ready       = !acc | fin;
    assign cq          = cq_s2;
    assign int_pending = enable & ~int_s[1];

    // ---------------------------------------------------------------- f18a_clk side: the strobe
    (* ASYNC_REG = "TRUE" *) reg [1:0] req_s = 2'b00;
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_s = 2'b00;
    reg  [1:0] ph = 2'd0;
    reg        csw_n = 1'b1, csr_n = 1'b1;
    reg  [TMO_BITS:0] cnt = 0;
    reg  [1:0] st = 2'd0;                             // 0 idle, 1 strobe low until the F18A has executed the access, 2 high until it is idle again, 3 hand the answer back
    reg  [0:7] rd = 8'h00;
    reg        dtgl = 1'b0, rq = 1'b0;                   // dtgl: the request toggle answered; rq: the request in hand
    wire [0:7] cd_o;
    wire       cpu_done, cpu_idle;
    wire       reset_n = rst_s[1];
    wire       tmo = cnt[TMO_BITS];
    always @(posedge f18a_clk) begin
        rst_s <= {rst_s[0], enable & ~reset};
        req_s <= {req_s[0], req_tgl};
        ph    <= ph + 2'd1;
        case (st)
            2'd0: if (req_s[1] != dtgl) begin                 // a request is on its way: its toggle is not yet answered
                rq <= req_s[1]; csw_n <= ~wr_l; csr_n <= wr_l; cnt <= 0; st <= 2'd1;
            end
            // the strobe stays low until the F18A reports the access executed (cpu_done): it pauses the GPU first, which takes as long as the GPU's
            // instruction or DMA step, and a strobe released before that is lost. A GPU that never pauses is given 2^TMO_BITS clocks, then the access is dropped.
            2'd1: begin
                cnt <= cnt + 1'b1;
                if (cpu_done) begin rd <= cd_o; csw_n <= 1'b1; csr_n <= 1'b1; cnt <= 0; st <= 2'd2; end
                else if (tmo) begin csw_n <= 1'b1; csr_n <= 1'b1; cnt <= 0; st <= 2'd2; end
            end
            // released: the F18A's two-sample filter sees both high and returns to its idle state; the next access waits for that
            2'd2: begin
                cnt <= cnt + 1'b1;
                if (cpu_idle || tmo) st <= 2'd3;
            end
            default: begin dtgl <= rq; st <= 2'd0; end
        endcase
        // a reset drops the access in hand and answers whatever request is on its way, so no answer toggle (or request) outlives the reset
        if (!reset_n) begin st <= 2'd0; csw_n <= 1'b1; csr_n <= 1'b1; dtgl <= req_s[1]; end
    end
    assign f18a_ce  = (ph == 2'd3);
    assign rd_q     = rd;
    assign done_tgl = dtgl;

    f18a_core f18a (
        .clk_100m0_i(f18a_clk), .ce_25m0_i(f18a_ce),
        .reset_n_i(reset_n), .mode_i(mode_l), .csw_n_i(csw_n), .csr_n_i(csr_n), .int_n_o(int_n), .cd_i(cd_l), .cd_o(cd_o), .cpu_done_o(cpu_done), .cpu_idle_o(cpu_idle),
        .blank_o(blank), .hsync_o(hsync), .vsync_o(vsync), .red_o(red), .grn_o(grn), .blu_o(blu),
        .sprite_max_i(1'b0), .scanlines_i(1'b0),                // the F18A board's default (USR1 jumper on): 32 sprites a line until the program says otherwise (VR30); no simulated scan lines
        .spi_clk_o(), .spi_cs_o(), .spi_mosi_o(), .spi_miso_i(1'b0)   // no flash behind the GPU
    );
endmodule
