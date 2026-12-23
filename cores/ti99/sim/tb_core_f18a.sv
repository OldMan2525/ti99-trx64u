// The whole ti99_core with the F18A (GHDL netlist, sim/f18a_netlist.sh) as the video chip: the 640 x 480 picture path into the host's frame buffer ring (two ti99_pixw
// writers, the chip chosen by CFG b5 at a reset), against the F18A's own VGA output:
//   - a stand-in console ROM (made up, 9900 code) waits for the frame flag in the VDP status and writes a new backdrop colour (VR7) after each one, so successive frames differ;
//   - every announced buffer (frame_tgl, fb_latest) must equal one of the last two frames the F18A itself drew (the announce comes as the last row is written, before the F18A's vsync: the frame just drawn is the slot still being filled), pixel for pixel, widened to RGB565 as ti99_core.v does:
//     whole frames, no row of another frame (no tearing at the flip), 480 rows of 80 words each;
//   - the writer never writes into the buffer just announced nor into the one announced before it;
//   - then CFG b5 = 0 and a reset: the TMS9918A's writer takes over (240 rows of 35 words per frame, the F18A's writer silent), and back to the F18A with b5 = 1 and a reset;
//   - then 12 switches each way at a chosen offset into a line of the chip in force (so the DDR2 port changes hands at every phase of a line, from the first word to the last): the port sees whole
//     lines only (every line is 80 or 35 consecutive words of one writer, no word of another writer inside it), and the frame toggle makes no event at a switch (the number of events the app sees equals
//     the number of frames the two writers completed), and the chip comes back after the sweep (a last clean switch each way, every announce complete and equal to an F18A frame).
// Ready of the DDR2 port at random as in tb_core.v. Verilator (--binary --timing); sh cores/ti99/sim/run_f18a_core.sh
`timescale 1ns/1ps
module tb_core_f18a;
  reg sys_clk = 0, cpu_clk = 0, mclk = 0, ui_clk = 0;
  always #15.278 sys_clk = ~sys_clk;           // 32.7257 MHz (NTSC System Mode)
  always #5.0 cpu_clk = ~cpu_clk;
  always #40.69 mclk = ~mclk;
  always #6.15 ui_clk = ~ui_clk;
  reg sys_rst = 1, reset_req = 0;
  reg cw_we = 0; reg [16:0] cw_addr = 0; reg [7:0] cw_wdata = 0;
  wire [26:0] e_addr; wire [2:0] e_cmd; wire e_en, e_wdf_wren; wire [127:0] e_wdf_data;
  reg e_rdy = 0;
  ti99_core dut (
    .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .mclk(mclk), .vmode(2'd1), .reset_req(reset_req), .halt_req(1'b0), .halted(), .running(),
    .keys(64'd0), .joy1(5'd0), .joy2(5'd0), .restore(1'b0),
    .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_done_tgl(), .dma_rdata(),
    .pix_color(), .pix_x(), .pix_y(), .audio_l(), .audio_r(),
    .cw_we(cw_we), .cw_re(1'b0), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(), .cw_ack(), .cw_irq(),
    .px_we(), .px_re(), .px_rdata(8'd0), .px_ev_vsync(1'b0), .px_ev_flip(1'b0), .build(32'd0), .ddr_cal(64'd0),
    .dbg_re(1'b0), .dbg_addr(12'd0), .j_rdata(), .j_rvalid(),
    .ui_clk(ui_clk), .ui_rst(1'b0),
    .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(), .e_wdf_wren(e_wdf_wren),
    .drv_tgl(), .drv_addr(), .drv_we(), .drv_wdata(), .drv_be(), .drv_done_tgl(1'b0), .drv_done_rdata(128'd0));

  // ---------------------------------------------------------------- the F18A's own picture, captured at its 25 MHz enable
  reg [15:0] cap [0:3][0:480*640-1];
  integer fx = 0, fy = -1, slot = 0, fcount = 0;
  reg fb_d = 1, fv_d = 1;
  wire [15:0] f565 = {dut.f18a_red, dut.f18a_red[3], dut.f18a_grn, dut.f18a_grn[3:2], dut.f18a_blu, dut.f18a_blu[3]};
  always @(posedge cpu_clk) if (dut.f18a_ce && dut.f18a_sel) begin
    if (!dut.f18a_blank && fb_d) begin fx = 0; fy = fy + 1; end
    if (!dut.f18a_blank) begin
      if (fy >= 0 && fy < 480 && fx < 640) cap[slot][fy * 640 + fx] <= f565;
      fx = fx + 1;
    end
    fb_d <= dut.f18a_blank;
    fv_d <= dut.f18a_vsync;
    if (!dut.f18a_vsync && fv_d) begin fcount = fcount + 1; slot = (slot + 1) & 3; fy = -1; end
  end

  // ---------------------------------------------------------------- the host's DDR2 port: four buffers
  reg [15:0] fbm [0:3][0:480*640-1];
  integer words [0:3];
  integer idx, buf_i, rem_i, row_i, col_i, j, wr_tms = 0, wr_f18a = 0, bad_buf = 0, sw_bad = 0;
  reg stale = 0;      // after a switch the new writer's own frame counter decides where it starts: until its first announce it may write into the buffer the old chip announced last
  integer seed = 5;
  integer ann_last = -1, ann_prev = -1;
  integer lw_cnt = 0, lw_brk = 0, lw_lines = 0, lw_last = 0, n_ev = 0, n_real = 0;
  reg lw_f = 0, wf = 0, sweep = 0;
  always @(dut.frame_tgl) n_ev = n_ev + 1;                    // what the app sees
  always @(dut.pixw.ftgl_i) n_real = n_real + 1;              // what the writers completed
  always @(dut.pixw_f18a.ftgl_i) n_real = n_real + 1;
  always @(posedge ui_clk) begin
    e_rdy <= ($random(seed) & 3) != 0;
    if (e_en && e_rdy && e_cmd == 3'b000) begin
      idx = e_addr - 27'h0E80000; buf_i = idx / 27'h80000; rem_i = idx % 27'h80000;
      if (dut.f18a_sel) begin row_i = rem_i / 640; col_i = rem_i % 640; wr_f18a = wr_f18a + 1; end
      else begin row_i = rem_i / 280; col_i = rem_i % 280; wr_tms = wr_tms + 1; end
      if (buf_i == ann_last || buf_i == ann_prev) begin if (stale) sw_bad = sw_bad + 1; else bad_buf = bad_buf + 1; end
      // a line is 80 (F18A) or 35 (TMS9918A) consecutive words of one writer
      wf = dut.pixw_f18a.e_en_i;
      if (lw_cnt != 0 && (wf != lw_f || e_addr != lw_last + 8)) begin lw_brk = lw_brk + 1; lw_cnt = 0; end
      lw_cnt = lw_cnt + 1; lw_last = e_addr; lw_f = wf;
      if (lw_cnt == (wf ? 80 : 35)) begin lw_cnt = 0; lw_lines = lw_lines + 1; end
      words[buf_i] = words[buf_i] + 1;
      for (j = 0; j < 8; j = j + 1) fbm[buf_i][row_i * 640 + col_i + j] <= e_wdf_data[16 * j +: 16];
    end
  end

  // ---------------------------------------------------------------- the announced frames
  integer r0, r1, errs = 0, ann_ok = 0, ann_n = 0, ann_words_bad = 0, best, m0, m1, p, lat, cs;
  integer phase_ann = 0;
  integer want_words;
  task on_announce;
    begin
      lat = dut.fb_latest[1:0]; ann_n = ann_n + 1; phase_ann = phase_ann + 1;
      want_words = dut.f18a_sel ? 480 * 80 : 240 * 35;
      if (!sweep && words[lat] != want_words) begin ann_words_bad = ann_words_bad + 1; $display("  announce %0d: buffer %0d holds %0d words, want %0d", ann_n, lat, words[lat], want_words); end
      if (dut.f18a_sel) $display("  announce %0d: buffer %0d, corner pixel %04x, F18A VR7 %02x, centre pixel %04x, VDP reads %0d writes %0d", ann_n, lat, fbm[lat][479 * 640 + 639], {dut.tib.g_f18a.f18a.f18a.inst_cpu.reg7h, dut.tib.g_f18a.f18a.f18a.inst_cpu.reg7l}, fbm[lat][240 * 640 + 320], n_csr, n_csw);
      if (!sweep && dut.f18a_sel && fcount >= 3) begin
        m0 = 0; m1 = 0;
        for (p = 0; p < 480 * 640; p = p + 1) begin
          if (fbm[lat][p] !== cap[slot][p]) m0 = m0 + 1;
          if (fbm[lat][p] !== cap[(slot + 3) & 3][p]) m1 = m1 + 1;
        end
        best = (m0 < m1) ? m0 : m1;
        if (best == 0) ann_ok = ann_ok + 1;
        else begin
          errs = errs + 1; $display("FAIL announce %0d: buffer %0d differs from the F18A's last two frames in %0d / %0d pixels", ann_n, lat, m0, m1);
          r0 = -1; r1 = 0;
          for (p = 0; p < 480 * 640; p = p + 1) if (fbm[lat][p] !== cap[(m0 < m1) ? slot : ((slot + 3) & 3)][p]) begin if (r0 < 0) r0 = p / 640; r1 = p / 640; end
          $display("  differing rows %0d .. %0d, fcount %0d", r0, r1, fcount);
        end
      end
      words[lat] = 0; ann_prev = stale ? -1 : ann_last; ann_last = lat; stale = 0;
    end
  endtask
  integer n_csr = 0, n_csw = 0;
  always @(posedge sys_clk) begin if (dut.tib.vdp_csr) n_csr = n_csr + 1; if (dut.tib.vdp_csw) n_csw = n_csw + 1; end
  always @(dut.frame_tgl) if (!sys_rst) on_announce;

  // ---------------------------------------------------------------- the stand-in console ROM and the run
  reg [15:0] prog [0:31];
  integer i, k;
  task cfg_write(input [7:0] v);
    begin @(posedge cpu_clk); cw_addr <= 17'h000A1; cw_wdata <= v; cw_we <= 1; @(posedge cpu_clk); cw_we <= 0; repeat (4) @(posedge cpu_clk); end
  endtask
  task do_reset;
    begin stale = 1; @(posedge sys_clk); reset_req <= 1; repeat (40) @(posedge sys_clk); reset_req <= 0; end
  endtask
  // the sweep: wait for the writer of the chip in force to be in a line, k ui_clk cycles later change the chip (CFG b5 and a reset, as the app does)
  integer w_n, kf, kt, it, ev0, real0, bad0, evb;
  task wait_line(input f);
    begin
      w_n = 0;
      while ((f ? dut.pixw_f18a.us : dut.pixw.us) == 0 && w_n < 20000000) begin @(posedge ui_clk); w_n = w_n + 1; end
      if (w_n >= 20000000) begin errs = errs + 1; $display("FAIL no line of the %0s writer", f ? "F18A's" : "TMS9918A's"); end
    end
  endtask
  task switch_at(input to_f18a, input integer k);
    begin
      wait_line(!to_f18a);
      repeat (k) @(posedge ui_clk);
      cfg_write(to_f18a ? 8'h2C : 8'h0C); do_reset;
    end
  endtask
  // before a switch, run until the two writers' frame toggles differ: a mux of the two toggles by the chip would then show the app an event of no frame at the switch
  task toggles_apart;
    begin
      w_n = 0;
      while (dut.pixw.ftgl_i == dut.pixw_f18a.ftgl_i && w_n < 4) begin wait_ann(1); w_n = w_n + 1; end
    end
  endtask
  task wait_ann(input integer n);
    begin phase_ann = 0; while (phase_ann < n) @(posedge sys_clk); end
  endtask
  initial begin
    for (i = 0; i < 4; i = i + 1) words[i] = 0;
    for (i = 0; i < 4096; i = i + 1) begin dut.tib.rom.romh[i] = 8'h10; dut.tib.rom.roml[i] = 8'hFF; end       // JMP $ everywhere
    // reset vector WP >83E0, PC >0010; program at >0010:  LI R1,>0100; L: MOVB @>8802,R0; JLT +1; JMP L; MOVB R1,@>8C02; LI R2,>8700; MOVB R2,@>8C02; AI R1,>0100; JMP (back to L)
    prog[0] = 16'h83E0; prog[1] = 16'h0010;
    prog[8] = 16'h0201; prog[9] = 16'h0100; prog[10] = 16'hD020; prog[11] = 16'h8802; prog[12] = 16'h1101; prog[13] = 16'h10FC;
    prog[14] = 16'hD801; prog[15] = 16'h8C02; prog[16] = 16'h0202; prog[17] = 16'h8700; prog[18] = 16'hD802; prog[19] = 16'h8C02;
    prog[20] = 16'h0221; prog[21] = 16'h0100; prog[22] = 16'h10F3;
    for (i = 0; i < 2; i = i + 1) begin dut.tib.rom.romh[i] = prog[i][15:8]; dut.tib.rom.roml[i] = prog[i][7:0]; end
    for (i = 8; i < 23; i = i + 1) begin dut.tib.rom.romh[i] = prog[i][15:8]; dut.tib.rom.roml[i] = prog[i][7:0]; end
    repeat (10) @(posedge cpu_clk);
    cfg_write(8'h2C);                                    // CFG b5: the F18A, b3 b2 as the reset value
    repeat (20) @(posedge sys_clk); sys_rst = 0;
    $display("phase 1: F18A selected at power-on");
    wait_ann(10);
    $display("phase 1: %0d announces, %0d identical to an F18A frame, %0d with a wrong word count, overruns %0d, writes by the F18A's writer %0d by the TMS writer %0d", phase_ann, ann_ok, ann_words_bad, dut.fb_over, wr_f18a, wr_tms);
    k = ann_ok; evb = n_ev - n_real;           // events the app saw minus frames the writers completed, from here on: no event may come from a switch
    if (ann_ok < 6) begin errs = errs + 1; $display("FAIL phase 1: fewer than 6 compared announces (%0d)", ann_ok); end
    if (wr_tms != 0) begin errs = errs + 1; $display("FAIL phase 1: the TMS writer wrote %0d words while the F18A was chosen", wr_tms); end
    // ---- to the TMS9918A
    cfg_write(8'h0C); do_reset; wr_tms = 0; wr_f18a = 0;
    for (i = 0; i < 4; i = i + 1) words[i] = 0;
    $display("phase 2: TMS9918A after a reset");
    wait_ann(4); wait_ann(6);
    $display("phase 2: TMS: announces %0d, wrong word counts %0d (since the start), writes by the TMS writer %0d by the F18A's %0d, sel=%0d", phase_ann, ann_words_bad, wr_tms, wr_f18a, dut.f18a_sel);
    if (dut.f18a_sel || wr_f18a != 0 || wr_tms == 0) begin errs = errs + 1; $display("FAIL phase 2: the F18A's writer is not silent / the TMS writer did not run"); end
    // ---- back to the F18A
    toggles_apart;
    cfg_write(8'h2C); do_reset; wr_tms = 0; wr_f18a = 0; ann_ok = 0;
    for (i = 0; i < 4; i = i + 1) words[i] = 0;
    $display("phase 3: F18A again after a reset");
    wait_ann(4); wait_ann(8);
    $display("phase 3: F18A: announces %0d, identical to an F18A frame %0d, writes by the F18A's writer %0d by the TMS writer %0d, sel=%0d", phase_ann, ann_ok, wr_f18a, wr_tms, dut.f18a_sel);
    if (!dut.f18a_sel || wr_tms != 0 || ann_ok < 4) begin errs = errs + 1; $display("FAIL phase 3: not back on the F18A's writer, or fewer than 4 compared announces"); end
    // ---- the port changes hands at every phase of a line
    $display("phase 4: 12 switches each way, in a line of the chip in force");
    toggles_apart;
    sweep = 1; lw_brk = 0; lw_lines = 0; bad0 = bad_buf;
    for (it = 0; it < 12; it = it + 1) begin
      kf = it * 53; kt = it * 23;                         // an F18A line is about 600 ui_clk cycles, a TMS9918A line about 250
      switch_at(1'b0, kf);                                // F18A -> TMS9918A, kf cycles into an F18A line
      wait_line(1'b0);
      switch_at(1'b1, kt);                                // TMS9918A -> F18A, kt cycles into a TMS9918A line
      wait_line(1'b1);
    end
    repeat (200) @(posedge sys_clk);
    sweep = 0;
    $display("phase 4: %0d whole lines at the port, %0d broken", lw_lines, lw_brk);
    bad_buf = bad0;                                       // a switch is not a flip of the ring (section 8, item 6)
    if (lw_brk != 0) begin errs = errs + 1; $display("FAIL %0d lines were broken by a switch (a line is 80 or 35 consecutive words of one writer)", lw_brk); end
    // and the machine is intact after the sweep: a clean switch each way
    cfg_write(8'h0C); do_reset; wr_tms = 0; wr_f18a = 0; for (i = 0; i < 4; i = i + 1) words[i] = 0;
    wait_ann(2); wait_ann(4);
    if (dut.f18a_sel || wr_f18a != 0 || wr_tms == 0) begin errs = errs + 1; $display("FAIL phase 4: the TMS9918A did not come back"); end
    cfg_write(8'h2C); do_reset; wr_tms = 0; wr_f18a = 0; ann_ok = 0; for (i = 0; i < 4; i = i + 1) words[i] = 0;
    wait_ann(2); wait_ann(5);
    $display("phase 4: after the sweep: F18A again, %0d announces identical to an F18A frame", ann_ok);
    if (!dut.f18a_sel || wr_tms != 0 || ann_ok < 3) begin errs = errs + 1; $display("FAIL phase 4: the F18A did not come back"); end
    repeat (20) @(posedge sys_clk);
    $display("frame events the app saw %0d, frames the writers completed %0d (from the first compared announce on: %0d against %0d)", n_ev, n_real, n_ev - n_real, evb);
    if (n_ev - n_real != evb) begin errs = errs + 1; $display("FAIL a switch made a frame event the writers did not (the app saw %0d, the writers completed %0d, at the start %0d apart)", n_ev, n_real, evb); end
    if (bad_buf != 0) begin errs = errs + 1; $display("FAIL the writer touched an announced buffer %0d times", bad_buf); end
    else $display("ok   the writer never touched the buffer just announced nor the one before (%0d words of the first frames after the switches landed in the buffer the old chip had announced: its picture, replaced by the new chip's)", sw_bad);
    if (ann_words_bad != 0) begin errs = errs + 1; $display("FAIL %0d announced buffers were not complete", ann_words_bad); end
    $display("%s: %0d errors", errs ? "FAIL" : "PASS ti99_core_f18a", errs);
    $finish;
  end
  initial begin #3000000000; $display("FAIL timeout, announces %0d", ann_n); $finish; end
endmodule
