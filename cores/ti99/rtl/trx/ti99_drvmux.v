// SPDX-License-Identifier: GPL-3.0-or-later
// TI-99/4A core: the host's one drive port (mig_arb client 2, a request toggle and a done toggle) for two users in the same clock:
//   the cartridge cache (ti99_crom_cache.v), with the port's own toggle protocol, reads and writes; it goes first, the CPU waits for it;
//   the speech synthesizer's vocabulary ROM (ti99_vsp.v), lines of 16 bytes, req held until ack.
// One request at a time. After an answer the port rests for GAP clocks: the cache takes the line three clocks after its done toggle, and the port's rdata stays until the next read.
`timescale 1ns / 1ps
module ti99_drvmux #(
    parameter [25:0] SPEECH_W = 26'h0D00000,       // the vocabulary ROM's 16-bit word address in DDR2 (byte 0x1A00000, behind the 2 MB of the cartridge)
    parameter        GAP = 8
) (
    input  wire         clk,
    // the cartridge cache
    input  wire         c_req_tgl,
    input  wire [25:0]  c_addr,
    input  wire         c_we,
    input  wire [31:0]  c_wdata,
    input  wire [3:0]   c_be,
    output reg          c_done_tgl = 1'b0,
    // the vocabulary ROM
    input  wire         s_req,
    input  wire [14:4]  s_addr,
    output reg          s_ack = 1'b0,
    output reg  [127:0] s_line = 128'd0,
    // the host's port
    output reg          req_tgl = 1'b0,
    output reg  [25:0]  addr = 26'd0,
    output reg          we = 1'b0,
    output reg  [31:0]  wdata = 32'd0,
    output reg  [3:0]   be = 4'd0,
    input  wire         done_tgl,
    input  wire [127:0] rdata
);
    (* ASYNC_REG = "TRUE" *) reg d1 = 1'b0, d2 = 1'b0;
    reg       d3 = 1'b0, c_seen = 1'b0, active = 1'b0, speech = 1'b0;
    reg [3:0] rest = 4'd0;
    always @(posedge clk) begin
        d1 <= done_tgl; d2 <= d1; d3 <= d2;
        s_ack <= 1'b0;
        if (rest != 4'd0) rest <= rest - 4'd1;
        if (active) begin
            if (d2 != d3) begin
                active <= 1'b0; rest <= GAP;
                if (speech) begin s_ack <= 1'b1; s_line <= rdata; end
                else c_done_tgl <= ~c_done_tgl;
            end
        end else if (rest == 4'd0) begin
            if (c_req_tgl != c_seen) begin
                c_seen <= c_req_tgl; speech <= 1'b0; active <= 1'b1; req_tgl <= ~req_tgl;
                addr <= c_addr; we <= c_we; wdata <= c_wdata; be <= c_be;
            end else if (s_req) begin
                speech <= 1'b1; active <= 1'b1; req_tgl <= ~req_tgl;
                addr <= SPEECH_W + {12'd0, s_addr, 3'b000}; we <= 1'b0;
            end
        end
    end
endmodule
