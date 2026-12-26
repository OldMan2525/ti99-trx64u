// SPDX-License-Identifier: GPL-3.0-or-later
// TI-99/4A core: the speech synthesizer. Mega99's TMS5200 (tms5200_vsp, tms5200_dac: unchanged but for the tables written inline) with its vocabulary ROM in DDR2 instead of 32 KB of block
// RAM (mainboard.v INCLUDE_VSP = 2; Mega99's own tms5200_wrapper with INCLUDE_VSP = 1). The vocabulary chips (two TMS6100, cd2325a and cd2326a, from the person's stick) are ti99_vsm
// below. The synthesizer waits for a ROM byte: `clk_en` (160 kHz, 6.25 us apart) is held back while the ROM is busy, so a slow DDR2 answer makes the speech a hair longer, never wrong.
`timescale 1ns / 1ps
module ti99_vsp #(
    parameter audio_bits = 16
) (
    input  wire        reset,
    input  wire        clk,
    input  wire        clk_en,          // ROMCLK, 160 kHz (one clk wide)
    input  wire [0:7]  dd,
    output wire [0:7]  dq,
    input  wire        rs,
    input  wire        ws,
    output wire        rdy,
    output wire [0:(audio_bits-1)] audioout,
    // the vocabulary ROM's line port (ti99_drvmux.v): req is held until ack (one clk), the line is valid with ack
    output wire        rom_req,
    output wire [14:4] rom_addr,
    input  wire        rom_ack,
    input  wire [127:0] rom_line
);
    wire       t11, io, m0, m1, add8_in, busy;
    wire [0:3] add_out;

    // an enable that falls into a ROM fetch is kept and given when the fetch is done
    reg        pend = 1'b0;
    wire       ce = (clk_en | pend) & ~busy;
    always @(posedge clk) pend <= (clk_en | pend) & busy;

    tms5200_vsp vsp (.reset(reset), .clk(clk), .clk_en(ce), .t11(t11), .io(io), .dd(dd), .dq(dq), .rs(rs), .ws(ws), .rdy(rdy), .int(),
        .add_out(add_out), .add8_in(add8_in), .m0(m0), .m1(m1), .promout());
    ti99_vsm vsm (.clk(clk), .reset(reset), .clk_en(ce), .m0(m0), .m1(m1), .add8(add_out[0]), .add4(add_out[1]), .add2(add_out[2]), .add1(add_out[3]),
        .data_out(add8_in), .busy(busy), .rom_req(rom_req), .rom_addr(rom_addr), .rom_ack(rom_ack), .rom_line(rom_line));
    tms5200_dac #(.audio_bits(audio_bits)) dac (.clk(clk), .clk_en(ce), .t11(t11), .io(io), .audioout(audioout));
endmodule

// The two TMS6100 vocabulary ROMs: the commands of Mega99's tms6100_vsm (load address by nibbles, read bit by bit, read and branch), the bytes out of a 16 byte line that is fetched
// from DDR2 when the address leaves it. Above 32 KB there is no chip: zeros.
module ti99_vsm (
    input  wire        clk,
    input  wire        reset,           // also empties the line: the app writes the ROM while the machine is in reset
    input  wire        clk_en,
    input  wire        m0, m1,
    input  wire        add8, add4, add2, add1,
    output wire        data_out,
    output wire        busy,
    output reg         rom_req = 1'b0,
    output reg  [14:4] rom_addr = 11'd0,
    input  wire        rom_ack,
    input  wire [127:0] rom_line
);
    reg [17:0]  a = 18'd0;              // the byte address
    reg [7:0]   prefetch = 8'd0, sh = 8'd0, lo = 8'd0;
    reg [2:0]   bitcnt = 3'd0, lp = 3'd0;
    reg [127:0] line = 128'd0;
    reg [14:4]  tag = 11'd0;
    reg         valid = 1'b0;

    // 0 idle, 1 the byte at a into the prefetch register, 2 / 3 the two bytes of a branch address (low, high) and then 1 at the new address
    reg [1:0]   op = 2'd0;
    assign busy = op != 2'd0;
    wire        chip = a[17:15] == 3'd0;
    wire        hit  = !chip || (valid && tag == a[14:4]);
    wire [7:0]  b    = chip ? line[8 * a[3:0] +: 8] : 8'h00;
    assign data_out = sh[0];

    always @(posedge clk) begin
        if (rom_ack && rom_req) begin rom_req <= 1'b0; line <= rom_line; tag <= rom_addr; valid <= 1'b1; end
        if (op != 2'd0) begin
            if (hit) begin
                a <= a + 18'd1;
                case (op)
                2'd1:    begin prefetch <= b; op <= 2'd0; end
                2'd2:    begin lo <= b; op <= 2'd3; end
                default: begin a <= {a[17:14], b[5:0], lo}; op <= 2'd1; end
                endcase
            end else if (!rom_req) begin rom_req <= 1'b1; rom_addr <= a[14:4]; end
        end else if (clk_en)
            case ({m0, m1})
            2'b01: begin                                                 // load address, a nibble at a time, the lowest first
                case (lp)
                3'd0: a[3:0]   <= {add8, add4, add2, add1};
                3'd1: a[7:4]   <= {add8, add4, add2, add1};
                3'd2: a[11:8]  <= {add8, add4, add2, add1};
                3'd3: a[15:12] <= {add8, add4, add2, add1};
                3'd4: a[17:16] <= {add2, add1};
                default: ;
                endcase
                if (lp != 3'd7) lp <= lp + 3'd1;
                bitcnt <= 3'd7;
            end
            2'b10: begin                                                 // read: one bit
                lp <= 3'd0;
                sh <= bitcnt == 3'd0 ? prefetch : {1'b0, sh[7:1]};
                if (bitcnt == 3'd7) op <= 2'd1;
                bitcnt <= bitcnt + 3'd1;
            end
            2'b11: begin op <= 2'd2; bitcnt <= 3'd0; end                  // read and branch
            default: ;
            endcase
        if (reset) begin valid <= 1'b0; op <= 2'd0; rom_req <= rom_req & ~rom_ack; end   // a request on its way is taken to its end (its line is not kept: valid stays 0)
    end
endmodule
