// The speech synthesizer with its vocabulary ROM in DDR2 (rtl/trx/ti99_vsp.v behind rtl/trx/ti99_drvmux.v) beside Mega99's own (tms5200_wrapper, the ROM in block RAM): the same accesses,
// the same made-up ROM (random bytes, a header byte, LPC frames written by this bench; no TI ROM is used). sh cores/ti99/sim/run_speech.sh
//   A  DDR2 answers in 0.3 - 1 us while the "cartridge cache" uses the port too: every output the same at every clock (data, ready, sound): load address, read byte across lines, read and
//      branch, speak out of the ROM, speak external through the FIFO, status, reset command.
//   B  DDR2 slower than the synthesizer's 6.25 us clock: speech out of the ROM gives the same samples in the same order (it only takes longer).
//   C  the cartridge's requests through the arbiter all come back with their own line, reads and writes, while the synthesizer speaks.
`timescale 1ns / 1ps
module tb;
    reg clk = 0, uclk = 0; always #15 clk = ~clk; always #6.1 uclk = ~uclk;
    reg reset = 1, rs = 0, ws = 0; reg [0:7] dd = 0;
    integer div = 0; reg en = 0; always @(posedge clk) begin div <= (div == 203) ? 0 : div + 1; en <= div == 203; end
    wire [0:7] q_r, q_d; wire rdy_r, rdy_d; wire [0:15] a_r, a_d;
    tms5200_wrapper #(.audio_bits(16), .vsm_size(32768)) refr (.reset(reset), .clk(clk), .clk_en(en), .dd(dd), .dq(q_r), .rs(rs), .ws(ws), .rdy(rdy_r), .int(), .audioout(a_r),
        .wb_adr_i(18'd0), .wb_dat_i(8'd0), .wb_dat_o(), .wb_we_i(1'b0), .wb_sel_i(1'b0), .wb_stb_i(1'b0), .wb_ack_o(), .wb_cyc_i(1'b0));
    wire sreq, sack; wire [14:4] sad; wire [127:0] sln;
    ti99_vsp #(.audio_bits(16)) dut (.reset(reset), .clk(clk), .clk_en(en), .dd(dd), .dq(q_d), .rs(rs), .ws(ws), .rdy(rdy_d), .audioout(a_d), .rom_req(sreq), .rom_addr(sad), .rom_ack(sack), .rom_line(sln));
    // the arbiter and the host's port
    reg creq = 0, cwe = 0; reg [25:0] cad = 0; reg [31:0] cwd = 0; wire cdone;
    wire preq, pwe; wire [25:0] pad; wire [31:0] pwd; wire [3:0] pbe; reg pdone = 0; reg [127:0] prd = 0;
    ti99_drvmux mux (.clk(clk), .c_req_tgl(creq), .c_addr(cad), .c_we(cwe), .c_wdata(cwd), .c_be(4'b0001), .c_done_tgl(cdone), .s_req(sreq), .s_addr(sad), .s_ack(sack), .s_line(sln),
        .req_tgl(preq), .addr(pad), .we(pwe), .wdata(pwd), .be(pbe), .done_tgl(pdone), .rdata(prd));
    reg [7:0] rom [0:32767]; reg [7:0] cart [0:4095];
    integer slow = 0, srv = 0, k, lat; reg p1 = 0, p2 = 0, seen = 0;
    always @(posedge uclk) begin
        p1 <= preq; p2 <= p1;
        if (p2 != seen) begin
            seen <= p2; srv = srv + 1; lat = slow ? 600 + ($random & 511) : 24 + ($random & 63);
            repeat (lat) @(posedge uclk);
            if (pwe) cart[{pad[10:0], 1'b0}] <= pwd[7:0];
            else if (pad[25:14] == 12'h340) for (k = 0; k < 16; k = k + 1) prd[8*k +: 8] <= rom[{pad[13:3], 4'd0} + k];
            else if (pad[25:20] == 6'h0C) for (k = 0; k < 16; k = k + 1) prd[8*k +: 8] <= cart[({pad[10:3], 4'd0} & 12'hFFF) + k];
            else begin errs = errs + 1; $display("FAIL address %h", pad); end
            @(posedge uclk); pdone <= ~pdone;
        end
    end
    // the cartridge's side, as ti99_crom_cache takes its answer: three clocks after the toggle
    integer creads = 0, cwrites = 0, cbad = 0, con = 0; reg cd1 = 0, cd2 = 0, cd3 = 0, cbusy = 0; reg [31:0] rnd = 1;      // one draw a clock (a simulator may split the block below)
    always @(posedge clk) rnd <= $random;
    always @(posedge clk) begin
        cd1 <= cdone; cd2 <= cd1; cd3 <= cd2;
        if (!cbusy) begin
            if (con && rnd[5:0] == 0) begin
                cbusy <= 1; creq <= ~creq; cwe <= rnd[7:6] == 0; cad <= 26'h0C00000 + {rnd[15:8], 3'b000}; cwd <= rnd >> 16;
            end
        end else if (cd2 != cd3) begin
            cbusy <= 0;
            if (cwe) cwrites = cwrites + 1;
            else begin creads = creads + 1; for (k = 0; k < 16; k = k + 1) if (prd[8*k +: 8] !== cart[({cad[10:3], 4'd0} & 12'hFFF) + k]) cbad = cbad + 1; end
        end
    end
    integer errs = 0, diffs = 0, cmp = 0, nz = 0, peak = 0; reg cmp_on = 0;
    always @(negedge clk) if (cmp_on) begin
        cmp = cmp + 1; if (a_r != 0) nz = nz + 1;
        if ($signed(a_r) > peak) peak = $signed(a_r);
        if ({q_r, rdy_r, a_r} !== {q_d, rdy_d, a_d}) begin if (diffs == 0) $display("first difference at %0t: %h %b %h / %h %b %h", $time, q_r, rdy_r, a_r, q_d, rdy_d, a_d); diffs = diffs + 1; end
    end
    // accesses as the CPU makes them: the strobe stays until ready
    task wrb(input [7:0] v); begin @(posedge clk); #1 dd = v; ws = 1; @(posedge clk); while (!(rdy_r && rdy_d)) @(posedge clk); #1 ws = 0; repeat (40) @(posedge clk); end endtask
    reg [7:0] g;
    function [7:0] rv(input [7:0] v); rv = {v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7]}; endfunction     // the chip sends a byte's low bit first and the CPU reads that as its high bit
    task rdb; begin @(posedge clk); #1 rs = 1; @(posedge clk); while (!(rdy_r && rdy_d)) @(posedge clk); #1 g = q_d; rs = 0; repeat (40) @(posedge clk); end endtask
    task la(input [17:0] ad); integer i; begin for (i = 0; i < 5; i = i + 1) wrb({4'h4, ad[4*i +: 4] & (i == 4 ? 4'h3 : 4'hF)}); end endtask
    task rd1(input [7:0] want, input [8*40:1] nm); begin wrb(8'h10); repeat (6000) @(posedge clk); rdb; if (g !== want) begin errs = errs + 1; $display("FAIL %0s: read %h want %h", nm, g, want); end end endtask
    // LPC frames of the TMS5200, the bits low end first
    integer bp; task bits(input integer base, input [9:0] v, input integer n); integer i; begin for (i = n - 1; i >= 0; i = i - 1) begin rom[base + bp / 8][bp % 8] = v[i]; bp = bp + 1; end end endtask
    task phrase(input integer base, input integer frames, input integer seed); integer f, s; begin
        bp = 0; s = seed;
        for (f = 0; f < frames; f = f + 1) begin
            bits(base, 6 + ($random(s) & 7), 4); bits(base, 0, 1); bits(base, (f % 5 == 4) ? 0 : 10 + ($random(s) & 31), 6);
            bits(base, $random(s) & 31, 5); bits(base, $random(s) & 31, 5); bits(base, $random(s) & 15, 4); bits(base, $random(s) & 15, 4);
            if (f % 5 != 4) begin bits(base, $random(s) & 15, 4); bits(base, $random(s) & 15, 4); bits(base, $random(s) & 15, 4); bits(base, $random(s) & 7, 3); bits(base, $random(s) & 7, 3); bits(base, $random(s) & 7, 3); end
        end
        bits(base, 15, 4); bits(base, 0, 8);
    end endtask
    // the samples of the two in test B, in order
    reg [15:0] sr [0:16383], sd [0:16383]; integer nr = 0, nd = 0, rec = 0, i, bad;
    reg tr = 0, tdl = 0;
    always @(posedge clk) begin
        if (en) tr <= refr.t11; if (dut.ce) tdl <= dut.t11;
        if (rec && en && refr.t11 && (nr > 0 || a_r != 0) && nr < 16384) begin sr[nr] = a_r; nr = nr + 1; end
        if (rec && dut.ce && dut.t11 && (nd > 0 || a_d != 0) && nd < 16384) begin sd[nd] = a_d; nd = nd + 1; end
    end
    task chk(input [8*40:1] nm); begin
        if (diffs != 0) begin errs = errs + 1; $display("FAIL %0s: %0d of %0d clocks differ", nm, diffs, cmp); end else $display("ok   %0s: %0d clocks the same (sound in %0d)", nm, cmp, nz);
        diffs = 0; cmp = 0; nz = 0; end endtask
    initial begin
        for (i = 0; i < 32768; i = i + 1) rom[i] = $random;
        for (i = 0; i < 4096; i = i + 1) cart[i] = $random;
        rom[0] = 8'h55; phrase(16'h1237, 8, 5); phrase(16'h5FF9, 8, 77); rom[16'h200F] = 8'h37; rom[16'h2010] = 8'h12;
        for (i = 0; i < 32768; i = i + 1) refr.vsm.rom[i] = rom[i];
        repeat (3000) @(posedge clk); reset = 0; con = 1; repeat (12000) @(posedge clk);
        cmp_on = 1;
        la(0); rd1(8'hAA, "byte 0 (the header the TI looks for)"); for (i = 1; i < 20; i = i + 1) rd1(rv(rom[i]), "next bytes");
        la(18'h7FFE); rd1(rv(rom[32766]), "7FFE"); rd1(rv(rom[32767]), "7FFF");
        chk("load address and read byte");
        la(18'h200F); wrb(8'h30); repeat (12000) @(posedge clk); rd1(rv(rom[16'h1237]), "after the branch"); chk("read and branch over a line's end");
        la(18'h1237); wrb(8'h50); repeat (3000000) @(posedge clk); rdb; if (!g[7]) begin errs = errs + 1; $display("FAIL not talking"); end repeat (6500000) @(posedge clk); rdb; if (g[7]) begin errs = errs + 1; $display("FAIL still talking"); end
        if (nz < 100000 || peak < 2000) begin errs = errs + 1; $display("FAIL no speech: %0d, peak %0d", nz, peak); end
        chk("speak out of the ROM");
        wrb(8'h60); for (i = 0; i < 16; i = i + 1) wrb(rom[16'h5FF9 + i]);
        for (i = 16; i < 58; i = i + 1) wrb(rom[16'h5FF9 + i]);
        repeat (9000000) @(posedge clk); rdb; if (nz < 100000) begin errs = errs + 1; $display("FAIL no speak external: %0d", nz); end
        chk("speak external"); wrb(8'h70); repeat (30000) @(posedge clk); rdb; chk("reset command, status");
        cmp_on = 0; $display("     peak %0d of 32767, %0d port requests", peak, srv);
        slow = 1; la(18'h1237); repeat (20000) @(posedge clk); rec = 1; wrb(8'h50); repeat (9000000) @(posedge clk); rec = 0; bad = 0;
        for (i = 0; i < 1500; i = i + 1) if (sr[i] !== sd[i]) bad = bad + 1;
        if (bad != 0 || nr < 1500 || nd < 1500) begin errs = errs + 1; $display("FAIL slow DDR2: %0d samples differ (%0d, %0d)", bad, nr, nd); end else $display("ok   DDR2 slower than the synthesizer's clock: 1500 samples the same");
        con = 0; repeat (3000) @(posedge clk);
        if (cbad != 0 || creads < 1000 || cwrites < 200) begin errs = errs + 1; $display("FAIL cartridge: %0d wrong bytes, %0d reads, %0d writes", cbad, creads, cwrites); end
        else $display("ok   cartridge beside it: %0d reads and %0d writes, every line its own", creads, cwrites);
        if (errs == 0) $display("PASS speech"); else $display("FAIL speech: %0d", errs);
        $finish;
    end
endmodule
