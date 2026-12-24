-- sim only: replaces f18a_version.vhd (its 1024-element initial-value aggregate does not elaborate in GHDL). The banner is a splash in the top left corner for the
-- first ~3 s; after it the original's outputs are blank_i -> override_o and the colours 0 while blank, which is what this stub gives all the time.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity f18a_version is
   port (
      clk         : in std_logic;
      rst_n_i     : in std_logic;
      ce_vga      : in std_logic;
      intr_en_i   : in std_logic;
      raster_x    : in unsigned(0 to 9);
      raster_y    : in unsigned(0 to 9);
      blank_i     : in std_logic;
      override_o  : out std_logic;
      red_o       : out std_logic_vector(0 to 3);
      grn_o       : out std_logic_vector(0 to 3);
      blu_o       : out std_logic_vector(0 to 3)
   );
end f18a_version;
architecture sim of f18a_version is
begin
   override_o <= blank_i;
   red_o <= x"0";
   grn_o <= x"0";
   blu_o <= x"0";
end sim;
