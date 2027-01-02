-------------------------------------------------------------------------------
-- Title      : Bedlam_top
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : Bedlam_top.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Top level : a compute cluster, a connectivity cluster, and the
--              bus between them.
--                * connectivity X = 0, Y = 0
--                * compute      X = 1, Y = 0
--              Globally asynchronous, locally synchronous (GALS) : each cluster
--              has its clock, and the bus between them another one. The three
--              clocks have no relation. The crossings are in the clusters.
--              The harts use the peripherals at the global addresses of the
--              connectivity cluster (esw/include/top.h), and receive their
--              interrupts.
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-02  1.1      mrosiere Options of the harts
-- 2027-01-02  1.2      mrosiere Connectivity cluster at (0,0), compute cluster at (1,0)
-- 2027-01-02  2.0      mrosiere Three clocks (was clk_i) : clk_compute_i, clk_icn_i and
--                               clk_connectivity_i
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.icn_pkg.all;
use     asylum.jtag_pkg.all;
use     asylum.techmap_pkg.all;
use     asylum.Bedlam_pkg.all;

entity Bedlam_top is
  generic
    (CLOCK_FREQ       : positive               := 50_000_000 -- Frequency of clk_connectivity_i in Hz
    ;BAUD_RATE        : positive               := 115_200    -- UART baud rate after the reset
    ;NB_HART          : positive               := 2          -- Number of harts
    ;RAM_DEPTH        : positive               := 1024       -- Size of the RAM in bytes, a power of 2
    ;NB_GPIO          : positive range 1 to 4  := 3          -- Number of GPIO banks, 8 pins each
    ;FIFO_DEPTH       : positive               := 4          -- Depth of each FIFO of the UART, the SPI and the I2C, a power of 2
    ;DEBUG_ENABLE     : boolean                := false      -- Debug unit of the harts, on the JTAG pins
    ;NB_TRIGGERS      : natural                := 2          -- Hardware breakpoints of each hart (DEBUG_ENABLE)

    -- Options of the harts, the same for all : see WardRV. Compile the program for
    -- the same instruction set
    ;RV32E            : boolean                := false      -- 16 registers instead of 32
    ;ZMMUL            : boolean                := false      -- Multiplications
    ;M                : boolean                := false      -- Multiplications and divisions
    ;C                : boolean                := false      -- Compressed instructions
    ;ALU_WIDTH        : positive               := 32         -- Bits computed by the ALU per cycle, 8 or 32
    ;SHIFT_STEP       : positive               := 32         -- Largest shift per pass of the ALU : 1, 2, 4, 8, 16 or 32, ALU_WIDTH at most
    ;RF_READ_PORTS    : positive               := 2          -- Read ports of the registers, 1 or 2

    ;SIM_RANDOM_INIT  : boolean                := false      -- Simulation only : pseudo-random initial content of the RAM (else 'U')
    );
  port
    -- Clocks, without any relation between them
    (clk_compute_i    : in    std_logic -- Compute cluster : harts, RAM, debug unit
    ;clk_icn_i        : in    std_logic -- Bus between the clusters
    ;clk_connectivity_i : in  std_logic -- Connectivity cluster : peripherals

    ;arst_b_i         : in    std_logic -- asynchronous reset, its end is resynchronized on each clock

    -- GPIO : bank b is 8*b+7 downto 8*b, inputs after the reset
    ;gpio_io          : inout std_logic_vector(8*NB_GPIO-1 downto 0)

    -- UART
    ;uart_tx_o        : out   std_logic
    ;uart_rx_i        : in    std_logic
    ;uart_cts_b_i     : in    std_logic -- Clear   To Send (active low)
    ;uart_rts_b_o     : out   std_logic -- Request To Send (active low)

    -- SPI master, 4 slaves. io : 0 MOSI, 1 MISO, 2 WP#, 3 HOLD#, or 8 data lines
    ;spi_sclk_io      : inout std_logic
    ;spi_cs_b_io      : inout std_logic_vector(4-1 downto 0)
    ;spi_io_io        : inout std_logic_vector(8-1 downto 0)

    -- I2C, open drain : external pull-ups
    ;i2c_scl_io       : inout std_logic
    ;i2c_sda_io       : inout std_logic

    -- PWM
    ;pwm_o            : out   std_logic

    -- JTAG, without TRST* (DEBUG_ENABLE)
    ;jtag_tck_i       : in    std_logic
    ;jtag_tms_i       : in    std_logic
    ;jtag_tdi_i       : in    std_logic
    ;jtag_tdo_io      : inout std_logic -- 'Z' when the TAP does not shift
    );
end entity Bedlam_top;

architecture rtl of Bedlam_top is

  -- Resets : one per clock, released on its clock
  signal   arst_b_compute        : std_logic; -- Also the debug unit
  signal   arst_b_icn            : std_logic;
  signal   arst_b_connectivity   : std_logic;
  signal   ndmreset              : std_logic; -- Request of the debugger
  signal   sys_arst_b            : std_logic; -- Everything but the debug unit, asynchronous

  -- Bus between the clusters. Targets : the connectivity cluster
  constant TARGET_CONNECTIVITY   : natural  := 0;
  constant NB_TARGET             : positive := 1;
  constant TARGET_BA             : sbi_addrs_t(NB_TARGET-1 downto 0)(BEDLAM_ADDR_WIDTH-1 downto 0) :=
    (TARGET_CONNECTIVITY => x"00000000"); -- X = 0, Y = 0

  signal   master_inis           : sbi_inis_t(0           downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   master_tgts           : sbi_tgts_t(0           downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   target_inis           : sbi_inis_t(NB_TARGET-1 downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   target_tgts           : sbi_tgts_t(NB_TARGET-1 downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));

  -- Interrupts of the harts
  signal   its                   : std_logic_vector(BEDLAM_COMPUTE_NB_ITS-1 downto 0);

  -- JTAG
  signal   jtag_ini              : jtag_ini_t;
  signal   jtag_tgt              : jtag_tgt_t;

  -- Pads
  signal   gpio_in               : std_logic_vector(8*NB_GPIO-1 downto 0);
  signal   gpio_out              : std_logic_vector(8*NB_GPIO-1 downto 0);
  signal   gpio_oe               : std_logic_vector(8*NB_GPIO-1 downto 0);
  signal   spi_sclk              : std_logic;
  signal   spi_sclk_oe           : std_logic;
  signal   spi_cs_b              : std_logic_vector(4-1 downto 0);
  signal   spi_cs_b_oe           : std_logic_vector(4-1 downto 0);
  signal   spi_in                : std_logic_vector(8-1 downto 0);
  signal   spi_out               : std_logic_vector(8-1 downto 0);
  signal   spi_oe                : std_logic_vector(8-1 downto 0);
  signal   i2c_scl_in            : std_logic;
  signal   i2c_scl_out           : std_logic;
  signal   i2c_scl_oe            : std_logic;
  signal   i2c_sda_in            : std_logic;
  signal   i2c_sda_out           : std_logic;
  signal   i2c_sda_oe            : std_logic;

begin  -- architecture rtl

  -----------------------------------------------------------------------------
  -- Resets : the start is asynchronous, the end is synchronous to each clock.
  -- The compute cluster applies the request of the debugger by itself
  -----------------------------------------------------------------------------
  sys_arst_b <= arst_b_i and not ndmreset; -- ndmreset is a register, 0 when arst_b_i = 0 : no glitch

  ins_arst_b_compute : sync2dffrn
    port map (clk_i => clk_compute_i, arst_b_i => arst_b_i, d_i => '1', q_o => arst_b_compute);

  ins_arst_b_icn : sync2dffrn
    port map (clk_i => clk_icn_i, arst_b_i => sys_arst_b, d_i => '1', q_o => arst_b_icn);

  ins_arst_b_connectivity : sync2dffrn
    port map (clk_i => clk_connectivity_i, arst_b_i => sys_arst_b, d_i => '1', q_o => arst_b_connectivity);

  -----------------------------------------------------------------------------
  -- Compute cluster. It is the only one : nobody at the end of its links, and
  -- nobody accesses it
  -----------------------------------------------------------------------------
  ins_compute : Bedlam_compute
    generic map
    (CLUSTER_X        => 1
    ,CLUSTER_Y        => 0
    ,NB_HART          => NB_HART
    ,RAM_DEPTH        => RAM_DEPTH
    ,DEBUG_ENABLE     => DEBUG_ENABLE
    ,NB_TRIGGERS      => NB_TRIGGERS
    ,RV32E            => RV32E
    ,ZMMUL            => ZMMUL
    ,M                => M
    ,C                => C
    ,ALU_WIDTH        => ALU_WIDTH
    ,SHIFT_STEP       => SHIFT_STEP
    ,RF_READ_PORTS    => RF_READ_PORTS
    ,SIM_RANDOM_INIT  => SIM_RANDOM_INIT
    )
    port map
    (clk_i            => clk_compute_i
    ,arst_b_i         => arst_b_compute
    ,clk_icn_i        => clk_icn_i
    ,arst_b_icn_i     => arst_b_icn
    ,its_i            => its
    ,sbi_ini_o        => master_inis(0)
    ,sbi_tgt_i        => master_tgts(0)
    ,sbi_ini_i        => open
    ,sbi_tgt_o        => open
    ,link_tx_ini_o    => open
    ,link_tx_tgt_i    => open
    ,link_rx_ini_i    => open
    ,link_rx_tgt_o    => open
    ,jtag_ini_i       => jtag_ini
    ,jtag_tgt_o       => jtag_tgt
    ,ndmreset_o       => ndmreset
    );

  -----------------------------------------------------------------------------
  -- Bus between the clusters. Its internal default slave answers the places of
  -- the grid without cluster (reads 0)
  -----------------------------------------------------------------------------
  ins_icn : sbi_icn
    generic map
    (NAME                   => "ICN_TOP"
    ,NB_MASTER              => 1
    ,NB_TARGET              => NB_TARGET
    ,TARGET_ID              => TARGET_BA
    ,TARGET_ADDR_WIDTH      => (NB_TARGET-1 downto 0 => BEDLAM_ADDR_WIDTH - 2*BEDLAM_XY_WIDTH)
    ,TARGET_ADDR_ENCODING   => "binary"
    ,INTERNAL_DEFAULT_SLAVE => true
    )
    port map
    (clk_i                  => clk_icn_i
    ,cke_i                  => '1'
    ,arst_b_i               => arst_b_icn
    ,sbi_inis_i             => master_inis
    ,sbi_tgts_o             => master_tgts
    ,sbi_inis_o             => target_inis
    ,sbi_tgts_i             => target_tgts
    );

  -----------------------------------------------------------------------------
  -- Connectivity cluster
  -----------------------------------------------------------------------------
  ins_connectivity : Bedlam_connectivity
    generic map
    (CLOCK_FREQ       => CLOCK_FREQ
    ,BAUD_RATE        => BAUD_RATE
    ,NB_GPIO          => NB_GPIO
    ,FIFO_DEPTH       => FIFO_DEPTH
    )
    port map
    (clk_i            => clk_connectivity_i
    ,arst_b_i         => arst_b_connectivity
    ,clk_icn_i        => clk_icn_i
    ,arst_b_icn_i     => arst_b_icn
    ,sbi_ini_i        => target_inis(TARGET_CONNECTIVITY)
    ,sbi_tgt_o        => target_tgts(TARGET_CONNECTIVITY)
    ,its_o            => its(BEDLAM_CONNECTIVITY_NB_ITS-1 downto 0)
    ,link_tx_ini_o    => open
    ,link_tx_tgt_i    => open
    ,link_rx_ini_i    => open
    ,link_rx_tgt_o    => open
    ,gpio_i           => gpio_in
    ,gpio_o           => gpio_out
    ,gpio_oe_o        => gpio_oe
    ,uart_tx_o        => uart_tx_o
    ,uart_rx_i        => uart_rx_i
    ,uart_cts_b_i     => uart_cts_b_i
    ,uart_rts_b_o     => uart_rts_b_o
    ,spi_sclk_o       => spi_sclk
    ,spi_sclk_oe_o    => spi_sclk_oe
    ,spi_cs_b_o       => spi_cs_b
    ,spi_cs_b_oe_o    => spi_cs_b_oe
    ,spi_io_i         => spi_in
    ,spi_io_o         => spi_out
    ,spi_io_oe_o      => spi_oe
    ,i2c_scl_i        => i2c_scl_in
    ,i2c_scl_o        => i2c_scl_out
    ,i2c_scl_oe_o     => i2c_scl_oe
    ,i2c_sda_i        => i2c_sda_in
    ,i2c_sda_o        => i2c_sda_out
    ,i2c_sda_oe_o     => i2c_sda_oe
    ,pwm_o            => pwm_o
    );

  its(BEDLAM_COMPUTE_NB_ITS-1 downto BEDLAM_CONNECTIVITY_NB_ITS) <= (others => '0');

  -----------------------------------------------------------------------------
  -- JTAG : TCK is resynchronized, the TAP uses it 2 to 3 clock cycles after the
  -- pin. TMS and TDI are stable at this time if TCK is below the frequency of
  -- clk_compute_i / 8
  -----------------------------------------------------------------------------
  ins_tck_sync : sync2dffrn
    port map
    (clk_i            => clk_compute_i
    ,arst_b_i         => arst_b_compute
    ,d_i              => jtag_tck_i
    ,q_o              => jtag_ini.tck
    );

  jtag_ini.tms    <= jtag_tms_i;
  jtag_ini.tdi    <= jtag_tdi_i;
  jtag_ini.trst_n <= '1';

  pad_jtag_tdo : obuf
    port map (buf_io => jtag_tdo_io, d_i => jtag_tgt.tdo, oe_i => jtag_tgt.tdo_en);

  -----------------------------------------------------------------------------
  -- Pads
  -----------------------------------------------------------------------------
  gen_pad_gpio : for i in gpio_io'range generate
    pad_gpio : iobuf
      port map (buf_io => gpio_io(i), d_i => gpio_out(i), d_o => gpio_in(i), oe_i => gpio_oe(i), ie_i => '1');
  end generate gen_pad_gpio;

  pad_spi_sclk : obuf
    port map (buf_io => spi_sclk_io, d_i => spi_sclk, oe_i => spi_sclk_oe);

  gen_pad_spi_cs_b : for i in spi_cs_b_io'range generate
    pad_spi_cs_b : obuf
      port map (buf_io => spi_cs_b_io(i), d_i => spi_cs_b(i), oe_i => spi_cs_b_oe(i));
  end generate gen_pad_spi_cs_b;

  gen_pad_spi_io : for i in spi_io_io'range generate
    pad_spi_io : iobuf
      port map (buf_io => spi_io_io(i), d_i => spi_out(i), d_o => spi_in(i), oe_i => spi_oe(i), ie_i => '1');
  end generate gen_pad_spi_io;

  pad_i2c_scl : iobuf
    port map (buf_io => i2c_scl_io, d_i => i2c_scl_out, d_o => i2c_scl_in, oe_i => i2c_scl_oe, ie_i => '1');

  pad_i2c_sda : iobuf
    port map (buf_io => i2c_sda_io, d_i => i2c_sda_out, d_o => i2c_sda_in, oe_i => i2c_sda_oe, ie_i => '1');

end architecture rtl;
