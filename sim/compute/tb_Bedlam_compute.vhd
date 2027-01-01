-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_compute
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_compute.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Testbench of Bedlam_compute, one scenario (TEST) per run, with the
--              program of the same name in the ROM (target sim_compute_*).
--              The RAM has a random content at the start, its X and its Y are not 0
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-01  1.1      mrosiere JTAG pins of the debug unit (DEBUG_ENABLE)
-- 2027-01-01  1.2      mrosiere Accesses from the other clusters
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library bitvis_vip_sbi;
use     bitvis_vip_sbi.sbi_bfm_pkg.all;

library asylum_uvvm;
use     asylum_uvvm.jtag_bfm_pkg.all;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.jtag_pkg.all;
use     asylum.Bedlam_pkg.all;

library work;
use     work.tb_Bedlam_compute_pkg.all;
use     work.tb_Bedlam_compute_tests_pkg.all;

entity tb_Bedlam_compute is
  generic
    (TEST             : string   := "boot" -- Scenario (C_TESTS)
    ;NB_HART          : positive := 2      -- Harts of the DUT, also NB_HART of the program
    ;DEBUG_ENABLE     : boolean  := false  -- Scenarios debug_*
    ;RV32E            : boolean  := false  -- Options of the harts, and -march of the program
    ;ZMMUL            : boolean  := false
    ;M                : boolean  := false
    ;C                : boolean  := false
    ;ALU_WIDTH        : positive := 32
    ;SHIFT_STEP       : positive := 32
    ;RF_READ_PORTS    : positive := 2
    );
end entity tb_Bedlam_compute;

architecture sim of tb_Bedlam_compute is

  constant C_RAM_DEPTH  : positive := 1024;

  signal   clk          : std_logic := '0';
  signal   clk_ena      : boolean   := true;
  signal   arst_b       : std_logic := '0';
  signal   its          : std_logic_vector(BEDLAM_COMPUTE_NB_ITS-1 downto 0) := (others => '0');

  signal   sbi_ini      : sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   sbi_tgt      : sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0));

  signal   sbi_if       : t_sbi_if (addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                    wdata(SBI_DATA_WIDTH   -1 downto 0),
                                    rdata(SBI_DATA_WIDTH   -1 downto 0)) := init_sbi_if_signals(BEDLAM_ADDR_WIDTH, SBI_DATA_WIDTH);
  signal   sbi_in_ini   : sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   sbi_in_tgt   : sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0));

  signal   link_tx_ini  : bedlam_link_inis_t;
  signal   link_tx_tgt  : bedlam_link_tgts_t;
  signal   link_rx_ini  : bedlam_link_inis_t;
  signal   link_rx_tgt  : bedlam_link_tgts_t;

  signal   ready_r      : std_logic := '0';
  signal   hold         : std_logic := '0'; -- No answer to the accesses outside the cluster
  signal   ext          : ext_t     := C_EXT_INIT;

  signal   jtag_if      : t_jtag_if := init_jtag_if_signals;
  signal   jtag_ini     : jtag_ini_t;
  signal   jtag_tgt     : jtag_tgt_t;

begin

  clock_generator(clk, clk_ena, C_CLK_PERIOD, "TB Clock");

  -----------------------------------------------------------------------------
  -- DUT
  -----------------------------------------------------------------------------
  dut : Bedlam_compute
    generic map
    (CLUSTER_X        => C_CLUSTER_X
    ,CLUSTER_Y        => C_CLUSTER_Y
    ,NB_HART          => NB_HART
    ,RAM_DEPTH        => C_RAM_DEPTH
    ,DEBUG_ENABLE     => DEBUG_ENABLE
    ,RV32E            => RV32E
    ,ZMMUL            => ZMMUL
    ,M                => M
    ,C                => C
    ,ALU_WIDTH        => ALU_WIDTH
    ,SHIFT_STEP       => SHIFT_STEP
    ,RF_READ_PORTS    => RF_READ_PORTS
    ,SIM_RANDOM_INIT  => true
    )
    port map
    (clk_i            => clk
    ,arst_b_i         => arst_b
    ,its_i            => its
    ,sbi_ini_o        => sbi_ini
    ,sbi_tgt_i        => sbi_tgt
    ,sbi_ini_i        => sbi_in_ini
    ,sbi_tgt_o        => sbi_in_tgt
    ,link_tx_ini_o    => link_tx_ini
    ,link_tx_tgt_i    => link_tx_tgt
    ,link_rx_ini_i    => link_rx_ini
    ,link_rx_tgt_o    => link_rx_tgt
    ,jtag_ini_i       => jtag_ini
    ,jtag_tgt_o       => jtag_tgt
    ,ndmreset_o       => open
    );

  jtag_ini    <= (tck => jtag_if.tck, trst_n => '1', tms => jtag_if.tms, tdi => jtag_if.tdi);
  jtag_if.tdo <= jtag_tgt.tdo when jtag_tgt.tdo_en = '1' else 'Z';

  sbi_in_ini.cs    <= sbi_if.cs;
  sbi_in_ini.addr  <= std_logic_vector(sbi_if.addr);
  sbi_in_ini.re    <= sbi_if.rena;
  sbi_in_ini.we    <= sbi_if.wena;
  sbi_in_ini.wdata <= sbi_if.wdata;
  sbi_if.ready     <= sbi_in_tgt.ready;
  sbi_if.rdata     <= sbi_in_tgt.rdata;

  -----------------------------------------------------------------------------
  -- Links : each face receives its own bytes, changed with a value of the face
  -- (KEY of esw/test/test_link.c)
  -----------------------------------------------------------------------------
  gen_link : for f in link_rx_ini'range generate
    link_rx_ini(f).tdata  <= link_tx_ini(f).tdata xor std_logic_vector(to_unsigned(16#11# * 2**f, 8));
    link_rx_ini(f).tvalid <= link_tx_ini(f).tvalid;
    link_tx_tgt(f)        <= link_rx_tgt(f);
  end generate gen_link;

  -----------------------------------------------------------------------------
  -- Outside of the cluster : one wait state
  -----------------------------------------------------------------------------
  p_ext : process (clk)
  begin
    if rising_edge(clk)
    then
      ready_r <= sbi_ini.cs and not ready_r and not hold;
      if sbi_ini.cs = '1' and sbi_ini.we = '1' and ready_r = '1'
      then
        ext_write(ext, sbi_ini.addr, sbi_ini.wdata);
      end if;
    end if;
  end process p_ext;

  sbi_tgt.ready     <= ready_r;
  sbi_tgt.rdata     <= ext_read(sbi_ini.addr) when ready_r = '1' else (others => '0');
  sbi_tgt.info.name <= to_sbi_name("EXT");

  -----------------------------------------------------------------------------
  -- Sequencer
  -----------------------------------------------------------------------------
  p_sequencer : process
  begin
    log(ID_LOG_HDR, "TEST " & TEST & ", NB_HART = " & to_string(NB_HART), C_TB_SCOPE);

    wait for 5*C_CLK_PERIOD;
    wait until falling_edge(clk);
    arst_b <= '1';

    run_test(TEST, NB_HART, C_RAM_DEPTH, ALU_WIDTH, SHIFT_STEP, RF_READ_PORTS, clk, its, ext, sbi_ini.cs, hold, sbi_if, jtag_if);

    report_alert_counters(FINAL);
    std.env.stop;
    wait;
  end process p_sequencer;

end architecture sim;
