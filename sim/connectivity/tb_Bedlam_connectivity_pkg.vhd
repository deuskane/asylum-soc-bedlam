-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_connectivity_pkg
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_connectivity_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Testbench of Bedlam_connectivity : pins, bus accesses, and the
--              table of the registers used by the scenarios map and reset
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
use     ieee.numeric_std.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library bitvis_vip_sbi;
use     bitvis_vip_sbi.sbi_bfm_pkg.all;

library asylum;
use     asylum.GPIO_irq_csr_pkg.all;
use     asylum.UART_csr_pkg.all;
use     asylum.SPI_csr_pkg.all;
use     asylum.I2C_csr_pkg.all;
use     asylum.timer_csr_pkg.all;
use     asylum.PWM_csr_pkg.all;
use     asylum.crc_csr_pkg.all;
use     asylum.Bedlam_pkg.all;

package tb_Bedlam_connectivity_pkg is

  constant C_TB_SCOPE    : string   := "TB_BEDLAM_CONNECTIVITY";

  -- Generics of the DUT
  constant C_CLOCK_FREQ  : positive := 50_000_000;
  constant C_CLK_PERIOD  : time     := 1 sec / C_CLOCK_FREQ;
  constant C_ICN_MIN     : time     := 13 ns;       -- Fastest clock of the bus
  constant C_ICN_MAX     : time     := 53 ns;       -- Slowest one
  constant C_RESET       : time     := 6*C_ICN_MAX; -- More than 5 cycles of the slowest clock
  constant C_BAUD_RATE   : positive := 1_000_000;
  constant C_BAUD_PERIOD : time     := 1 sec / C_BAUD_RATE;
  constant C_NB_GPIO     : positive := 3;
  constant C_FIFO_DEPTH  : positive := 4;

  subtype  byte_t is std_logic_vector(8-1 downto 0);
  subtype  its_t  is std_logic_vector(BEDLAM_CONNECTIVITY_NB_ITS-1 downto 0);

  -----------------------------------------------------------------------------
  -- Pins
  -----------------------------------------------------------------------------
  -- Driven by the scenarios
  type     pins_i_t is record
    gpio       : std_logic_vector(8*C_NB_GPIO-1 downto 0);
    uart_cts_b : std_logic;
  end record pins_i_t;

  constant C_PINS_I_INIT : pins_i_t := (gpio => (others => '0'), uart_cts_b => '0');

  -- Driven by the DUT
  type     pins_o_t is record
    gpio       : std_logic_vector(8*C_NB_GPIO-1 downto 0);
    gpio_oe    : std_logic_vector(8*C_NB_GPIO-1 downto 0);
    uart_tx    : std_logic;
    uart_rts_b : std_logic;
    spi_sclk   : std_logic;
    spi_cs_b   : std_logic_vector(4-1 downto 0);
    pwm        : std_logic;
  end record pins_o_t;

  -----------------------------------------------------------------------------
  -- Registers : a value that software reads back, and the value after a reset
  -----------------------------------------------------------------------------
  type     reg_t is record
    addr       : natural;
    value      : byte_t;
    init       : byte_t;
  end record reg_t;

  type     regs_t is array (natural range <>) of reg_t;

  -- Every value is different from the ones of the registers that have the same
  -- offset in another peripheral
  constant C_REGS        : regs_t :=
    ((BEDLAM_GPIO_OFFSET + 0 + to_integer(GPIO_IRQ_IMR),           x"11", x"00")
    ,(BEDLAM_GPIO_OFFSET + 0 + to_integer(GPIO_IRQ_DATA_OE),       x"13", x"00")
    ,(BEDLAM_GPIO_OFFSET + 4 + to_integer(GPIO_IRQ_IMR),           x"25", x"00")
    ,(BEDLAM_GPIO_OFFSET + 4 + to_integer(GPIO_IRQ_DATA_OE),       x"27", x"00")
    ,(BEDLAM_GPIO_OFFSET + 8 + to_integer(GPIO_IRQ_IMR),           x"39", x"00")
    ,(BEDLAM_GPIO_OFFSET + 8 + to_integer(GPIO_IRQ_DATA_OE),       x"3B", x"00")
    ,(BEDLAM_UART_OFFSET + to_integer(UART_IMR),                   x"41", x"00")
    ,(BEDLAM_UART_OFFSET + to_integer(UART_BAUD_TICK_CNT_MAX_LSB), x"46", byte_t(to_unsigned((C_CLOCK_FREQ/C_BAUD_RATE-1) mod 256, 8)))
    ,(BEDLAM_UART_OFFSET + to_integer(UART_BAUD_TICK_CNT_MAX_MSB), x"47", byte_t(to_unsigned((C_CLOCK_FREQ/C_BAUD_RATE-1)  /  256, 8)))
    ,(BEDLAM_SPI_OFFSET + to_integer(SPI_IMR),                     x"12", x"00")
    ,(BEDLAM_SPI_OFFSET + to_integer(SPI_CFG),                     x"30", x"00") -- cfg : cs = 3, disabled
    ,(BEDLAM_SPI_OFFSET + to_integer(SPI_PRESCALER),               x"55", x"00")
    ,(BEDLAM_I2C_OFFSET + to_integer(I2C_IMR),                     x"21", x"00")
    ,(BEDLAM_I2C_OFFSET + to_integer(I2C_CFG),                     x"62", x"00") -- cfg : slave_addr = 0x31, disabled
    ,(BEDLAM_I2C_OFFSET + to_integer(I2C_PRESCALER),               x"63", byte_t(to_unsigned(C_CLOCK_FREQ/400_000-1, 8))) -- 100 kHz
    ,(BEDLAM_TIMER_OFFSET + to_integer(TIMER_IMR),                 x"01", x"00")
    ,(BEDLAM_TIMER_OFFSET + to_integer(TIMER_TIMER_BYTE0),         x"74", x"00")
    ,(BEDLAM_TIMER_OFFSET + to_integer(TIMER_TIMER_BYTE1),         x"75", x"00")
    ,(BEDLAM_TIMER_OFFSET + to_integer(TIMER_TIMER_BYTE2),         x"76", x"00")
    ,(BEDLAM_TIMER_OFFSET + to_integer(TIMER_TIMER_BYTE3),         x"77", x"00")
    ,(BEDLAM_PWM_OFFSET + to_integer(PWM_PRESCALER),               x"81", x"C2")
    ,(BEDLAM_PWM_OFFSET + to_integer(PWM_PERIOD),                  x"82", x"FF")
    ,(BEDLAM_PWM_OFFSET + to_integer(PWM_DUTY),                    x"83", x"00")
    ,(BEDLAM_CRC_OFFSET + to_integer(CRC_CRC0),                    x"92", x"00")
    ,(BEDLAM_CRC_OFFSET + to_integer(CRC_CRC1),                    x"93", x"00")
    );

  -- Only the offset is decoded : the other bits are 1 for the registers, 0 for
  -- the addresses without peripheral
  constant C_CLUSTER_BA  : bedlam_addr_t := x"FF800000";

  -- Addresses without peripheral. The last ones are registers if the high bits
  -- of the address are not decoded
  type     bedlam_addrs_t is array (natural range <>) of bedlam_addr_t;
  constant C_UNMAPPED    : bedlam_addrs_t :=
    (x"0000000D", x"00000019", x"00000029", x"00000039", x"00000049", x"00000054", x"00000064", x"00000072"
    ,x"00000080", x"00000091", x"00000111", x"00001025", x"00020033", x"00100052", x"00400001");

  -----------------------------------------------------------------------------
  -- Helpers. clk : clock of the bus
  -----------------------------------------------------------------------------
  procedure do_reset
    (signal   clk      : in    std_logic
    ;signal   arst_b   : out   std_logic
    );

  procedure wr
    (constant addr     : in    natural
    ;constant data     : in    byte_t
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    );

  procedure rd
    (constant addr     : in    natural
    ;variable data     : out   byte_t
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    );

  procedure chk
    (constant addr     : in    natural
    ;constant data     : in    byte_t
    ;constant msg      : in    string
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    );

  -- Same accesses at an address of 32 bits
  procedure wr
    (constant addr     : in    bedlam_addr_t
    ;constant data     : in    byte_t
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    );

  procedure chk
    (constant addr     : in    bedlam_addr_t
    ;constant data     : in    byte_t
    ;constant msg      : in    string
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    );

  -- Wait for the interrupt line, then check that it is the only one
  procedure wait_it
    (constant it       : in    natural
    ;constant timeout  : in    time
    ;signal   its      : in    its_t
    );

  procedure chk_no_it
    (constant msg      : in    string
    ;signal   its      : in    its_t
    );

end package tb_Bedlam_connectivity_pkg;

package body tb_Bedlam_connectivity_pkg is

  -- One wait state for the arbitration of the ICN, one for the slowest register
  -- (data of the CRC), and the crossings of the clocks of this access and of the
  -- end of the previous one, 8 cycles of each clock. More is a FIFO access that
  -- waits : an error here, it stops the bus
  function sbi_config return t_sbi_bfm_config is
    variable config    : t_sbi_bfm_config := C_SBI_BFM_CONFIG_DEFAULT;
  begin
    config.max_wait_cycles          := (10*C_CLK_PERIOD + 8*C_ICN_MIN) / C_ICN_MIN;
    config.max_wait_cycles_severity := error;
    return config;
  end function sbi_config;

  constant C_SBI_CONFIG : t_sbi_bfm_config := sbi_config;

  function to_addr(addr : natural) return bedlam_addr_t is
  begin
    return C_CLUSTER_BA or bedlam_addr_t(to_unsigned(addr, BEDLAM_ADDR_WIDTH));
  end function to_addr;

  procedure do_reset
    (signal   clk      : in    std_logic
    ;signal   arst_b   : out   std_logic
    ) is
  begin
    arst_b <= '0';
    wait for C_RESET;
    wait until falling_edge(clk);
    arst_b <= '1';
    wait until rising_edge(clk);
  end procedure do_reset;

  procedure wr
    (constant addr     : in    bedlam_addr_t
    ;constant data     : in    byte_t
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
  begin
    sbi_write(unsigned(addr), data, "write", clk, sbi_if, C_TB_SCOPE, shared_msg_id_panel, C_SBI_CONFIG);
  end procedure wr;

  procedure chk
    (constant addr     : in    bedlam_addr_t
    ;constant data     : in    byte_t
    ;constant msg      : in    string
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
  begin
    sbi_check(unsigned(addr), data, msg, clk, sbi_if, error, C_TB_SCOPE, shared_msg_id_panel, C_SBI_CONFIG);
  end procedure chk;

  procedure wr
    (constant addr     : in    natural
    ;constant data     : in    byte_t
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
  begin
    wr(to_addr(addr), data, clk, sbi_if);
  end procedure wr;

  procedure rd
    (constant addr     : in    natural
    ;variable data     : out   byte_t
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
  begin
    sbi_read(unsigned(to_addr(addr)), data, "read", clk, sbi_if, C_TB_SCOPE, shared_msg_id_panel, C_SBI_CONFIG);
  end procedure rd;

  procedure chk
    (constant addr     : in    natural
    ;constant data     : in    byte_t
    ;constant msg      : in    string
    ;signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
  begin
    chk(to_addr(addr), data, msg, clk, sbi_if);
  end procedure chk;

  procedure wait_it
    (constant it       : in    natural
    ;constant timeout  : in    time
    ;signal   its      : in    its_t
    ) is
    variable exp       : its_t := (others => '0');
  begin
    exp(it) := '1';
    if its(it) /= '1'
    then
      wait until its(it) = '1' for timeout;
    end if;
    check_value(its, exp, error, "Interrupt line " & to_string(it) & " only", C_TB_SCOPE);
  end procedure wait_it;

  procedure chk_no_it
    (constant msg      : in    string
    ;signal   its      : in    its_t
    ) is
  begin
    check_value(its, its_t'(others => '0'), error, "No interrupt : " & msg, C_TB_SCOPE);
  end procedure chk_no_it;

end package body tb_Bedlam_connectivity_pkg;
