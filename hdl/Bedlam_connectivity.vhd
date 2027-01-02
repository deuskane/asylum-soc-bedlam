-------------------------------------------------------------------------------
-- Title      : Bedlam_connectivity
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : Bedlam_connectivity.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Connectivity cluster : the peripherals of the SoC, and nothing
--              else (no hart, no RAM). One bus port : every hart of every
--              compute cluster reaches the registers of every peripheral.
--              The peripherals are the Asylum IPs as they are (sbi_*), the
--              cluster only gives them an address, an interrupt line and pins.
--              The links of the compute clusters go through it.
--              The cluster has its own clock, clk_i. The bus between the
--              clusters is on clk_icn_i : the crossing is here (sbi_cdc).
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-01  1.1      mrosiere Links of the compute clusters : each face goes through to
--                               the opposite one
-- 2027-01-01  1.2      mrosiere Only the offset of the address is decoded
-- 2027-01-02  1.3      mrosiere Interrupt of the I2C
-- 2027-01-02  2.0      mrosiere The bus from the other clusters (clk_icn_i) is asynchronous
--                               to clk_i. Interrupts : registers
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.math_pkg.all;
use     asylum.icn_pkg.all;
use     asylum.gpio_pkg.all;
use     asylum.GPIO_irq_csr_pkg.all;
use     asylum.uart_pkg.all;
use     asylum.UART_csr_pkg.all;
use     asylum.spi_pkg.all;
use     asylum.SPI_csr_pkg.all;
use     asylum.i2c_pkg.all;
use     asylum.I2C_csr_pkg.all;
use     asylum.timer_pkg.all;
use     asylum.timer_csr_pkg.all;
use     asylum.pwm_pkg.all;
use     asylum.PWM_csr_pkg.all;
use     asylum.crc_pkg.all;
use     asylum.crc_csr_pkg.all;
use     asylum.spinlock_pkg.all;
use     asylum.spinlock_csr_pkg.all;
use     asylum.Bedlam_pkg.all;

entity Bedlam_connectivity is
  generic
    (CLOCK_FREQ       : positive               := 50_000_000 -- Frequency of clk_i in Hz : reset value of the UART and I2C prescalers
    ;BAUD_RATE        : positive               := 115_200    -- Reset value of the UART baud rate
    ;NB_GPIO          : positive range 1 to 4  := 3          -- Number of GPIO banks, 8 lines each
    ;FIFO_DEPTH       : positive               := 4          -- Depth of each FIFO of the UART, the SPI and the I2C, a power of 2
    );
  port
    (clk_i            : in  std_logic -- Clock of the cluster
    ;arst_b_i         : in  std_logic -- asynchronous reset

    -- Clock of the bus between the clusters (sbi_*). The links are wires, on
    -- the same clock
    ;clk_icn_i        : in  std_logic
    ;arst_b_icn_i     : in  std_logic -- asynchronous reset

    -- From the compute clusters. Every access is for this cluster : only the
    -- offset of the address is decoded
    ;sbi_ini_i        : in  sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                      wdata(SBI_DATA_WIDTH   -1 downto 0))
    ;sbi_tgt_o        : out sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0))

    -- Interrupts to the compute clusters (BEDLAM_IT_*) : levels, registers of clk_i
    ;its_o            : out std_logic_vector(BEDLAM_CONNECTIVITY_NB_ITS-1 downto 0)

    -- Links of the compute clusters, one per face (BEDLAM_NORTH,
    -- ...), that only go through
    ;link_tx_ini_o    : out bedlam_link_inis_t
    ;link_tx_tgt_i    : in  bedlam_link_tgts_t := (others => BEDLAM_LINK_TGT_NULL)
    ;link_rx_ini_i    : in  bedlam_link_inis_t := (others => BEDLAM_LINK_INI_NULL)
    ;link_rx_tgt_o    : out bedlam_link_tgts_t

    -- GPIO : bank b is 8*b+7 downto 8*b, inputs after reset
    ;gpio_i           : in  std_logic_vector(8*NB_GPIO-1 downto 0)
    ;gpio_o           : out std_logic_vector(8*NB_GPIO-1 downto 0)
    ;gpio_oe_o        : out std_logic_vector(8*NB_GPIO-1 downto 0)

    -- UART
    ;uart_tx_o        : out std_logic
    ;uart_rx_i        : in  std_logic
    ;uart_cts_b_i     : in  std_logic -- Clear   To Send (active low)
    ;uart_rts_b_o     : out std_logic -- Request To Send (active low)

    -- SPI master, 4 slaves. io : 0 MOSI, 1 MISO, 2 WP#, 3 HOLD#, or 8 data lines
    ;spi_sclk_o       : out std_logic
    ;spi_sclk_oe_o    : out std_logic
    ;spi_cs_b_o       : out std_logic_vector(4-1 downto 0)
    ;spi_cs_b_oe_o    : out std_logic_vector(4-1 downto 0)
    ;spi_io_i         : in  std_logic_vector(8-1 downto 0)
    ;spi_io_o         : out std_logic_vector(8-1 downto 0)
    ;spi_io_oe_o      : out std_logic_vector(8-1 downto 0)

    -- I2C master and slave, open drain : oe = 1 pulls the line low
    ;i2c_scl_i        : in  std_logic
    ;i2c_scl_o        : out std_logic
    ;i2c_scl_oe_o     : out std_logic
    ;i2c_sda_i        : in  std_logic
    ;i2c_sda_o        : out std_logic
    ;i2c_sda_oe_o     : out std_logic

    -- PWM
    ;pwm_o            : out std_logic
    );
end entity Bedlam_connectivity;

architecture rtl of Bedlam_connectivity is

  -- Targets of the interconnect, the GPIO banks last
  constant TARGET_UART           : natural  := 0;
  constant TARGET_SPI            : natural  := 1;
  constant TARGET_I2C            : natural  := 2;
  constant TARGET_TIMER          : natural  := 3;
  constant TARGET_PWM            : natural  := 4;
  constant TARGET_CRC            : natural  := 5;
  constant TARGET_SPINLOCK       : natural  := 6;
  constant TARGET_GPIO           : natural  := 7;
  constant NB_TARGET             : positive := 7+NB_GPIO;

  function offset(value : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(value, BEDLAM_OFFSET_WIDTH));
  end function offset;

  function target_id return sbi_addrs_t is
    variable ba      : sbi_addrs_t(NB_TARGET-1 downto 0)(BEDLAM_OFFSET_WIDTH-1 downto 0);
  begin
    ba(TARGET_UART)     := offset(BEDLAM_UART_OFFSET);
    ba(TARGET_SPI)      := offset(BEDLAM_SPI_OFFSET);
    ba(TARGET_I2C)      := offset(BEDLAM_I2C_OFFSET);
    ba(TARGET_TIMER)    := offset(BEDLAM_TIMER_OFFSET);
    ba(TARGET_PWM)      := offset(BEDLAM_PWM_OFFSET);
    ba(TARGET_CRC)      := offset(BEDLAM_CRC_OFFSET);
    ba(TARGET_SPINLOCK) := offset(BEDLAM_SPINLOCK_OFFSET);
    for b in 0 to NB_GPIO-1 loop
      ba(TARGET_GPIO+b) := offset(BEDLAM_GPIO_OFFSET + b * 2**GPIO_IRQ_ADDR_WIDTH);
    end loop;
    return ba;
  end function target_id;

  constant TARGET_ADDR_WIDTH     : naturals_t(NB_TARGET-1 downto 0) :=
    (TARGET_UART     => UART_ADDR_WIDTH
    ,TARGET_SPI      => SPI_ADDR_WIDTH
    ,TARGET_I2C      => I2C_ADDR_WIDTH
    ,TARGET_TIMER    => TIMER_ADDR_WIDTH
    ,TARGET_PWM      => PWM_ADDR_WIDTH
    ,TARGET_CRC      => CRC_ADDR_WIDTH
    ,TARGET_SPINLOCK => SPINLOCK_ADDR_WIDTH
    ,others          => GPIO_IRQ_ADDR_WIDTH
    );

  -- I2C at 100 kHz after reset, CLOCK_FREQ up to 102 MHz
  constant I2C_PRESCALER_RATIO   : std_logic_vector(8-1 downto 0) := std_logic_vector(to_unsigned(CLOCK_FREQ/400_000-1, 8));

  -- Accesses of the compute clusters, on clk_icn_i
  signal   in_ini                : sbi_ini_t(addr (BEDLAM_OFFSET_WIDTH-1 downto 0),
                                             wdata(SBI_DATA_WIDTH     -1 downto 0));

  -- Interconnect <- compute clusters, on clk_i
  signal   master_inis           : sbi_inis_t(0 downto 0)(addr (BEDLAM_OFFSET_WIDTH-1 downto 0),
                                                          wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   master_tgts           : sbi_tgts_t(0 downto 0)(rdata(SBI_DATA_WIDTH     -1 downto 0));

  -- Interconnect -> peripherals
  signal   target_inis           : sbi_inis_t(NB_TARGET-1 downto 0)(addr (BEDLAM_OFFSET_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   target_tgts           : sbi_tgts_t(NB_TARGET-1 downto 0)(rdata(SBI_DATA_WIDTH     -1 downto 0));

  signal   gpio_its              : std_logic_vector(NB_GPIO-1 downto 0);
  signal   its                   : std_logic_vector(its_o'range);

begin  -- architecture rtl

  -----------------------------------------------------------------------------
  -- From the compute clusters : clk_icn_i -> clk_i
  -----------------------------------------------------------------------------
  in_ini.cs    <= sbi_ini_i.cs;
  in_ini.re    <= sbi_ini_i.re;
  in_ini.we    <= sbi_ini_i.we;
  in_ini.addr  <= sbi_ini_i.addr(BEDLAM_OFFSET_WIDTH-1 downto 0);
  in_ini.wdata <= sbi_ini_i.wdata;

  ins_in_cdc : sbi_cdc
    generic map
    (NAME                   => "IN_CONNECTIVITY"
    )
    port map
    (s_clk_i                => clk_icn_i
    ,s_arst_b_i             => arst_b_icn_i
    ,s_sbi_ini_i            => in_ini
    ,s_sbi_tgt_o            => sbi_tgt_o
    ,m_clk_i                => clk_i
    ,m_arst_b_i             => arst_b_i
    ,m_sbi_ini_o            => master_inis(0)
    ,m_sbi_tgt_i            => master_tgts(0)
    );

  -----------------------------------------------------------------------------
  -- Interconnect. An address without peripheral is answered by its internal
  -- default slave (reads 0) : a wrong address does not stop the bus
  -----------------------------------------------------------------------------
  ins_icn : sbi_icn
    generic map
    (NAME                   => "ICN_CONNECTIVITY"
    ,NB_MASTER              => 1
    ,NB_TARGET              => NB_TARGET
    ,TARGET_SEL             => "or"
    ,TARGET_ID              => target_id
    ,TARGET_ADDR_WIDTH      => TARGET_ADDR_WIDTH
    ,TARGET_ADDR_ENCODING   => "binary"
    ,INTERNAL_DEFAULT_SLAVE => true
    )
    port map
    (clk_i                  => clk_i
    ,cke_i                  => '1'
    ,arst_b_i               => arst_b_i
    ,sbi_inis_i             => master_inis
    ,sbi_tgts_o             => master_tgts
    ,sbi_inis_o             => target_inis
    ,sbi_tgts_i             => target_tgts
    );

  -----------------------------------------------------------------------------
  -- GPIO : one interrupt line for all the banks, on both edges of the inputs
  -----------------------------------------------------------------------------
  gen_gpio : for b in 0 to NB_GPIO-1 generate
    ins_gpio : sbi_GPIO_irq
      generic map
      (NAME              => "GPIO" & integer'image(b)
      ,NB_IO             => 8
      ,DATA_OE_INIT      => x"00"
      ,IRQ_POSEDGE       => x"FF"
      ,IRQ_NEGEDGE       => x"FF"
      )
      port map
      (clk_i             => clk_i
      ,cke_i             => '1'
      ,arstn_i           => arst_b_i
      ,sbi_ini_i         => target_inis(TARGET_GPIO+b)
      ,sbi_tgt_o         => target_tgts(TARGET_GPIO+b)
      ,data_i            => gpio_i   (8*b+7 downto 8*b)
      ,data_o            => gpio_o   (8*b+7 downto 8*b)
      ,data_oe_o         => gpio_oe_o(8*b+7 downto 8*b)
      ,it_o              => gpio_its(b)
      );
  end generate gen_gpio;

  its(BEDLAM_IT_GPIO) <= or gpio_its;

  -----------------------------------------------------------------------------
  -- UART
  -----------------------------------------------------------------------------
  ins_uart : sbi_UART
    generic map
    (NAME                  => "UART"
    ,BAUD_RATE             => BAUD_RATE
    ,CLOCK_FREQ            => CLOCK_FREQ
    ,DEPTH_TX              => FIFO_DEPTH
    ,DEPTH_RX              => FIFO_DEPTH
    )
    port map
    (clk_i                 => clk_i
    ,arst_b_i              => arst_b_i
    ,sbi_ini_i             => target_inis(TARGET_UART)
    ,sbi_tgt_o             => target_tgts(TARGET_UART)
    ,uart_tx_o             => uart_tx_o
    ,uart_rx_i             => uart_rx_i
    ,uart_cts_b_i          => uart_cts_b_i
    ,uart_rts_b_o          => uart_rts_b_o
    ,it_o                  => its(BEDLAM_IT_UART)
    ,debug_o               => open
    );

  -----------------------------------------------------------------------------
  -- SPI
  -----------------------------------------------------------------------------
  ins_spi : sbi_SPI
    generic map
    (NAME                  => "SPI"
    ,USER_DEFINE_PRESCALER => true
    ,PRESCALER_RATIO       => x"00"
    ,DEPTH_CMD             => FIFO_DEPTH
    ,DEPTH_TX              => FIFO_DEPTH
    ,DEPTH_RX              => FIFO_DEPTH
    ,HANDLE_HOLD_WP        => true
    )
    port map
    (clk_i                 => clk_i
    ,arst_b_i              => arst_b_i
    ,sbi_ini_i             => target_inis(TARGET_SPI)
    ,sbi_tgt_o             => target_tgts(TARGET_SPI)
    ,sclk_o                => spi_sclk_o
    ,sclk_oe_o             => spi_sclk_oe_o
    ,cs_b_o                => spi_cs_b_o
    ,cs_b_oe_o             => spi_cs_b_oe_o
    ,io_o                  => spi_io_o
    ,io_i                  => spi_io_i
    ,io_oe_o               => spi_io_oe_o
    ,it_o                  => its(BEDLAM_IT_SPI)
    );

  -----------------------------------------------------------------------------
  -- I2C
  -----------------------------------------------------------------------------
  ins_i2c : sbi_I2C
    generic map
    (NAME                  => "I2C"
    ,PRESCALER_RATIO       => I2C_PRESCALER_RATIO
    ,DEPTH_CMD             => FIFO_DEPTH
    ,DEPTH_TX              => FIFO_DEPTH
    ,DEPTH_RX              => FIFO_DEPTH
    )
    port map
    (clk_i                 => clk_i
    ,arst_b_i              => arst_b_i
    ,sbi_ini_i             => target_inis(TARGET_I2C)
    ,sbi_tgt_o             => target_tgts(TARGET_I2C)
    ,scl_i                 => i2c_scl_i
    ,scl_o                 => i2c_scl_o
    ,scl_oe_o              => i2c_scl_oe_o
    ,sda_i                 => i2c_sda_i
    ,sda_o                 => i2c_sda_o
    ,sda_oe_o              => i2c_sda_oe_o
    ,it_o                  => its(BEDLAM_IT_I2C)
    );

  -----------------------------------------------------------------------------
  -- Timer
  -----------------------------------------------------------------------------
  ins_timer : sbi_timer
    generic map
    (NAME                  => "TIMER"
    )
    port map
    (clk_i                 => clk_i
    ,arst_b_i              => arst_b_i
    ,sbi_ini_i             => target_inis(TARGET_TIMER)
    ,sbi_tgt_o             => target_tgts(TARGET_TIMER)
    ,timer_disable_i       => '0'
    ,timer_clear_i         => '0'
    ,timer_cnt_o           => open
    ,it_o                  => its(BEDLAM_IT_TIMER)
    );

  -----------------------------------------------------------------------------
  -- PWM
  -----------------------------------------------------------------------------
  ins_pwm : sbi_PWM
    generic map
    (NAME                  => "PWM"
    )
    port map
    (clk_i                 => clk_i
    ,arst_b_i              => arst_b_i
    ,sbi_ini_i             => target_inis(TARGET_PWM)
    ,sbi_tgt_o             => target_tgts(TARGET_PWM)
    ,pwm_o                 => pwm_o
    );

  -----------------------------------------------------------------------------
  -- CRC-16 of Modbus
  -----------------------------------------------------------------------------
  ins_crc : sbi_crc
    generic map
    (NAME                  => "CRC"
    ,WIDTH_CRC             => 16
    ,WIDTH_DATA            => 8
    ,POLYNOM               => x"A001"
    ,SHIFT_LEFT            => false
    ,LSB_FIRST             => true
    )
    port map
    (clk_i                 => clk_i
    ,arst_b_i              => arst_b_i
    ,sbi_ini_i             => target_inis(TARGET_CRC)
    ,sbi_tgt_o             => target_tgts(TARGET_CRC)
    );

  -----------------------------------------------------------------------------
  -- Spinlock : the harts have no atomic instruction, a read takes a lock in
  -- one access. To share a peripheral between several harts
  -----------------------------------------------------------------------------
  ins_spinlock : sbi_spinlock
    generic map
    (NAME                  => "SPINLOCK"
    )
    port map
    (clk_i                 => clk_i
    ,arst_b_i              => arst_b_i
    ,sbi_ini_i             => target_inis(TARGET_SPINLOCK)
    ,sbi_tgt_o             => target_tgts(TARGET_SPINLOCK)
    );

  -----------------------------------------------------------------------------
  -- Interrupts : the compute clusters synchronize them on their clock, so they
  -- come from registers (no glitch)
  -----------------------------------------------------------------------------
  p_its : process (clk_i, arst_b_i) is
  begin
    if arst_b_i = '0'
    then
      its_o <= (its_o'range => '0');
    elsif rising_edge(clk_i)
    then
      its_o <= its;
    end if;
  end process p_its;

  -----------------------------------------------------------------------------
  -- Links : wires between the opposite faces. The clusters on each side are
  -- neighbors, as if this one was not there
  -----------------------------------------------------------------------------
  link_tx_ini_o(BEDLAM_SOUTH) <= link_rx_ini_i(BEDLAM_NORTH);
  link_tx_ini_o(BEDLAM_NORTH) <= link_rx_ini_i(BEDLAM_SOUTH);
  link_tx_ini_o(BEDLAM_EAST ) <= link_rx_ini_i(BEDLAM_WEST );
  link_tx_ini_o(BEDLAM_WEST ) <= link_rx_ini_i(BEDLAM_EAST );

  link_rx_tgt_o(BEDLAM_NORTH) <= link_tx_tgt_i(BEDLAM_SOUTH);
  link_rx_tgt_o(BEDLAM_SOUTH) <= link_tx_tgt_i(BEDLAM_NORTH);
  link_rx_tgt_o(BEDLAM_WEST ) <= link_tx_tgt_i(BEDLAM_EAST );
  link_rx_tgt_o(BEDLAM_EAST ) <= link_tx_tgt_i(BEDLAM_WEST );

end architecture rtl;
