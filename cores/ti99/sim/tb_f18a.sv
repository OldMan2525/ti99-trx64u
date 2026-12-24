// The F18A behind its bridge (ti99_f18a.v) and the machine's TMS9918A (Mega99's tms9918_wrapper.v) side by side, both driven by the same CPU accesses from an op file
// (+ops=<file>, written by sim/f18a_bench.py), their pictures dumped (+out=<dir>) for the checker. Verilator (--binary --timing); the F18A is the GHDL netlist
// (sim/f18a_netlist.sh). Ops, one a line:  W m xx | R m | GAP n | DUMP name | WAITUS n | RESET | RESETMID n | WAITINT us | NOTE text | WRN m xx n
//   W / R   a CPU access (m = the mode line: 1 register/address port, 0 data port)       GAP   sys_clk cycles the CPU waits between accesses (default 40)
//   DUMP    the next complete frame of each chip -> <dir>/<name>.f18a (640 x 480 RGB444, hex rows) and <name>.tms (the VDP's colour indices, hex rows, the active area)
//   DUMPT   as DUMP, while the CPU writes 55 to the F18A's data port all the time (every 40 sys_clk cycles; the scenario sets VR48 = 0 and an address nothing shows)
//   RESET   both chips reset (10 sys_clk)        RESETMID n   a write on the F18A, the reset n sys_clk cycles into it (the CPU in reset drops the access with it)
//   RESETACC n k   as RESETMID n with a reset of 2 cycles, then k cycles after it a status read on the F18A alone; it reports whether the bridge answered before the F18A had executed it (early) and whether it answered at all
//   SHOWINT prints the interrupt lines of both chips (after 4 sys_clk cycles)
//   WRN     the write xx n times back to back at the CPU's full speed (the ready of the bridge is the only wait)
`timescale 1ns/1ps
module tb_f18a;
  reg sys_clk = 0, f_clk = 0;
  always #15.278 sys_clk = ~sys_clk;        // 32.7257 MHz (NTSC System Mode)
  always #5 f_clk = ~f_clk;                 // the host's 100 MHz cpu_clk, unrelated phase
  reg reset = 1;
  reg csr = 0, csw = 0, mode = 0; reg [0:7] cd = 0;
  reg tcsr = 0, tcsw = 0;
  wire [0:7] cq, tcq; wire ipend, ready, fce, blank, hs, vs; wire [0:3] fr, fg, fb;
  wire tipend;
  ti99_f18a f18a(.sys_clk(sys_clk), .reset(reset), .enable(1'b1), .cd(cd), .cq(cq), .csr(csr), .csw(csw), .mode(mode), .int_pending(ipend), .ready(ready),
    .f18a_clk(f_clk), .f18a_ce(fce), .blank(blank), .hsync(hs), .vsync(vs), .red(fr), .grn(fg), .blu(fb));
  // the TMS9918A at the machine's pixel enable (5.3693 MHz of 32.7257 MHz)
  integer nco = 0, nco_n = 0;
  reg ven = 0, ven_n = 0;
  always @(posedge sys_clk) begin
    nco = nco + 5369318; if (nco >= 32725694) begin nco = nco - 32725694; ven <= 1; end else ven <= 0;
    nco_n = nco + 5369318; ven_n <= (nco_n >= 32725694);
  end
  wire tsh, tsv, tcb, tcen, text; wire [0:3] tcol; wire [0:13] tdbg; wire [0:7] twb; wire twback;
  tms9918_wrapper vdp(.reset(reset), .clk(sys_clk), .clk_en(ven), .clk_en_next(ven_n), .sync_h(tsh), .sync_v(tsv), .cburst(tcb), .color(tcol), .color_en(tcen), .extvideo(text),
    .cd(cd), .cq(tcq), .csr(tcsr), .csw(tcsw), .mode(mode), .int_pending(tipend),
    .wb_adr_i(15'd0), .wb_dat_i(8'd0), .wb_dat_o(twb), .wb_we_i(1'b0), .wb_sel_i(1'b1), .wb_stb_i(1'b0), .wb_ack_o(twback), .wb_cyc_i(1'b0), .debug_vdp_addr(tdbg));

  // ---------------------------------------------------------------- picture capture
  reg [11:0] fimg [0:640*480-1];
  reg [3:0]  timg [0:512*300-1];
  integer fx = 0, fy = -1, tx = 0, ty = -1, fw = 0, fh = 0, tw = 0, th = 0;
  reg fcap = 0, tcap = 0, fdone = 0, tdone = 0, fstart = 0, tstart = 0;
  reg fb_d = 1, fv_d = 1, tcen_d = 0, tsv_d = 0, tvb = 1;
  integer fframes = 0, tframes = 0;
  // F18A: a frame ends at the falling edge of its vsync (active low); lines start when blank goes low
  always @(posedge f_clk) if (fce) begin
    if (!blank && fb_d) begin fx = 0; fy = fy + 1; end
    if (!blank) begin
      if (fcap && fstart && fy >= 0 && fy < 480 && fx < 640) fimg[fy * 640 + fx] <= {fr, fg, fb};
      fx = fx + 1;
      if (fx > fw) fw = fx;
    end
    if (blank && !fb_d && fy + 1 > fh) fh = fy + 1;
    fb_d <= blank;
    fv_d <= vs;
    if (!vs && fv_d) begin           // vsync begins: the frame just drawn is complete
      if (fcap && fstart) begin fdone <= 1; fcap <= 0; end
      if (fcap && !fstart) fstart <= 1;
      fframes = fframes + 1;
      fy = -1;
    end
  end
  // TMS: vblank starts with the vsync (either polarity) and ends at the first line with colour, as ti99_core does
  integer trow = -1;
  always @(posedge sys_clk) if (ven) begin
    tsv_d <= tsv;
    if (tcen && !tcen_d) begin tx = 0; trow = trow + 1; end
    if (tcen) begin
      if (tcap && tstart && trow >= 0 && trow < 300 && tx < 512) timg[trow * 512 + tx] <= tcol;
      tx = tx + 1; if (tx > tw) tw = tx;
    end
    if (!tcen && tcen_d && trow + 1 > th) th = trow + 1;
    tcen_d <= tcen;
    if (tsv && !tsv_d) begin
      if (tcap && tstart) begin tdone <= 1; tcap <= 0; end
      if (tcap && !tstart) tstart <= 1;
      tframes = tframes + 1;
      trow = -1;
    end
  end

`ifdef DBG5
  always @(f18a.f18a.inst_cpu.reg5) $display("REG5 t=%0t = %02x (io=%0d sel=%0d regaddr=%04x)", $time, f18a.f18a.inst_cpu.reg5, f18a.f18a.inst_cpu.io_state, f18a.f18a.inst_cpu.reg_sel, f18a.f18a.inst_cpu.regaddr);
  always @(f18a.f18a.inst_cpu.reg6) $display("REG6 t=%0t = %02x", $time, f18a.f18a.inst_cpu.reg6);
  integer d5 = 0;
  always @(posedge f_clk) if (f18a.f18a.inst_sprites.sprt_5s && d5 < 8) begin d5 = d5 + 1;
    $display("5TH t=%0t spnum=%0d active=%0d vdin=%02x vaddr=%04x satba=%02x stop=%b sprite_max=%0d", $time, f18a.f18a.inst_sprites.spnum, f18a.f18a.inst_sprites.active_cnt, f18a.f18a.inst_sprites.vdin,
      f18a.f18a.inst_sprites.vaddr, f18a.f18a.inst_sprites.satba, f18a.f18a.inst_sprites.stop_byte, f18a.f18a.inst_sprites.sprite_max); end
`endif

  // ---------------------------------------------------------------- the CPU
  integer gap = 40;
  integer facc = 0, fcycles_max = 0, fcycles_sum = 0;
  reg [7:0] fq, tq;
  task f_acc(input wr, input m, input [7:0] d, output [7:0] q);   // the CPU holds the access until ready, as the 9900's memen does
    integer n;
    begin
      @(posedge sys_clk); mode <= m; cd <= d; csw <= wr; csr <= ~wr;
      n = 0;
      @(posedge sys_clk);
      while (!ready && n < 400000) begin @(posedge sys_clk); n = n + 1; end
      q = cq;
      if (n >= 400000) $display("FAIL ready never came (access wr=%0d m=%0d d=%02x)", wr, m, d);
      csw <= 0; csr <= 0;
      facc = facc + 1; fcycles_sum = fcycles_sum + n; if (n > fcycles_max) fcycles_max = n;
    end
  endtask
  // the F18A reports an access executed (cpu_done_o) before the bridge may call it finished: exec_seen is that, per access
  reg exec_seen = 0;
  always @(posedge f_clk) if (f18a.cpu_done) exec_seen <= 1;
  integer racc_n, racc_early, racc_hang;
  task racc(input integer n, input integer kk);
    begin
      @(posedge sys_clk); mode <= 0; cd <= 8'h55; csw <= 1; csr <= 0;
      repeat (n) @(posedge sys_clk);
      reset <= 1; csw <= 0; repeat (2) @(posedge sys_clk); reset <= 0;
      repeat (kk) @(posedge sys_clk);
      exec_seen <= 0; mode <= 1; cd <= 8'h00; csw <= 0; csr <= 1;
      @(posedge sys_clk);
      racc_n = 0; while (!ready && racc_n < 400000) begin @(posedge sys_clk); racc_n = racc_n + 1; end
      racc_early = !exec_seen; racc_hang = racc_n >= 400000;
      csr <= 0;
      $display("RESETACC n=%0d k=%0d early=%0d hang=%0d", n, kk, racc_early, racc_hang);
      repeat (60) @(posedge sys_clk);
    end
  endtask
  task t_acc(input wr, input m, input [7:0] d, output [7:0] q);   // the TMS9918A sees a pulse of one sys_clk cycle (the 9900 core's memen_out)
    begin
      @(posedge sys_clk); mode <= m; cd <= d; tcsw <= wr; tcsr <= ~wr;
      @(posedge sys_clk); tcsw <= 0; tcsr <= 0;
      @(posedge sys_clk); q = tcq;
    end
  endtask
  task both(input wr, input m, input [7:0] d);
    reg [7:0] a, b;
    begin
      // the F18A needs the access held; the TMS gets its pulse at the start. The mode/cd lines are shared, so the TMS pulse goes first inside the F18A's hold
      @(posedge sys_clk); mode <= m; cd <= d; csw <= wr; csr <= ~wr; tcsw <= wr; tcsr <= ~wr;
      @(posedge sys_clk); tcsw <= 0; tcsr <= 0;
      @(posedge sys_clk); tq = tcq;                  // the TMS9918A's answer (a status read clears at this edge)
      begin : w
        integer n; n = 0;
        while (!ready && n < 400000) begin @(posedge sys_clk); n = n + 1; end
        if (n >= 400000) $display("FAIL ready never came (access wr=%0d m=%0d d=%02x)", wr, m, d);
        fq = cq;
        facc = facc + 1; fcycles_sum = fcycles_sum + n; if (n > fcycles_max) fcycles_max = n;
      end
      csw <= 0; csr <= 0;
    end
  endtask

  // ---------------------------------------------------------------- the op file
  integer fd, rc, k, i, nn, t0;
  reg [8*200-1:0] line, name;
  reg [8*8-1:0] op;
  reg [8*200-1:0] opsfile, outdir, path;
  integer m, v, n;
  integer ff;
  initial begin
    if (!$value$plusargs("ops=%s", opsfile)) begin $display("FAIL no +ops"); $finish; end
    if (!$value$plusargs("out=%s", outdir)) outdir = ".";
    fd = $fopen(opsfile, "r");
    if (fd == 0) begin $display("FAIL cannot open %0s", opsfile); $finish; end
    repeat (10) @(posedge sys_clk); reset <= 0;
    repeat (200) @(posedge sys_clk);
    while (!$feof(fd)) begin
      rc = $fgets(line, fd);
      if (rc != 0) begin
        rc = $sscanf(line, "%s", op);
        if (op == "W") begin rc = $sscanf(line, "W %d %x", m, v); both(1, m[0], v[7:0]); repeat (gap) @(posedge sys_clk); end
        else if (op == "WRN") begin rc = $sscanf(line, "WRN %d %x %d", m, v, n); for (i = 0; i < n; i = i + 1) begin both(1, m[0], v[7:0]); repeat (gap) @(posedge sys_clk); end end
        else if (op == "R") begin rc = $sscanf(line, "R %d", m); both(0, m[0], 8'h00); $display("RD m=%0d f18a=%02x tms=%02x ipend=%0d tipend=%0d", m, fq, tq, ipend, tipend); repeat (gap) @(posedge sys_clk); end
        else if (op == "GAP") begin rc = $sscanf(line, "GAP %d", gap); end
        else if (op == "WAITUS") begin rc = $sscanf(line, "WAITUS %d", n); #(n * 1000.0); end
        else if (op == "WAITINT") begin
          rc = $sscanf(line, "WAITINT %d", n); t0 = $time;
          while (!ipend && ($time - t0) < n * 1000) @(posedge sys_clk);
          $display("INT f18a=%0d tms=%0d after %0d us", ipend, tipend, ($time - t0) / 1000);
        end
        else if (op == "RESET") begin @(posedge sys_clk); reset <= 1; repeat (10) @(posedge sys_clk); reset <= 0; repeat (200) @(posedge sys_clk); end
        else if (op == "RESETMID") begin
          rc = $sscanf(line, "RESETMID %d", n);
          @(posedge sys_clk); mode <= 0; cd <= 8'h55; csw <= 1; csr <= 0;
          repeat (n) @(posedge sys_clk);
          reset <= 1; csw <= 0; repeat (10) @(posedge sys_clk); reset <= 0;
          repeat (50) @(posedge sys_clk);
          $display("RESETMID ready=%0d", ready);
          repeat (200) @(posedge sys_clk);
        end
        else if (op == "RESETACC") begin rc = $sscanf(line, "RESETACC %d %d", n, m); racc(n, m); end
        else if (op == "SHOWINT") begin repeat (4) @(posedge sys_clk); $display("INTLINE f18a=%0d tms=%0d", ipend, tipend); end
        else if (op == "NOTE") begin $write("%0s", line); end
        else if (op == "DUMP" || op == "DUMPT") begin
          rc = $sscanf(line, "%s %s", op, name);
          fcap = 1; fstart = 0; fdone = 0; tcap = 1; tstart = 0; tdone = 0;
          while (!(fdone && tdone)) begin
            @(posedge sys_clk);
            if (op == "DUMPT") begin f_acc(1'b1, 1'b0, 8'h55, fq); repeat (40) @(posedge sys_clk); end
          end
          $swrite(path, "%0s/%0s.f18a", outdir, name); ff = $fopen(path, "w");
          $fdisplay(ff, "%0d %0d", 640, 480);
          for (k = 0; k < 480; k = k + 1) begin for (i = 0; i < 640; i = i + 1) $fwrite(ff, "%03x", fimg[k * 640 + i]); $fwrite(ff, "\n"); end
          $fclose(ff);
          $swrite(path, "%0s/%0s.tms", outdir, name); ff = $fopen(path, "w");
          $fdisplay(ff, "%0d %0d", tw, th);
          for (k = 0; k < th; k = k + 1) begin for (i = 0; i < tw; i = i + 1) $fwrite(ff, "%x", timg[k * 512 + i]); $fwrite(ff, "\n"); end
          $fclose(ff);
          $display("DUMP %0s f18a active %0dx%0d tms active %0dx%0d", name, fw, fh, tw, th);
        end
        else if (op[7:0] != 0 && op[7:0] != "#") $display("FAIL unknown op %0s", line);
      end
    end
    $display("STAT accesses=%0d max_ready_wait=%0d sys_clk avg=%0d", facc, fcycles_max, facc ? fcycles_sum / facc : 0);
    $display("DONE");
    $finish;
  end
endmodule
