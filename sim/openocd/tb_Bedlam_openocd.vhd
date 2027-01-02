-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_openocd
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_openocd.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Co-simulation of Bedlam_compute with a real debugger : OpenOCD
--              (bedlam.cfg) drives the JTAG pins through rbb_jtag of the kit
--              asylum:verification:openocd, GDB runs bedlam.py. The harts run
--              esw/test/test_debug.c. End when OpenOCD quits
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     std.textio.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library asylum_uvvm;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.jtag_pkg.all;
use     asylum.Bedlam_pkg.all;

entity tb_Bedlam_openocd is
  generic
    (TEST             : string   := "reset" -- Scenario of bedlam.py
    ;NB_HART          : positive := 2       -- Harts of the DUT, also NB_HART of the program
    );
end entity tb_Bedlam_openocd;

architecture sim of tb_Bedlam_openocd is

  constant C_TB_SCOPE   : string    := "TB_BEDLAM_OPENOCD";
  constant C_CLK_PERIOD : time      := 20 ns;
  constant C_ICN_PERIOD : time      := 13 ns;
  constant C_TIMEOUT    : time      := 500 ms;
  constant C_CLUSTER_X  : natural   := 5;  -- bedlam.cfg, bedlam.py
  constant C_CLUSTER_Y  : natural   := 10;

  signal   clk          : std_logic := '0';
  signal   clk_ena      : boolean   := true;
  signal   clk_icn      : std_logic := '0';
  signal   arst_b       : std_logic := '0';

  signal   sbi_ini      : sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   sbi_tgt      : sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0));

  signal   jtag_ini     : jtag_ini_t;
  signal   jtag_tgt     : jtag_tgt_t;
  signal   tdo          : std_logic;
  signal   quit         : std_logic;

begin

  clock_generator(clk    , clk_ena, C_CLK_PERIOD, "TB Clock");
  clock_generator(clk_icn, clk_ena, C_ICN_PERIOD, "Clock of the other clusters");
  arst_b <= '0', '1' after 5*C_CLK_PERIOD;

  -----------------------------------------------------------------------------
  -- DUT. Outside of the cluster : every access is answered
  -----------------------------------------------------------------------------
  dut : Bedlam_compute
    generic map
    (CLUSTER_X        => C_CLUSTER_X
    ,CLUSTER_Y        => C_CLUSTER_Y
    ,NB_HART          => NB_HART
    ,DEBUG_ENABLE     => true
    ,SIM_RANDOM_INIT  => true
    )
    port map
    (clk_i            => clk
    ,arst_b_i         => arst_b
    ,clk_icn_i        => clk_icn
    ,arst_b_icn_i     => arst_b
    ,its_i            => (others => '0')
    ,sbi_ini_o        => sbi_ini
    ,sbi_tgt_i        => sbi_tgt
    ,sbi_tgt_o        => open
    ,jtag_ini_i       => jtag_ini
    ,jtag_tgt_o       => jtag_tgt
    ,ndmreset_o       => open
    );

  sbi_tgt.ready     <= '1';
  sbi_tgt.rdata     <= (others => '0');
  sbi_tgt.info.name <= to_sbi_name("EXT");

  -----------------------------------------------------------------------------
  -- OpenOCD : one call per cycle of clk, TCK = clk / 2
  -----------------------------------------------------------------------------
  ins_rbb : entity asylum_uvvm.rbb_jtag
    port map
    (clk_i            => clk
    ,arst_b_i         => arst_b
    ,tck_o            => jtag_ini.tck
    ,tms_o            => jtag_ini.tms
    ,tdi_o            => jtag_ini.tdi
    ,trst_b_o         => open
    ,srst_b_o         => open
    ,tdo_i            => tdo
    ,quit_o           => quit
    );

  jtag_ini.trst_n <= '1';
  tdo             <= jtag_tgt.tdo when jtag_tgt.tdo_en = '1' else '1'; -- Pull-up

  -----------------------------------------------------------------------------
  -- TEST and NB_HART for bedlam.cfg and bedlam.py (environment), then wait for
  -- the end
  -----------------------------------------------------------------------------
  p_sequencer : process
    file     cfg    : text;
    variable v_line : line;
  begin
    file_open(cfg, "cosim.cfg", write_mode);
    write(v_line, "TEST=" & TEST);
    writeline(cfg, v_line);
    write(v_line, "NB_HART=" & to_string(NB_HART));
    writeline(cfg, v_line);
    file_close(cfg);

    wait until quit = '1' for C_TIMEOUT;
    check_value(quit, '1', TB_ERROR, "OpenOCD has quit", C_TB_SCOPE);

    report_alert_counters(FINAL);
    std.env.stop;
    wait;
  end process p_sequencer;

end architecture sim;
