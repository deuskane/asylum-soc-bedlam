-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_connectivity
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_connectivity.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Testbench of Bedlam_connectivity, one scenario (TEST) per run.
--              The SBI BFM takes the place of the harts.
--              Outside of the pins : a cable from the TX to the RX of the UART,
--              SPI slaves that answer the complement of what they receive, the
--              I2C BFM and its pull-ups
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-02  1.1      mrosiere Clock of the bus
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library bitvis_vip_sbi;
use     bitvis_vip_sbi.sbi_bfm_pkg.all;

library bitvis_vip_i2c;
use     bitvis_vip_i2c.i2c_bfm_pkg.all;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.techmap_pkg.all;
use     asylum.Bedlam_pkg.all;

library work;
use     work.tb_Bedlam_connectivity_pkg.all;
use     work.tb_Bedlam_connectivity_tests_pkg.all;

entity tb_Bedlam_connectivity is
  generic
    (TEST             : string   := "map" -- Scenario (C_TESTS)
    ;ICN_PERIOD       : positive := 13    -- Period in ns of the clock of the bus, 20 for the DUT
    );
end entity tb_Bedlam_connectivity;

architecture sim of tb_Bedlam_connectivity is

  signal   clk          : std_logic := '0';
  signal   clk_ena      : boolean   := true;
  signal   clk_icn      : std_logic := '0';
  signal   arst_b       : std_logic := '0'; -- Reset of the DUT, asynchronous
  signal   arst_b_icn   : std_logic := '0'; -- Reset of the bus, asynchronous
  signal   arst_b_sync  : std_logic;        -- Released on clk
  signal   arst_b_icn_sync : std_logic;     -- Released on clk_icn
  signal   its          : its_t;

  signal   sbi_if       : t_sbi_if (addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                    wdata(SBI_DATA_WIDTH   -1 downto 0),
                                    rdata(SBI_DATA_WIDTH   -1 downto 0)) := init_sbi_if_signals(BEDLAM_ADDR_WIDTH, SBI_DATA_WIDTH);
  signal   sbi_ini      : sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   sbi_tgt      : sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0));

  signal   pins_i       : pins_i_t  := C_PINS_I_INIT;
  signal   pins_o       : pins_o_t;

  signal   spi_sclk_oe  : std_logic;
  signal   spi_cs_b     : std_logic_vector(4-1 downto 0);
  signal   spi_cs_b_oe  : std_logic_vector(4-1 downto 0);
  signal   spi_io_i     : std_logic_vector(8-1 downto 0);
  signal   spi_io_o     : std_logic_vector(8-1 downto 0);
  signal   spi_io_oe    : std_logic_vector(8-1 downto 0);

  signal   link_tx_ini  : bedlam_link_inis_t;
  signal   link_tx_tgt  : bedlam_link_tgts_t := (others => BEDLAM_LINK_TGT_NULL);
  signal   link_rx_ini  : bedlam_link_inis_t := (others => BEDLAM_LINK_INI_NULL);
  signal   link_rx_tgt  : bedlam_link_tgts_t;

  signal   i2c_if       : t_i2c_if  := (scl => 'Z', sda => 'Z');
  signal   i2c_scl_i    : std_logic;
  signal   i2c_scl_o    : std_logic;
  signal   i2c_scl_oe   : std_logic;
  signal   i2c_sda_i    : std_logic;
  signal   i2c_sda_o    : std_logic;
  signal   i2c_sda_oe   : std_logic;

begin

  clock_generator(clk    , clk_ena, C_CLK_PERIOD   , "Clock of the DUT");
  clock_generator(clk_icn, clk_ena, ICN_PERIOD*1 ns, "Clock of the bus");

  arst_b_icn <= '1' after C_RESET;

  ins_arst_b_sync : sync2dffrn
    port map (clk_i => clk    , arst_b_i => arst_b    , d_i => '1', q_o => arst_b_sync);

  ins_arst_b_icn_sync : sync2dffrn
    port map (clk_i => clk_icn, arst_b_i => arst_b_icn, d_i => '1', q_o => arst_b_icn_sync);

  -----------------------------------------------------------------------------
  -- DUT
  -----------------------------------------------------------------------------
  dut : Bedlam_connectivity
    generic map
    (CLOCK_FREQ       => C_CLOCK_FREQ
    ,BAUD_RATE        => C_BAUD_RATE
    ,NB_GPIO          => C_NB_GPIO
    ,FIFO_DEPTH       => C_FIFO_DEPTH
    )
    port map
    (clk_i            => clk
    ,arst_b_i         => arst_b_sync
    ,clk_icn_i        => clk_icn
    ,arst_b_icn_i     => arst_b_icn_sync
    ,sbi_ini_i        => sbi_ini
    ,sbi_tgt_o        => sbi_tgt
    ,its_o            => its
    ,link_tx_ini_o    => link_tx_ini
    ,link_tx_tgt_i    => link_tx_tgt
    ,link_rx_ini_i    => link_rx_ini
    ,link_rx_tgt_o    => link_rx_tgt
    ,gpio_i           => pins_i.gpio
    ,gpio_o           => pins_o.gpio
    ,gpio_oe_o        => pins_o.gpio_oe
    ,uart_tx_o        => pins_o.uart_tx
    ,uart_rx_i        => pins_o.uart_tx -- Cable
    ,uart_cts_b_i     => pins_i.uart_cts_b
    ,uart_rts_b_o     => pins_o.uart_rts_b
    ,spi_sclk_o       => pins_o.spi_sclk
    ,spi_sclk_oe_o    => spi_sclk_oe
    ,spi_cs_b_o       => spi_cs_b
    ,spi_cs_b_oe_o    => spi_cs_b_oe
    ,spi_io_i         => spi_io_i
    ,spi_io_o         => spi_io_o
    ,spi_io_oe_o      => spi_io_oe
    ,i2c_scl_i        => i2c_scl_i
    ,i2c_scl_o        => i2c_scl_o
    ,i2c_scl_oe_o     => i2c_scl_oe
    ,i2c_sda_i        => i2c_sda_i
    ,i2c_sda_o        => i2c_sda_o
    ,i2c_sda_oe_o     => i2c_sda_oe
    ,pwm_o            => pins_o.pwm
    );

  sbi_ini.cs      <= sbi_if.cs;
  sbi_ini.addr    <= std_logic_vector(sbi_if.addr);
  sbi_ini.re      <= sbi_if.rena;
  sbi_ini.we      <= sbi_if.wena;
  sbi_ini.wdata   <= sbi_if.wdata;
  sbi_if.ready    <= sbi_tgt.ready;
  sbi_if.rdata    <= sbi_tgt.rdata;

  -----------------------------------------------------------------------------
  -- SPI slaves : MISO = not MOSI for the selected one, 'X' if several ones
  -----------------------------------------------------------------------------
  pins_o.spi_cs_b <= spi_cs_b or not spi_cs_b_oe; -- Pull-ups

  p_spi : process (all)
    variable nb : natural;
  begin
    nb := 0;
    for i in pins_o.spi_cs_b'range loop
      if pins_o.spi_cs_b(i) = '0'
      then
        nb := nb + 1;
      end if;
    end loop;
    spi_io_i    <= (others => '0');
    if nb = 1 and spi_sclk_oe = '1' and spi_io_oe(0) = '1'
    then
      spi_io_i(1) <= not spi_io_o(0);
    elsif nb > 1
    then
      spi_io_i(1) <= 'X';
    end if;
  end process p_spi;

  -----------------------------------------------------------------------------
  -- I2C bus : open drain
  -----------------------------------------------------------------------------
  i2c_if.scl      <= 'H';
  i2c_if.sda      <= 'H';
  i2c_if.scl      <= i2c_scl_o when i2c_scl_oe = '1' else 'Z';
  i2c_if.sda      <= i2c_sda_o when i2c_sda_oe = '1' else 'Z';
  i2c_scl_i       <= to_x01(i2c_if.scl);
  i2c_sda_i       <= to_x01(i2c_if.sda);

  -----------------------------------------------------------------------------
  -- Sequencer
  -----------------------------------------------------------------------------
  p_sequencer : process
  begin
    log(ID_LOG_HDR, "TEST " & TEST, C_TB_SCOPE);

    i2c_if <= init_i2c_if_signals(VOID);
    do_reset(clk_icn, arst_b);

    run_test(TEST, clk_icn, arst_b, its, sbi_if, pins_i, pins_o, i2c_if, link_tx_ini, link_tx_tgt, link_rx_ini, link_rx_tgt);

    report_alert_counters(FINAL);
    std.env.stop;
    wait;
  end process p_sequencer;

end architecture sim;
