// The whole ti99_core with the speech synthesizer (CFG b6): the real TMS9900 runs a program out of a cartridge in DDR2 that sets the vocabulary address (>9400), asks for a byte, reads it
// (>9000) and writes it into VDP R7; the vocabulary ROM (made-up bytes) is in DDR2 at byte 0x1A00000, behind the same port. Expected: >AA, the header the TI looks for, with speech on (the file's
// byte is 55, the chip sends the low bit first); 00 with speech off, as on a console without the module. sh cores/ti99/sim/run_speechcore.sh
`timescale 1ns/1ps
module tb_speechcore;
  parameter ON = 1;
  reg cwe = 0; reg [7:0] cwd = 0;
  reg sys_clk = 0, cpu_clk = 0, mclk = 0, ui_clk = 0;
  always #15.28 sys_clk = ~sys_clk;
  always #5.0 cpu_clk = ~cpu_clk;
  always #40.69 mclk = ~mclk;
  always #6.15 ui_clk = ~ui_clk;
  reg sys_rst = 1, reset_req = 0, halt_req = 0;
  wire dreq, dwe; wire [25:0] daddr; reg ddone = 0; reg [127:0] dline = 0;
  ti99_core dut (
    .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .mclk(mclk), .vmode(2'd1), .reset_req(reset_req), .halt_req(halt_req), .halted(), .running(),
    .keys(64'd0), .joy1(5'd0), .joy2(5'd0), .restore(1'b0),
    .dma_req_tgl(1'b0), .dma_addr(16'd0), .dma_we(1'b0), .dma_wdata(8'd0), .dma_done_tgl(), .dma_rdata(),
    .pix_color(), .pix_x(), .pix_y(),  .audio_l(), .audio_r(),
    .cw_we(cwe), .cw_re(1'b0), .cw_addr(17'h000A1), .cw_wdata(cwd), .cw_rdata(), .cw_ack(), .cw_irq(),
    .px_we(), .px_re(), .px_rdata(8'd0), .px_ev_vsync(1'b0), .px_ev_flip(1'b0), .build(32'd0), .ddr_cal(64'd0),
    .dbg_re(1'b0), .dbg_addr(12'd0), .j_rdata(), .j_rvalid(),
    .ui_clk(ui_clk), .ui_rst(1'b0),
    .e_addr(), .e_cmd(), .e_en(), .e_rdy(1'b1), .e_wdf_data(), .e_wdf_mask(), .e_wdf_wren(),
    .drv_tgl(dreq), .drv_addr(daddr), .drv_we(dwe), .drv_wdata(), .drv_be(), .drv_done_tgl(ddone), .drv_done_rdata(dline));
  // the host's drive port: the cartridge image at word 0x0C00000 (byte 0x1800000), 2 banks of 8 KB; a line comes back after 0.3-0.6 us
  reg [7:0] cimg [0:16383];
  reg r1 = 0, r2 = 0, seen = 0; integer k, lines = 0, vlines = 0;
  always @(posedge cpu_clk) begin
    r1 <= dreq; r2 <= r1;
    if (r2 != seen) begin
      seen <= r2;
      repeat (30 + ($random & 31)) @(posedge cpu_clk);
      if (!dwe) begin
        for (k = 0; k < 16; k = k + 1) dline[8 * k +: 8] <= daddr[25:20] == 6'h0D ? (daddr == 26'h0D00000 && k == 0 ? 8'h55 : 8'h33) : cimg[(({daddr - 26'h0C00000, 1'b0}) & 16'h3FF0) + k];
        if (daddr[25:20] == 6'h0D) vlines = vlines + 1; else lines = lines + 1;
      end
      @(posedge cpu_clk); ddone <= ~ddone;
    end
  end
  integer nw = 0; reg [7:0] got = 8'hFF;
  always @(posedge sys_clk) if (dut.tib.vdp.cpuifc.reg_wstrobe && dut.tib.vdp.cpuifc.reg_addr == 3'd7) begin nw = nw + 1; got = dut.tib.vdp.cpuifc.reg_wdata; end
  task cw(input integer at, input [15:0] w); begin cimg[at] = w[15:8]; cimg[at + 1] = w[7:0]; end endtask
  reg [15:0] prog [0:15];
  integer i;
  initial begin
    // the console ROM: reset vector WP >83E0, PC >0010; at >0010 B @>6010 (into the cartridge)
    for (i = 0; i < 4096; i = i + 1) begin dut.tib.rom.romh[i] = 8'h10; dut.tib.rom.roml[i] = 8'hFF; end
    dut.tib.rom.romh[0] = 8'h83; dut.tib.rom.roml[0] = 8'hE0; dut.tib.rom.romh[1] = 8'h00; dut.tib.rom.roml[1] = 8'h10;
    dut.tib.rom.romh[8] = 8'h04; dut.tib.rom.roml[8] = 8'h60; dut.tib.rom.romh[9] = 8'h60; dut.tib.rom.roml[9] = 8'h10;
    // LI R1,>4000; MOVB R1,@>9400 (five address nibbles 0); LI R1,>1000; MOVB R1,@>9400 (read byte); a wait; MOVB @>9000,R1; R7 <= it; JMP $
    for (i = 0; i < 16384; i = i + 2) cw(i, 16'h10FF);
    cw(16'h10, 16'h0201);
    cw(16'h12, 16'h4000);
    cw(16'h14, 16'hD801);
    cw(16'h16, 16'h9400);
    cw(16'h18, 16'hD801);
    cw(16'h1A, 16'h9400);
    cw(16'h1C, 16'hD801);
    cw(16'h1E, 16'h9400);
    cw(16'h20, 16'hD801);
    cw(16'h22, 16'h9400);
    cw(16'h24, 16'hD801);
    cw(16'h26, 16'h9400);
    cw(16'h28, 16'h0201);
    cw(16'h2A, 16'h1000);
    cw(16'h2C, 16'hD801);
    cw(16'h2E, 16'h9400);
    cw(16'h30, 16'h0202);
    cw(16'h32, 16'h0030);
    cw(16'h34, 16'h0602);
    cw(16'h36, 16'h16FE);
    cw(16'h38, 16'hD060);
    cw(16'h3A, 16'h9000);
    cw(16'h3C, 16'hD801);
    cw(16'h3E, 16'h8C02);
    cw(16'h40, 16'h0201);
    cw(16'h42, 16'h8700);
    cw(16'h44, 16'hD801);
    cw(16'h46, 16'h8C02);
    cw(16'h48, 16'h10FF);
    repeat (20) @(posedge sys_clk);
    @(posedge cpu_clk); #1 cwd = ON ? 8'h4C : 8'h0C; cwe = 1; @(posedge cpu_clk); #1 cwe = 0;      // CFG as the app writes it while the machine is held
    repeat (20) @(posedge sys_clk);
    sys_rst = 0;
    #2500000;
    $display("speech %0s: the CPU read %02x (%0d write of R7), %0d vocabulary lines, %0d cartridge lines", ON ? " on" : "off", got, nw, vlines, lines);
    if (nw == 1 && lines > 0 && (ON ? got == 8'hAA && vlines == 1 : got == 8'h00 && vlines == 0)) $display("PASS speech in the whole core, %0s", ON ? " on" : "off");
    else $display("FAIL speech in the whole core");
    $finish;
  end
endmodule
