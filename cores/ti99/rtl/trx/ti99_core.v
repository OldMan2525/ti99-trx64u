// SPDX-License-Identifier: GPL-3.0-or-later
// TI-99/4A core: Mega99's mainboard (zeldin/Mega99, LGPL-3.0; TMS9900, TMS9901, TMS9918, TMS9919, GROMs, console ROM, 32K RAM card, see rtl/NOTICE) behind the
// host's layer-2 socket. This entity is what cores/ti99/layer2_ti99.v wraps. Written for this project.
//   ti99_win   the app's DMA window as a wishbone master (ROMs, GROMs, cartridge, DSRs)
//   ti99_keys  the C64 keyboard and joysticks into the TI matrix
//   ti99_pixw  the TMS9918 picture into the host's frame buffer in the DDR2 (a second one for the F18A's 640 x 480 picture, CFG b5)
//   ti99_f18a  (inside the mainboard) the F18A, the video chip chosen at reset by CFG b5
//   ti99_regs  the register block at the core window
// Everything runs in sys_clk (the host's System Mode clock, 31.5-32.8 MHz) unless noted; the machine's clock enables come from clkgen_nco.v (the
// patched mainboard's clkgen), which follows the System Mode (vmode_sys) and stops the CPU side while the machine is held.
`timescale 1ns / 1ps
module ti99_core (
    input  wire        sys_clk,
    input  wire        sys_rst,
    input  wire        cpu_clk,                 // the app's bus (100 MHz)
    input  wire        mclk,                    // audio
    input  wire [1:0]  vmode,                   // the host's System Mode
    input  wire        reset_req,               // the app's machine reset (sys_clk)
    input  wire        halt_req,                // the app's pause (sys_clk)
    output wire        halted,
    output wire        running,

    input  wire [63:0] keys,
    input  wire [4:0]  joy1,
    input  wire [4:0]  joy2,
    input  wire        restore,

    input  wire        dma_req_tgl,
    input  wire [15:0] dma_addr,
    input  wire        dma_we,
    input  wire [7:0]  dma_wdata,
    output wire        dma_done_tgl,
    output wire [7:0]  dma_rdata,

    output wire [3:0]  pix_color,               // the idle raster the host's scaler locks to
    output wire [9:0]  pix_x,
    output wire [8:0]  pix_y,
    output wire signed [23:0] audio_l,
    output wire signed [23:0] audio_r,

    input  wire        cw_we,
    input  wire        cw_re,
    input  wire [16:0] cw_addr,
    input  wire [7:0]  cw_wdata,
    output wire [7:0]  cw_rdata,
    output wire        cw_ack,
    output wire        cw_irq,
    output wire        px_we,
    output wire        px_re,
    input  wire [7:0]  px_rdata,
    input  wire        px_ev_vsync,
    input  wire        px_ev_flip,
    input  wire [31:0] build,
    input  wire [63:0] ddr_cal,
    input  wire        dbg_re,
    input  wire [11:0] dbg_addr,
    output wire [31:0] j_rdata,
    output wire        j_rvalid,

    input  wire        ui_clk,
    input  wire        ui_rst,
    output wire [26:0] e_addr,
    output wire [2:0]  e_cmd,
    output wire        e_en,
    input  wire        e_rdy,
    output wire [127:0] e_wdf_data,
    output wire [15:0] e_wdf_mask,
    output wire        e_wdf_wren,

    // the cartridge ROM's DDR2 port: the host's drive port (mig_arb client 2; a 16-bit word address, the 128-bit word back), ti99_crom_cache.v
    output wire        drv_tgl,
    output wire [25:0] drv_addr,
    output wire        drv_we,
    output wire [31:0] drv_wdata,
    output wire [3:0]  drv_be,
    input  wire        drv_done_tgl,
    input  wire [127:0] drv_done_rdata
);
    // ---------------------------------------------------------------- the app's settings into sys_clk
    wire [7:0] ctrl, cfg, wbhi, wbadd;
    wire [31:0] fb_base, fb_stride;
    (* ASYNC_REG = "TRUE" *) reg [7:0] ctrl_s1 = 8'h00, ctrl_s2 = 8'h00, cfg_s1 = 8'h0C, cfg_s2 = 8'h0C;
    always @(posedge sys_clk) begin
        ctrl_s1 <= ctrl; ctrl_s2 <= ctrl_s1;
        cfg_s1  <= cfg;  cfg_s2  <= cfg_s1;
    end

    reg rst_q = 1'b1;
    always @(posedge sys_clk) rst_q <= sys_rst | reset_req | ctrl_s2[0];
    wire hold = halt_req | ctrl_s2[1];
    reg  held_q = 1'b0;
    always @(posedge sys_clk) held_q <= hold;
    assign halted  = held_q;
    assign running = ~rst_q;

    // ---------------------------------------------------------------- the app's window: the mainboard's wishbone slave
    wire [23:0] m_adr; wire [7:0] m_dat; wire m_we, m_stb, m_cyc, w_busy;
    wire [7:0] s_dat; wire s_ack;
    ti99_win win (
        .clk(sys_clk), .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata), .wbhi(wbhi), .wbadd(wbadd),
        .dma_done_tgl(dma_done_tgl), .dma_rdata(dma_rdata),
        .m_adr(m_adr), .m_dat(m_dat), .m_we(m_we), .m_stb(m_stb), .m_cyc(m_cyc), .s_dat(s_dat), .s_ack(s_ack), .busy(w_busy)
    );

    wire        tape_sel = m_adr[23:16] == 8'h7F;     // the cassette deck's slave (below), not the mainboard's

    // ---------------------------------------------------------------- keyboard and joysticks
    wire [0:47] key_state;
    wire [0:4]  tj1, tj2;
    // the USB pads (PAD1 / PAD2 of ti99_regs, cpu_clk; the app's pad service): two flops into sys_clk, taken when two samples agree (a word never changes
    // inside one register write's few clocks), b4:0 in the C64 joystick's order, ORed with the C64 port of the same number (before "Joystick ports" swaps them)
    wire [15:0] r_pad1, r_pad2;
    (* ASYNC_REG = "TRUE" *) reg [9:0] pad_s1 = 10'd0, pad_s2 = 10'd0;
    reg [9:0] pad_q = 10'd0;
    always @(posedge sys_clk) begin
        pad_s1 <= {r_pad2[4:0], r_pad1[4:0]};
        pad_s2 <= pad_s1;
        if (pad_s1 == pad_s2) pad_q <= pad_s2;
    end
    ti99_keys kb (.keys(keys), .restore(restore), .joy1(joy1 | pad_q[4:0]), .joy2(joy2 | pad_q[9:5]), .key_state(key_state), .tj1(tj1), .tj2(tj2));

    // ---------------------------------------------------------------- the machine
    // the video chip: CFG b5 = 1 is the F18A, taken while the machine is in reset (a change of the setting is a reset-time setting, the app resets after it)
    reg         f18a_sel = 1'b0;
    always @(posedge sys_clk) if (rst_q) f18a_sel <= cfg_s2[5];
    // the speech synthesizer at >9000 / >9400: CFG b6, taken in reset as well. CFG b7 (Fit on the A/V port) is no business of the core: mono/host/top.v reads it off the register write
    reg         speech_on = 1'b0;
    always @(posedge sys_clk) if (rst_q) speech_on <= cfg_s2[6];
    wire        crq_tgl, crq_we, crq_done;             // the cartridge cache's side of the DDR2 port (ti99_drvmux below)
    wire [25:0] crq_addr;
    wire [31:0] crq_wdata;
    wire [3:0]  crq_be;
    wire        srq, srq_ack;                          // the vocabulary ROM's
    wire [14:4] srq_addr;
    wire [127:0] srq_line;
    wire        f18a_ce, f18a_blank, f18a_hsync, f18a_vsync;
    wire [3:0]  f18a_red, f18a_grn, f18a_blu;       // descending (bit 3 = MSB): the host's tools/rtl_check.py does not read a select of an ascending range
    wire        vdp_clk_en, vdp_hsync, vdp_vsync, vdp_cburst, vdp_color_en, vdp_extvideo;
    wire [0:3]  vdp_color;
    wire [0:15] audio_out;
    wire [15:0] tape_audio;
    wire        sys_reset_o, vga_clk_en, overlay_clk_en, clk_3mhz_en;
    wire        cs1, cs2, audio_gate, mag_out;
    wire [1:3]  drive_activity;
    wire        tipi_reset, tipi_din;
    wire [0:15] dbg_pc, dbg_st, dbg_wp, dbg_ir, dbg_ga;
    wire [0:13] dbg_va;
    wire [0:20] dma_adr_o; wire [0:31] dma_dat_o; wire dma_we_o, dma_stb_o, dma_cyc_o; wire [0:3] dma_sel_o;
    wire [0:7]  wb_dat_o_w; wire wb_ack_o_w;

    mainboard #(
        .vdp_clk_multiplier(10), .cpu_clk_multiplier(36),          // accepted and ignored by clkgen_nco.v
        .INCLUDE_PCODE(0), .USE_GROM_DMA(0), .CROM_BANKS(256), .CROM_EXT_DDR(1), .INCLUDE_VSP(2), .INCLUDE_TIPI(0), .NUM_GROMS(8), .INCLUDE_F18A(1)
    ) tib (
        .clk(sys_clk), .ext_reset(rst_q), .clk_mode(vmode), .clk_hold(hold), .sys_reset(sys_reset_o),
        .reset_9900(1'b0), .reset_9901(1'b0), .reset_9918(1'b0), .reset_9919(1'b0), .reset_5200(1'b0), .reset_peb(1'b0), .reset_grom(1'b0),
        .cpu_turbo(cfg_s2[0]),
        .vdp_clk_en(vdp_clk_en), .vga_clk_en(vga_clk_en), .overlay_clk_en(overlay_clk_en), .clk_3mhz_en(clk_3mhz_en),
        .enable_ram32k(cfg_s2[2]), .enable_fdc(cfg_s2[3]), .enable_vsp(speech_on), .enable_tipi(1'b0), .enable_pcode(1'b0),
        .enable_1kscratch(cfg_s2[4]), .swap_joysticks(cfg_s2[1]), .tipi_crubase(4'd0),
        .vdp_hsync(vdp_hsync), .vdp_vsync(vdp_vsync), .vdp_cburst(vdp_cburst), .vdp_color(vdp_color), .vdp_color_en(vdp_color_en),
        .vdp_extvideo(vdp_extvideo),
        .enable_f18a(f18a_sel), .f18a_clk(cpu_clk), .f18a_ce(f18a_ce), .f18a_blank(f18a_blank), .f18a_hsync(f18a_hsync), .f18a_vsync(f18a_vsync),
        .f18a_red(f18a_red), .f18a_grn(f18a_grn), .f18a_blu(f18a_blu),
        .audio_in(tape_audio), .audio_out(audio_out),
        .key_state(key_state), .alpha_state(1'b0), .joy1(tj1), .joy2(tj2),
        .synth_key_state(48'd0), .synth_keys_enabled(1'b0),
        .cs1_cntrl(cs1), .cs2_cntrl(cs2), .audio_gate(audio_gate), .mag_out(mag_out), .drive_activity(drive_activity),
        .tipi_clk(1'b0), .tipi_rt(1'b0), .tipi_le(1'b0), .tipi_reset(tipi_reset), .tipi_dout(1'b0), .tipi_din(tipi_din), .tipi_dc(1'b0),
        .debug_pc(dbg_pc), .debug_st(dbg_st), .debug_wp(dbg_wp), .debug_ir(dbg_ir), .debug_vdp_addr(dbg_va), .debug_grom_addr(dbg_ga),
        .wb_adr_i(m_adr), .wb_dat_i(m_dat), .wb_dat_o(wb_dat_o_w), .wb_we_i(m_we), .wb_sel_i(1'b1), .wb_stb_i(m_stb & ~tape_sel),
        .wb_ack_o(wb_ack_o_w), .wb_cyc_i(m_cyc & ~tape_sel),
        .dma_adr_o(dma_adr_o), .dma_dat_o(dma_dat_o), .dma_dat_i(32'd0), .dma_we_o(dma_we_o), .dma_sel_o(dma_sel_o),
        .dma_stb_o(dma_stb_o), .dma_ack_i(1'b0), .dma_cyc_o(dma_cyc_o),
        // the cartridge image in DDR2 at byte 0x1800000 (up to 2 MB; the app writes it there, ti99.cc)
        .crom_ddr_req_tgl(crq_tgl), .crom_ddr_addr(crq_addr), .crom_ddr_we(crq_we), .crom_ddr_wdata(crq_wdata), .crom_ddr_be(crq_be),
        .crom_ddr_done_tgl(crq_done), .crom_ddr_rdata(drv_done_rdata),
        // the speech synthesizer's vocabulary ROM in DDR2 at byte 0x1A00000 (32 KB; the app writes it there, ti99.cc)
        .vsp_rom_req(srq), .vsp_rom_addr(srq_addr), .vsp_rom_ack(srq_ack), .vsp_rom_line(srq_line)
    );
    ti99_drvmux dmux (
        .clk(sys_clk), .c_req_tgl(crq_tgl), .c_addr(crq_addr), .c_we(crq_we), .c_wdata(crq_wdata), .c_be(crq_be), .c_done_tgl(crq_done),
        .s_req(srq), .s_addr(srq_addr), .s_ack(srq_ack), .s_line(srq_line),
        .req_tgl(drv_tgl), .addr(drv_addr), .we(drv_we), .wdata(drv_wdata), .be(drv_be), .done_tgl(drv_done_tgl), .rdata(drv_done_rdata)
    );
    // the cassette deck (ti99_tape.v) answers at wishbone 0x7F0000-0x7F1FFF, which the mainboard does not decode
    wire [7:0]  tape_dat; wire tape_ack;
    ti99_tape tape (
        .clk(sys_clk), .reset(sys_rst), .ce3(clk_3mhz_en & ~hold), .cs1(cs1), .cs2(cs2), .mag_out(mag_out), .audio(tape_audio),
        .adr(m_adr[12:0]), .dat_i(m_dat), .we(m_we), .stb(m_stb & tape_sel), .dat_o(tape_dat), .ack(tape_ack)
    );
    assign s_dat = tape_sel ? tape_dat : wb_dat_o_w;
    assign s_ack = tape_sel ? tape_ack : wb_ack_o_w;

    // diagnostic trap: the first time the CPU's PC leaves the console ROM (>= 0x2000) after a reset; the state at that moment stays latched
    reg [15:0] pcp = 16'd0, irq_p = 16'd0, ir_pp = 16'd0;
    reg        trapped = 1'b0;
    reg [15:0] t_ppc = 16'd0, t_pc = 16'd0, t_ir = 16'd0, t_irp = 16'd0, t_st = 16'd0, t_ga = 16'd0;
    always @(posedge sys_clk) begin
        pcp <= dbg_pc;
        if (dbg_pc != pcp) begin irq_p <= dbg_ir; ir_pp <= irq_p; end
        if (rst_q) trapped <= 1'b0;
        else if (!trapped && dbg_pc != pcp && dbg_pc >= 16'h2000) begin
            trapped <= 1'b1;
            t_ppc <= pcp; t_pc <= dbg_pc; t_ir <= dbg_ir; t_irp <= ir_pp; t_st <= dbg_st; t_ga <= dbg_ga;
        end
    end

    reg [15:0] frames = 16'd0;                                  // declared before its first use (the frame counter below)
    // ---------------------------------------------------------------- the picture
    // hblank is "no colour enable"; vblank starts with the VDP's vertical sync and ends with the first line that has colour (either sync polarity works)
    wire [3:0] colour = vdp_color;
    reg        sv_d = 1'b0, vb_reg = 1'b1;
    always @(posedge sys_clk) if (vdp_clk_en) begin
        sv_d <= vdp_vsync;
        if (vdp_vsync && !sv_d) vb_reg <= 1'b1;
        else if (vdp_color_en)  vb_reg <= 1'b0;
    end
    wire hblank = ~vdp_color_en;
    wire vblank = vb_reg & ~vdp_color_en;

    wire        frame_tgl, frame_tgl_t, frame_tgl_f;
    wire [7:0]  fb_latest, fb_seq, latest_t, seq_t, latest_f, seq_f;
    wire [15:0] fb_over, over_t, over_f;
    wire [26:0] e_addr_t, e_addr_f;
    wire [2:0]  e_cmd_t, e_cmd_f;
    wire        e_en_t, e_en_f, e_wdf_wren_t, e_wdf_wren_f;
    wire [127:0] e_wdf_data_t, e_wdf_data_f;
    wire [15:0] e_wdf_mask_t, e_wdf_mask_f;
    wire        busy_t, busy_f, grant_t, grant_f;
    ti99_pixw #(.OVERLAY(0)) pixw (
        .sys_clk(sys_clk), .sys_rst(sys_rst | f18a_sel), .ce_pix(vdp_clk_en & ~f18a_sel), .colour(colour), .rgb(16'h0000), .hblank(hblank), .vblank(vblank),
        .dbgw({dbg_pc, t_ppc, t_pc, t_ir, t_irp, t_st, t_ga, trapped, 5'b00000, held_q, rst_q, frames[7:0]}),
        .frame_tgl(frame_tgl_t), .latest(latest_t), .seq(seq_t), .overruns(over_t),
        .fb_base(fb_base), .fb_stride(fb_stride), .ui_clk(ui_clk), .ui_rst(ui_rst), .grant(grant_t), .busy(busy_t),
        .e_addr(e_addr_t), .e_cmd(e_cmd_t), .e_en(e_en_t), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data_t), .e_wdf_mask(e_wdf_mask_t), .e_wdf_wren(e_wdf_wren_t)
    );

    // the F18A's picture: its own 640 x 480 raster at its 25 MHz enable of cpu_clk, RGB444 widened to RGB565 by repeating the top bits (0 and full scale stay 0 and full),
    // into the same frame buffer ring (the other writer is idle: its pixel enable is off); the vertical blank is the vsync's end to the first pixel, as above
    (* ASYNC_REG = "TRUE" *) reg [1:0] f18a_sel_s = 2'b00, f18a_rst_s = 2'b11;
    always @(posedge cpu_clk) begin f18a_sel_s <= {f18a_sel_s[0], f18a_sel}; f18a_rst_s <= {f18a_rst_s[0], sys_rst}; end
    reg         fsv_d = 1'b0, fvb_reg = 1'b1;
    always @(posedge cpu_clk) if (f18a_ce) begin
        fsv_d <= f18a_vsync;
        if (f18a_vsync && !fsv_d) fvb_reg <= 1'b1;
        else if (!f18a_blank)     fvb_reg <= 1'b0;
    end
    wire [15:0] f18a_rgb = {f18a_red, f18a_red[3], f18a_grn, f18a_grn[3:2], f18a_blu, f18a_blu[3]};
    ti99_pixw #(.COLS(640), .LINES(480), .X0(0), .Y0(0), .OVERLAY(0), .DIRECT(1)) pixw_f18a (
        .sys_clk(cpu_clk), .sys_rst(f18a_rst_s[1] | ~f18a_sel_s[1]), .ce_pix(f18a_ce & f18a_sel_s[1]), .colour(4'h0), .rgb(f18a_rgb), .hblank(f18a_blank), .vblank(fvb_reg & f18a_blank),
        .dbgw(128'd0),
        .frame_tgl(frame_tgl_f), .latest(latest_f), .seq(seq_f), .overruns(over_f),
        .fb_base(fb_base), .fb_stride(fb_stride), .ui_clk(ui_clk), .ui_rst(ui_rst), .grant(grant_f), .busy(busy_f),
        .e_addr(e_addr_f), .e_cmd(e_cmd_f), .e_en(e_en_f), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data_f), .e_wdf_mask(e_wdf_mask_f), .e_wdf_wren(e_wdf_wren_f)
    );
    // The DDR2 port is the writer's of the chip in force. The two writers run in ui_clk and a line is several commands and data words, so the port may change hands only when neither
    // writer has a line on its way: sel_ui follows the chip's choice (f18a_sel, static while the machine runs) only while both are idle, and a writer starts a line only when the port is
    // its (grant). The writer that is not the chip's keeps a line it was handed (its pixel enable is off, so at most the line in flight) until the port comes back to it.
    (* ASYNC_REG = "TRUE" *) reg [1:0] sel_s = 2'b00;
    reg         sel_ui = 1'b0;
    always @(posedge ui_clk) begin
        sel_s <= {sel_s[0], f18a_sel};
        if (sel_s[1] != sel_ui && !busy_t && !busy_f) sel_ui <= sel_s[1];
    end
    assign grant_t = !sel_ui;
    assign grant_f = sel_ui;
    // the frame the app flips to comes from the chip in force; the toggle is the XOR of the two writers' toggles (only one of them runs), so a switch is no event
    (* ASYNC_REG = "TRUE" *) reg [1:0] ftf_s = 2'b00;                // the F18A writer's frame toggle (cpu_clk) into sys_clk
    always @(posedge sys_clk) ftf_s <= {ftf_s[0], frame_tgl_f};
    assign frame_tgl  = frame_tgl_t ^ ftf_s[1];
    assign fb_latest  = f18a_sel ? latest_f : latest_t;
    assign fb_seq     = f18a_sel ? seq_f : seq_t;
    assign fb_over    = f18a_sel ? over_f : over_t;
    assign e_addr     = sel_ui ? e_addr_f : e_addr_t;
    assign e_cmd      = sel_ui ? e_cmd_f : e_cmd_t;
    assign e_en       = sel_ui ? e_en_f : e_en_t;
    assign e_wdf_data = sel_ui ? e_wdf_data_f : e_wdf_data_t;
    assign e_wdf_mask = sel_ui ? e_wdf_mask_f : e_wdf_mask_t;
    assign e_wdf_wren = sel_ui ? e_wdf_wren_f : e_wdf_wren_t;

    // the frame-done toggle into cpu_clk for the interrupt cause; the frame counter
    (* ASYNC_REG = "TRUE" *) reg [2:0] ft_s = 3'b000;
    always @(posedge cpu_clk) ft_s <= {ft_s[1:0], frame_tgl};
    wire ev_frame = ft_s[2] ^ ft_s[1];
    reg  ft_d = 1'b0;
    always @(posedge sys_clk) begin ft_d <= frame_tgl; if (ft_d != frame_tgl) frames <= frames + 16'd1; end

    // the idle raster the host's scaler locks to: 504 dots of 4 clocks, 262 lines (the NTSC VDP's 60 Hz: host/av_rgb.v takes 60 Hz for std 0 below 288 lines, T259 D38), colour 0, free running
    reg [1:0] dph = 2'd0; reg [8:0] dx = 9'd0, dy = 9'd0;
    always @(posedge sys_clk) begin
        dph <= dph + 2'd1;
        if (dph == 2'd3) begin
            if (dx == 9'd503) begin dx <= 9'd0; dy <= (dy >= 9'd261) ? 9'd0 : dy + 9'd1; end
            else dx <= dx + 9'd1;
        end
    end
    assign pix_color = 4'h0;
    assign pix_x = {1'b0, dx};
    assign pix_y = dy;

    // ---------------------------------------------------------------- audio: the machine's 16 bit sample averaged over 656 sys_clk (48 kHz), handed to mclk by a toggle
    reg signed [25:0] aacc = 26'sd0, aavg = 26'sd0;
    reg [9:0] acnt = 10'd0;
    always @(posedge sys_clk) begin
        if (acnt == 10'd655) begin
            acnt <= 10'd0;
            aavg <= hold ? 26'sd0 : aacc + $signed(audio_out);
            aacc <= 26'sd0;
        end else begin
            acnt <= acnt + 10'd1;
            aacc <= aacc + $signed(audio_out);
        end
    end
    // The sound chip's channels add 0..8191 each (unipolar, tms9919_sgc): one tone at full volume was 1/16 of full scale with the old >>> 2. Now the
    // DC is taken out (a leaky average, time constant 1024 samples = 21 ms, about 7.5 Hz) and the rest goes out at x4 the old level (+12 dB), saturated
    // to 24 bit: one full tone is +-2.7 M of +-8.4 M, two at full volume reach full scale. Computed at each 48 kHz sample (sys_clk, astb).
    reg        astb = 1'b0, astb2 = 1'b0, otgl = 1'b0;
    reg signed [36:0] dc_acc = 37'sd0;                              // the DC estimate x 1024
    reg signed [27:0] hp = 28'sd0;
    reg signed [23:0] aout = 24'sd0;
    wire signed [26:0] dc = dc_acc >>> 10;
    always @(posedge sys_clk) begin
        astb <= acnt == 10'd655;
        astb2 <= astb;
        if (astb) begin
            dc_acc <= dc_acc + ($signed({aavg[25], aavg}) - dc);
            hp <= $signed({{2{aavg[25]}}, aavg}) - $signed({dc[26], dc});
        end
        if (astb2) begin                                            // the new sample, then the toggle that hands it to mclk (aout is stable for 656 clocks)
            aout <= (hp > 28'sd8388607) ? 24'sd8388607 : (hp < -28'sd8388608) ? -24'sd8388608 : hp[23:0];
            otgl <= ~otgl;
        end
    end
    (* ASYNC_REG = "TRUE" *) reg [2:0] at_s = 3'b000;
    reg signed [23:0] smp = 24'sd0;
    always @(posedge mclk) begin
        at_s <= {at_s[1:0], otgl};
        if (at_s[2] != at_s[1]) smp <= aout;                        // otgl flips with the write of aout, so aout is settled when the toggle arrives
    end
    assign audio_l = smp;
    assign audio_r = smp;

    // ---------------------------------------------------------------- registers and the JTAG words
    wire [7:0] status = {6'b000000, held_q, rst_q};
    ti99_regs regs (
        .clk(cpu_clk), .we(cw_we), .re(cw_re), .addr(cw_addr), .wdata(cw_wdata), .rdata(cw_rdata), .ack(cw_ack), .irq(cw_irq),
        .build(build), .ddr_cal(ddr_cal), .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(px_ev_vsync), .ev_flip(px_ev_flip), .ev_frame(ev_frame),
        .ctrl(ctrl), .cfg(cfg), .wbhi(wbhi), .wbadd(wbadd), .fb_base(fb_base), .fb_stride(fb_stride), .pad1(r_pad1), .pad2(r_pad2),
        .status(status), .frames(frames), .fb_latest(fb_latest), .fb_seq(fb_seq), .fb_over(fb_over),
        .dbg_pc(dbg_pc), .dbg_st(dbg_st), .dbg_wp(dbg_wp), .dbg_ga(dbg_ga), .dbg_va({2'b00, dbg_va})
    );

    // words (trxdbg trx 0 / 4 / 8 ...): 0 "TI99"  1 status  2 frames  3 CPU program counter  4 CPU status register  5 workspace pointer
    reg [31:0] jd;
    always @* case (dbg_addr[3:0])
        4'h0: jd = 32'h39395449;
        4'h1: jd = {24'd0, 1'b0, w_busy, halt_req, sys_rst, ctrl_s2[0], reset_req, held_q, rst_q};
        4'h2: jd = {16'd0, frames};
        4'h3: jd = {16'd0, dbg_pc};
        4'h4: jd = {16'd0, dbg_st};
        4'h5: jd = {16'd0, dbg_wp};
        default: jd = 32'd0;
    endcase
    assign j_rdata  = jd;
    assign j_rvalid = 1'b1;
endmodule
