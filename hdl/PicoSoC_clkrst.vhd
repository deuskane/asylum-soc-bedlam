-------------------------------------------------------------------------------
-- Title      : Bedlam clock and reset
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : PicoSoC_clkrst.vhd
-- Author     : Mathieu Rosiere
-- Company    :
-- Created    : 2026-11-23
-- Platform   :
-- Standard   : VHDL'2008
-------------------------------------------------------------------------------
-- Description: Bedlam clock and reset management.
--              The input reset is synchronized to clk_i and the divided clk_o.
--              The WardRV user SoC reset is derived from the system reset and
--              the debugger's ndmreset request.
-------------------------------------------------------------------------------
-- Copyright (c) 2026
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2026-11-23  1.0      mrosiere Created (clock and resets of PicoSoC_top)
-- 2026-12-17  1.1      mrosiere Reset of the supervisor SoC resynchronized, as
--                               the one of the user SoC ; resets renamed
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
library asylum;
use     asylum.PicoSoC_pkg.all;
use     asylum.logic_pkg.all;
use     asylum.techmap_pkg.all;
use     asylum.clock_divider_pkg.all;

entity PicoSoC_clkrst is
  generic
    (FSYS                    : positive := 50_000_000 -- Frequency of clk_i (Hz)
    ;FSYS_INT                : positive := 50_000_000 -- Frequency of clk_o (Hz)
    ;RESET_POLARITY          : string   := "low"      -- Polarity of arst_i : "high" / "low"
    );
  port
    (clk_i                   : in  std_logic
    ;arst_i                  : in  std_logic

    -- SoC clock
    ;clk_o                   : out std_logic

    -- Resets, active low, released on clk_o
    ;arst_b_sys_o            : out std_logic -- System reset (power-on) : board modules, debug units
    ;user_ndmreset_i         : in  std_logic -- ndmreset of the debugger of a user CPU
    ;arst_b_user_soc_o       : out std_logic -- User SoC
    );
end entity PicoSoC_clkrst;

architecture rtl of PicoSoC_clkrst is

  signal   arst_b                    : std_logic;
  signal   arst_b_sync1              : std_logic;
  signal   arst_b_sync2              : std_logic;
  signal   arst_b_user_soc_req       : std_logic;

begin  -- architecture rtl

  -----------------------------------------------------------------------------
  -- Reset Management
  -----------------------------------------------------------------------------
  arst_b <= active_low(arst_i, RESET_POLARITY);

  ins_reset_resynchronizer1 : sync2dffrn
    port map
    (clk_i                => clk_i
    ,arst_b_i             => arst_b
    ,d_i                  => '1'
    ,q_o                  => arst_b_sync1
    );

  ins_reset_resynchronizer2 : sync2dffrn
    port map
    (clk_i                => clk_o
    ,arst_b_i             => arst_b_sync1
    ,d_i                  => '1'
    ,q_o                  => arst_b_sync2
    );

  -----------------------------------------------------------------------------
  -- Clock Management
  -- clk_o is read here (VHDL-2008) : the resynchronizers and the SoCs are on
  -- the same clock signal (no delta cycle between them in simulation)
  -----------------------------------------------------------------------------
  ins_clock_divider : clock_divider
    generic map
    (RATIO                => FSYS/FSYS_INT
    ,ALGO                 => "50%"
     )
    port map
    (clk_i                => clk_i
    ,arstn_i              => arst_b_sync1
    ,cke_i                => '1'
    ,clk_div_o            => clk_o
     );

  -----------------------------------------------------------------------------
  -- System reset
  -----------------------------------------------------------------------------
  arst_b_sys_o              <= arst_b_sync2;

  -----------------------------------------------------------------------------
  -- Reset of the user SoC (from the system reset or WardRV debugger)
  -----------------------------------------------------------------------------
  arst_b_user_soc_req       <= arst_b_sync2 and not user_ndmreset_i;

  ins_reset_resynchronizer_user : sync2dffrn
    port map
    (clk_i                => clk_o
    ,arst_b_i             => arst_b_user_soc_req
    ,d_i                  => '1'
    ,q_o                  => arst_b_user_soc_o
    );

end architecture rtl;
