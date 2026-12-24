// SPDX-License-Identifier: GPL-3.0-or-later
// A stand-in for rtl/src/f18a/f18a_core.vhd (VHDL, which iverilog cannot read) in the benches of the machine that never select the F18A (run.sh, run_core.sh,
// run_reset.sh, run_cartcore.sh): the same ports, the chip does nothing. The F18A's own benches (run_f18a.sh, run_f18a_core.sh) use the real chip as a GHDL netlist.
module f18a_core (
    input  wire        clk_100m0_i,
    input  wire        ce_25m0_i,
    input  wire        reset_n_i,
    input  wire        mode_i,
    input  wire        csw_n_i,
    input  wire        csr_n_i,
    output wire        int_n_o,
    input  wire [0:7]  cd_i,
    output wire [0:7]  cd_o,
    output wire        cpu_done_o,
    output wire        cpu_idle_o,
    output wire        blank_o,
    output wire        hsync_o,
    output wire        vsync_o,
    output wire [0:3]  red_o,
    output wire [0:3]  grn_o,
    output wire [0:3]  blu_o,
    input  wire        sprite_max_i,
    input  wire        scanlines_i,
    output wire        spi_clk_o,
    output wire        spi_cs_o,
    output wire        spi_mosi_o,
    input  wire        spi_miso_i
);
    assign int_n_o = 1'b1;  assign cd_o = 8'h00;  assign cpu_done_o = 1'b1;  assign cpu_idle_o = 1'b1;
    assign blank_o = 1'b1;  assign hsync_o = 1'b0;  assign vsync_o = 1'b0;
    assign red_o = 4'h0;  assign grn_o = 4'h0;  assign blu_o = 4'h0;
    assign spi_clk_o = 1'b0;  assign spi_cs_o = 1'b1;  assign spi_mosi_o = 1'b1;
endmodule
