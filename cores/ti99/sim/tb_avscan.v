// The A/V port's scan-out of this core (mono/host/av_rgb.v) beside the host's own file (av_rgb_ref: host/av_rgb.v with the module renamed), every sys_clk of every checked frame:
//   F18A picture (640 x 480, buffer in the core's DDR2 window): the same pins as the host's module gives for a 640 x 240 picture with twice the stride (= every second line, 1:1), and,
//     counted here without the reference, 240 rows that show source lines 0, 2, 4 .. 478, each of one colour (no mix);
//   everything else (TMS9918A 280 x 240, the application's 640 x 480 and 960 x 540 menus below 0x01000000, a 640 x 400 core picture): the same pins as the host's module, given the same registers.
// Negative control: the host's module with the F18A's registers mixes lines and shows 224 rows. No console ROM, no DDR2 controller: a request is answered from its address.
`timescale 1ns / 1ps
module tb;
    reg cpu_clk = 0, clk = 0, ui_clk = 0;
    always #5 cpu_clk = ~cpu_clk;
    always #15.8 clk = ~clk;
    always #6.667 ui_clk = ~ui_clk;
    reg [1:0] r_mode = 2'd1, r_std = 2'd2, vmode = 2'd0;
    reg [6:0] ctrl = 7'h03;
    reg [15:0] w = 640, h = 480, st = 1280, h_r = 240, st_r = 2560;
    reg [31:0] front = 32'h01D00000;
    reg cfg = 0, fr = 0, fit = 0;
    integer skips = 0, lastl = -1, gapmin = 99, gapmax = 0, since = 0;       // of scan-out 0 with fit = 1: lines left out, rows from one to the next
    wire [23:0] rgb_d, rgb_r; wire syn_d, syn_r, fb_d, fb_r;
    // two scan-outs, each with a line fetcher of its own: word n of the line at byte address A holds 8 pixels of the colour "line number of A"
    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : s
        wire rq, two, pair; wire [26:4] ra; wire [15:0] rs; wire [7:0] n; reg done = 0; reg wa = 0, wb = 0; reg [8:0] wi = 0; reg [127:0] wd = 0;
        wire [7:0] ro, go, bo; wire sy, fbo;
        reg [2:0] rqs = 0; integer k; reg [31:0] a; reg [15:0] px;
        function [15:0] colour(input [31:0] ad); reg [8:0] y; begin y = ((ad & 32'h000FFFFF) / st) & 9'h1FF; colour = {y[4:0], 2'b00, y[8:5], 5'd0}; end endfunction
        if (g == 0) begin : d
            av_rgb u (.r_fit(fit), .cpu_clk(cpu_clk), .r_mode(r_mode), .r_std(r_std), .r_col(2'd0), .r_ctrl(ctrl), .r_w(w), .r_h(h), .r_stride(st), .r_front(front), .r_back(front),
                .cfg_tgl(cfg), .front_tgl(fr), .back_tgl(1'b0), .pix_y(9'd0), .vmode(vmode), .a_rq_tgl(rq), .a_rq_addr(ra), .a_rq_stride(rs), .a_rq_n(n), .a_rq_two(two), .a_rq_pair(pair),
                .a_done_tgl(done), .ui_clk(ui_clk), .a_we_a(wa), .a_we_b(wb), .a_wa(wi), .a_wd(wd), .clk(clk), .r_o(ro), .g_o(go), .b_o(bo), .syn_n(sy), .fb(fbo), .x_hs(), .x_cs(), .x_de(), .x_v60(), .x_rgb());
        end else begin : r
            av_rgb_ref u (.cpu_clk(cpu_clk), .r_mode(r_mode), .r_std(r_std), .r_col(2'd0), .r_ctrl(ctrl), .r_w(w), .r_h(h_r), .r_stride(st_r), .r_front(front), .r_back(front),
                .cfg_tgl(cfg), .front_tgl(fr), .back_tgl(1'b0), .pix_y(9'd0), .vmode(vmode), .a_rq_tgl(rq), .a_rq_addr(ra), .a_rq_stride(rs), .a_rq_n(n), .a_rq_two(two), .a_rq_pair(pair),
                .a_done_tgl(done), .ui_clk(ui_clk), .a_we_a(wa), .a_we_b(wb), .a_wa(wi), .a_wd(wd), .clk(clk), .r_o(ro), .g_o(go), .b_o(bo), .syn_n(sy), .fb(fbo), .x_hs(), .x_cs(), .x_de(), .x_v60(), .x_rgb());
        end
        always @(posedge ui_clk) rqs <= {rqs[1:0], rq};
        initial forever begin
            @(posedge ui_clk);
            if (rqs[2] != rqs[1]) begin
                a = {5'd0, ra, 4'd0};
                for (k = 0; k < n * (two ? 2 : 1); k = k + 1) begin
                    px = colour(k < n ? a : a + rs);
                    @(posedge ui_clk); #1; wa = k < n; wb = k >= n; wi = {pair, 8'd0} | (k < n ? k : k - n); wd = {8{px}};
                end
                @(posedge ui_clk); #1; wa = 0; wb = 0; done = ~done;
            end
        end
    end endgenerate
    assign rgb_d = {s[0].ro, s[0].go, s[0].bo}, syn_d = s[0].sy, fb_d = s[0].fbo;
    assign rgb_r = {s[1].ro, s[1].go, s[1].bo}, syn_r = s[1].sy, fb_r = s[1].fbo;

    integer errs = 0, diffs = 0, samples = 0, lit = 0, chk = 0;
    always @(negedge clk) if (chk) begin
        samples = samples + 1; if (rgb_d != 0) lit = lit + 1;
        if ({rgb_d, syn_d, fb_d} !== {rgb_r, syn_r, fb_r}) diffs = diffs + 1;
    end
    // rows of the two scan-outs, from their own requests: the source line(s) of each row
    integer rows [0:1], mixed [0:1], seq [0:1], ln0, ln1;
    reg rq0 = 0, rq1 = 0;
    task row(input integer i, input [26:4] ra, input two, input [15:0] rs);
        begin
            ln0 = ({5'd0, ra, 4'd0} & 32'h000FFFFF) / st; ln1 = two ? ln0 + rs / st : ln0;
            if (ln0 / 2 != ln1 / 2) mixed[i] = mixed[i] + 1;
            if (ln0 != 2 * rows[i]) seq[i] = seq[i] + 1;
            if (i == 0) begin
                since = since + 1;
                if (ln0 == lastl + 4) begin skips = skips + 1; if (skips > 1) begin if (since < gapmin) gapmin = since; if (since > gapmax) gapmax = since; end since = 0; end
                else if (lastl >= 0 && ln0 != lastl + 2) skips = skips + 1000;
                lastl = ln0;
            end
            rows[i] = rows[i] + 1;
        end
    endtask
    always @(posedge clk) begin
        rq0 <= s[0].rq; rq1 <= s[1].rq;
        if (chk && rq0 != s[0].rq) row(0, s[0].ra, s[0].two, s[0].rs);
        if (chk && rq1 != s[1].rq) row(1, s[1].ra, s[1].two, s[1].rs);
    end
    task frame; begin @(posedge clk); while (!(s[0].d.u.ly == 9'd0 && s[0].d.u.hc == 12'd1)) @(posedge clk); @(posedge clk); end endtask
    task show(input [8*44:1] nm, input integer ww, hh, sst, hr, sr, input [31:0] fa, input [1:0] sd, vm, input integer same);
        begin
            w = ww; h = hh; st = sst; h_r = hr; st_r = sr; front = fa; r_std = sd; vmode = vm; @(posedge cpu_clk); cfg = ~cfg; fr = ~fr;
            frame; frame; rows[0] = 0; rows[1] = 0; mixed[0] = 0; mixed[1] = 0; seq[0] = 0; seq[1] = 0; diffs = 0; samples = 0; lit = 0; skips = 0; lastl = -1; since = 0; gapmin = 99; gapmax = 0; chk = 1; frame; chk = 0;
            if (samples < 500000 || lit < 100000) begin errs = errs + 1; $display("FAIL %0s: too little seen (%0d samples, %0d lit)", nm, samples, lit); end
            if (same && diffs != 0) begin errs = errs + 1; $display("FAIL %0s: %0d of %0d samples are not the reference's", nm, diffs, samples); end
            if (same && diffs == 0) $display("ok   %0s: %0d samples as the reference, %0d rows", nm, samples, rows[0]);
        end
    endtask
    initial begin
        #200;
        show("F18A 60 Hz", 640, 480, 1280, 240, 2560, 32'h01D00000, 2, 0, 1);
        if (rows[0] != 240 || mixed[0] != 0 || seq[0] != 0) begin errs = errs + 1; $display("FAIL F18A: %0d rows, %0d mixed, %0d out of order", rows[0], mixed[0], seq[0]); end
        else $display("ok   F18A: 240 rows, source lines 0, 2 .. 478, none mixed");
        show("F18A 60 Hz, last buffer, System Mode NTSC", 640, 480, 1280, 240, 2560, 32'h02000000, 2, 1, 1);
        show("F18A 50 Hz", 640, 480, 1280, 240, 2560, 32'h01E00000, 1, 0, 1);
        if (rows[0] != 240 || mixed[0] != 0) begin errs = errs + 1; $display("FAIL F18A 50 Hz: %0d rows, %0d mixed", rows[0], mixed[0]); end
        show("TMS9918A 280 x 240", 280, 240, 560, 240, 560, 32'h01D00000, 2, 0, 1);
        show("menu 640 x 480 (HDMI 480p)", 640, 480, 1280, 480, 1280, 32'h00400000, 2, 0, 1);
        if (rows[0] != 224) begin errs = errs + 1; $display("FAIL the 480p menu lost its fit: %0d rows", rows[0]); end
        show("menu 960 x 540", 960, 540, 1920, 540, 1920, 32'h00400000, 2, 0, 1);
        show("640 x 400 in the core's window", 640, 400, 1280, 400, 1280, 32'h01D00000, 2, 0, 1);
        // the setting Fit: the F18A's 240 lines in the 224 rows a TV shows, one line in 15 left out, none mixed; everything else as without it
        fit = 1;
        show("fit", 640, 480, 1280, 240, 2560, 32'h01D00000, 2, 0, 0);
        if (rows[0] != 224 || mixed[0] != 0 || skips < 15 || skips > 16 || lastl < 476 || s[0].d.u.f_top != 8 || gapmin < 14 || gapmax > 14) begin
            errs = errs + 1; $display("FAIL F18A fit: %0d rows from %0d, %0d mixed, %0d left out, last line %0d, %0d to %0d rows apart", rows[0], s[0].d.u.f_top, mixed[0], skips, lastl, gapmin, gapmax); end
        else $display("ok   F18A 60 Hz, Fit: 224 rows from row 8, %0d single lines left out %0d rows apart, last source line %0d, none mixed", skips, gapmin, lastl);
        show("F18A 50 Hz, Fit (nothing to fit)", 640, 480, 1280, 240, 2560, 32'h01E00000, 1, 0, 1);
        show("TMS9918A 280 x 240, Fit on", 280, 240, 560, 240, 560, 32'h01D00000, 2, 0, 1);
        show("menu 960 x 540, Fit on", 960, 540, 1920, 540, 1920, 32'h00400000, 2, 0, 1);
        show("menu 640 x 480, Fit on", 640, 480, 1280, 480, 1280, 32'h00400000, 2, 0, 1);
        fit = 0;
        // negative control: what the host's file does with the F18A's picture
        show("control", 640, 480, 1280, 480, 1280, 32'h01D00000, 2, 0, 0);
        if (rows[1] == 224 && mixed[1] == 112 && diffs > 100000) $display("ok   control: the host's file shows 224 rows, 112 of them mixed from two machine lines");
        else begin errs = errs + 1; $display("FAIL control: rows %0d mixed %0d diffs %0d", rows[1], mixed[1], diffs); end
        if (errs == 0) $display("PASS avscan"); else $display("FAIL avscan: %0d", errs);
        $finish;
    end
endmodule
