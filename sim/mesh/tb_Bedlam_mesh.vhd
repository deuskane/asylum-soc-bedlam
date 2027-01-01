-------------------------------------------------------------------------------
-- Title      : Testbench of several clusters
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_mesh.vhd
-- Author     : mrosiere
-------------------------------------------------------------------------------
-- Description: A connectivity cluster in the middle, a compute cluster on each
--              of its sides (X, Y : place on the grid) :
--                            north (1,2)
--                                 |
--              west (0,1) - middle (1,1) - east (2,1)
--                                 |
--                            south (1,0)
--              One bus between the clusters : each compute cluster accesses the
--              other ones and the middle. Every hart runs esw/test/test_mesh_link.c
--              or test_mesh_bus.c, and writes its verdict at a place of the
--              grid without cluster.
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-01  1.1      mrosiere Bus between the clusters
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.icn_pkg.all;
use     asylum.Bedlam_pkg.all;

entity tb_Bedlam_mesh is
end entity tb_Bedlam_mesh;

architecture sim of tb_Bedlam_mesh is

  constant C_TB_SCOPE    : string := "TB_BEDLAM_MESH";
  constant C_CLK_PERIOD  : time   := 20 ns;
  constant C_TIMEOUT     : time   := 5 ms;

  constant C_RUNNING     : std_logic_vector(8-1 downto 0) := x"00";
  constant C_PASS        : std_logic_vector(8-1 downto 0) := x"01";
  constant C_VERDICT     : bedlam_addr_t := x"FF800000"; -- test_verdict of hart 0

  -- Index : side of the cluster, BEDLAM_NORTH...
  type     faces_t    is array (0 to BEDLAM_NB_FACE-1) of natural;
  type     verdicts_t is array (0 to BEDLAM_NB_FACE-1) of std_logic_vector(8-1 downto 0);

  -- Face of each compute cluster towards the middle
  constant C_FACE        : faces_t :=
    (BEDLAM_NORTH => BEDLAM_SOUTH
    ,BEDLAM_SOUTH => BEDLAM_NORTH
    ,BEDLAM_WEST  => BEDLAM_EAST
    ,BEDLAM_EAST  => BEDLAM_WEST);

  -- Place of each compute cluster on the grid
  constant C_CLUSTER_X   : faces_t :=
    (BEDLAM_NORTH => 1
    ,BEDLAM_SOUTH => 1
    ,BEDLAM_WEST  => 0
    ,BEDLAM_EAST  => 2);
  constant C_CLUSTER_Y   : faces_t :=
    (BEDLAM_NORTH => 2
    ,BEDLAM_SOUTH => 0
    ,BEDLAM_WEST  => 1
    ,BEDLAM_EAST  => 1);

  -- Bus : the targets are the compute clusters, and last the middle
  constant MIDDLE        : natural  := BEDLAM_NB_FACE;
  constant NB_TARGET     : positive := MIDDLE+1;

  constant C_CLUSTER_BA  : sbi_addrs_t(NB_TARGET-1 downto 0)(BEDLAM_ADDR_WIDTH-1 downto 0) :=
    (BEDLAM_NORTH => x"12000000"
    ,BEDLAM_SOUTH => x"10000000"
    ,BEDLAM_WEST  => x"01000000"
    ,BEDLAM_EAST  => x"21000000"
    ,MIDDLE       => x"11000000");

  signal   clk           : std_logic  := '0';
  signal   clk_ena       : boolean    := true;
  signal   arst_b        : std_logic  := '0';
  signal   verdicts      : verdicts_t := (others => C_RUNNING);

  signal   master_inis   : sbi_inis_t(BEDLAM_NB_FACE-1 downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                 wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   master_tgts   : sbi_tgts_t(BEDLAM_NB_FACE-1 downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   target_inis   : sbi_inis_t(NB_TARGET-1      downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                 wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   target_tgts   : sbi_tgts_t(NB_TARGET-1      downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));

  -- Links of the middle
  signal   link_tx_ini   : bedlam_link_inis_t;
  signal   link_tx_tgt   : bedlam_link_tgts_t;
  signal   link_rx_ini   : bedlam_link_inis_t;
  signal   link_rx_tgt   : bedlam_link_tgts_t;

begin

  clock_generator(clk, clk_ena, C_CLK_PERIOD, "TB Clock");

  -----------------------------------------------------------------------------
  -- Bus between the clusters. Its internal default slave answers the verdicts
  -----------------------------------------------------------------------------
  ins_icn : sbi_icn
    generic map
    (NAME                   => "ICN_MESH"
    ,NB_MASTER              => BEDLAM_NB_FACE
    ,MASTER_SEL             => "roundrobin"
    ,NB_TARGET              => NB_TARGET
    ,TARGET_ID              => C_CLUSTER_BA
    ,TARGET_ADDR_WIDTH      => (NB_TARGET-1 downto 0 => BEDLAM_ADDR_WIDTH - 2*BEDLAM_XY_WIDTH)
    ,TARGET_ADDR_ENCODING   => "binary"
    )
    port map
    (clk_i                  => clk
    ,cke_i                  => '1'
    ,arst_b_i               => arst_b
    ,sbi_inis_i             => master_inis
    ,sbi_tgts_o             => master_tgts
    ,sbi_inis_o             => target_inis
    ,sbi_tgts_i             => target_tgts
    );

  -----------------------------------------------------------------------------
  -- Middle
  -----------------------------------------------------------------------------
  ins_connectivity : Bedlam_connectivity
    port map
    (clk_i            => clk
    ,arst_b_i         => arst_b
    ,sbi_ini_i        => target_inis(MIDDLE)
    ,sbi_tgt_o        => target_tgts(MIDDLE)
    ,its_o            => open
    ,link_tx_ini_o    => link_tx_ini
    ,link_tx_tgt_i    => link_tx_tgt
    ,link_rx_ini_i    => link_rx_ini
    ,link_rx_tgt_o    => link_rx_tgt
    ,gpio_i           => (others => '0')
    ,gpio_o           => open
    ,gpio_oe_o        => open
    ,uart_tx_o        => open
    ,uart_rx_i        => '1'
    ,uart_cts_b_i     => '1'
    ,uart_rts_b_o     => open
    ,spi_sclk_o       => open
    ,spi_sclk_oe_o    => open
    ,spi_cs_b_o       => open
    ,spi_cs_b_oe_o    => open
    ,spi_io_i         => (others => '0')
    ,spi_io_o         => open
    ,spi_io_oe_o      => open
    ,i2c_scl_i        => '1'
    ,i2c_scl_o        => open
    ,i2c_scl_oe_o     => open
    ,i2c_sda_i        => '1'
    ,i2c_sda_o        => open
    ,i2c_sda_oe_o     => open
    ,pwm_o            => open
    );

  -----------------------------------------------------------------------------
  -- One compute cluster per side
  -----------------------------------------------------------------------------
  gen_compute : for side in 0 to BEDLAM_NB_FACE-1 generate
    signal tx_ini     : bedlam_link_inis_t;
    signal tx_tgt     : bedlam_link_tgts_t := (others => BEDLAM_LINK_TGT_NULL);
    signal rx_ini     : bedlam_link_inis_t := (others => BEDLAM_LINK_INI_NULL);
    signal rx_tgt     : bedlam_link_tgts_t;
  begin
    ins_compute : Bedlam_compute
      generic map
      (CLUSTER_X        => C_CLUSTER_X(side)
      ,CLUSTER_Y        => C_CLUSTER_Y(side)
      ,NB_HART          => 1
      ,SIM_RANDOM_INIT  => true
      )
      port map
      (clk_i            => clk
      ,arst_b_i         => arst_b
      ,its_i            => (others => '0')
      ,sbi_ini_o        => master_inis(side)
      ,sbi_tgt_i        => master_tgts(side)
      ,sbi_ini_i        => target_inis(side)
      ,sbi_tgt_o        => target_tgts(side)
      ,link_tx_ini_o    => tx_ini
      ,link_tx_tgt_i    => tx_tgt
      ,link_rx_ini_i    => rx_ini
      ,link_rx_tgt_o    => rx_tgt
      ,jtag_tgt_o       => open
      ,ndmreset_o       => open
      );

    -- The face towards the middle, the others have no neighbor
    link_rx_ini(side)    <= tx_ini(C_FACE(side));
    tx_tgt(C_FACE(side)) <= link_rx_tgt(side);
    rx_ini(C_FACE(side)) <= link_tx_ini(side);
    link_tx_tgt(side)    <= rx_tgt(C_FACE(side));

    p_verdict : process (clk)
    begin
      if rising_edge(clk) and master_inis(side).cs = '1' and master_inis(side).we = '1' and master_inis(side).addr = C_VERDICT
      then
        verdicts(side) <= master_inis(side).wdata;
      end if;
    end process p_verdict;
  end generate gen_compute;

  -----------------------------------------------------------------------------
  -- Sequencer
  -----------------------------------------------------------------------------
  p_sequencer : process
    constant C_ALL_PASS : verdicts_t := (others => C_PASS);
  begin
    log(ID_LOG_HDR, "Four compute clusters around a connectivity cluster", C_TB_SCOPE);

    wait for 5*C_CLK_PERIOD;
    wait until falling_edge(clk);
    arst_b <= '1';

    wait until verdicts = C_ALL_PASS for C_TIMEOUT;
    for side in verdicts'range loop
      check_value(verdicts(side), C_PASS, TB_ERROR, "Verdict of cluster " & to_string(side) & " (x00 : running, x8n : check n failed)", C_TB_SCOPE);
    end loop;

    report_alert_counters(FINAL);
    std.env.stop;
    wait;
  end process p_sequencer;

end architecture sim;
