-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_connectivity_tests_pkg
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_connectivity_tests_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Scenarios of tb_Bedlam_connectivity. The peripherals are tested
--              in their own repositories : here, one scenario per peripheral
--              checks its address, its pins, its generics and its interrupt line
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

library bitvis_vip_i2c;
use     bitvis_vip_i2c.i2c_bfm_pkg.all;

library asylum;
use     asylum.GPIO_irq_csr_pkg.all;
use     asylum.UART_csr_pkg.all;
use     asylum.SPI_csr_pkg.all;
use     asylum.I2C_csr_pkg.all;
use     asylum.timer_csr_pkg.all;
use     asylum.PWM_csr_pkg.all;
use     asylum.crc_csr_pkg.all;
use     asylum.spinlock_csr_pkg.all;
use     asylum.Bedlam_pkg.all;

library work;
use     work.tb_Bedlam_connectivity_pkg.all;

package tb_Bedlam_connectivity_tests_pkg is

  constant C_TESTS : string := "map,reset,gpio,uart,spi,i2c,timer,pwm,crc,spinlock,link";

  -- Run the scenario name
  procedure run_test
    (constant name     : in    string
    ;signal   clk      : in    std_logic
    ;signal   arst_b   : out   std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   pins_i   : out   pins_i_t
    ;signal   pins_o   : in    pins_o_t
    ;signal   i2c_if   : inout t_i2c_if
    ;signal   link_tx_ini : in  bedlam_link_inis_t
    ;signal   link_tx_tgt : out bedlam_link_tgts_t
    ;signal   link_rx_ini : out bedlam_link_inis_t
    ;signal   link_rx_tgt : in  bedlam_link_tgts_t
    );

end package tb_Bedlam_connectivity_tests_pkg;

package body tb_Bedlam_connectivity_tests_pkg is

  function to_byte(value : natural) return byte_t is
  begin
    return byte_t(to_unsigned(value, 8));
  end function to_byte;

  -----------------------------------------------------------------------------
  -- map : every register keeps its own value, the other addresses read 0 and
  -- their writes change nothing
  -----------------------------------------------------------------------------
  procedure test_map
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
  begin
    for i in C_REGS'range loop
      wr (C_REGS(i).addr, C_REGS(i).value, clk, sbi_if);
    end loop;
    for i in C_UNMAPPED'range loop
      wr (C_UNMAPPED(i), x"FF", clk, sbi_if);
      chk(C_UNMAPPED(i), x"00", "Address without peripheral", clk, sbi_if);
    end loop;
    for i in C_REGS'range loop
      chk(C_REGS(i).addr, C_REGS(i).value, "Register", clk, sbi_if);
    end loop;
  end procedure test_map;

  -----------------------------------------------------------------------------
  -- reset : every peripheral goes back to its reset values
  -----------------------------------------------------------------------------
  procedure test_reset
    (signal   clk      : in    std_logic
    ;signal   arst_b   : out   std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   pins_o   : in    pins_o_t
    ) is
    constant C_LOCK0   : natural := BEDLAM_SPINLOCK_OFFSET + to_integer(SPINLOCK_LOCK0);
    variable data      : byte_t;
  begin
    for i in C_REGS'range loop
      wr (C_REGS(i).addr, C_REGS(i).value, clk, sbi_if);
    end loop;
    rd (C_LOCK0, data, clk, sbi_if); -- Takes the lock 0

    do_reset(clk, arst_b);

    chk_no_it("after a reset", its);
    check_value(pins_o.gpio_oe , (pins_o.gpio_oe'range => '0'), error, "GPIO : inputs after a reset", C_TB_SCOPE);
    check_value(pins_o.uart_tx , '1'   , error, "UART : TX idle after a reset", C_TB_SCOPE);
    check_value(pins_o.spi_cs_b, x"F"  , error, "SPI : no slave selected after a reset", C_TB_SCOPE);
    check_value(pins_o.pwm     , '0'   , error, "PWM : low after a reset", C_TB_SCOPE);
    for i in C_REGS'range loop
      chk(C_REGS(i).addr, C_REGS(i).init, "Reset value", clk, sbi_if);
    end loop;
    chk(C_LOCK0, x"00", "Spinlock : free after a reset", clk, sbi_if);
  end procedure test_reset;

  -----------------------------------------------------------------------------
  -- gpio : pins of each bank, the line of the banks
  -----------------------------------------------------------------------------
  procedure test_gpio
    (signal   clk      : in    std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   pins_i   : out   pins_i_t
    ;signal   pins_o   : in    pins_o_t
    ) is
    constant C_IN      : std_logic_vector(8*C_NB_GPIO-1 downto 0) := x"C35A3C";
    variable pins      : std_logic_vector(8*C_NB_GPIO-1 downto 0) := C_IN;

    function addr(bank : natural; reg : unsigned) return natural is
    begin
      return BEDLAM_GPIO_OFFSET + 4*bank + to_integer(reg);
    end function addr;
  begin
    -- Inputs
    pins_i.gpio <= C_IN;
    wait for 5*C_CLK_PERIOD;
    for b in 0 to C_NB_GPIO-1 loop
      chk(addr(b, GPIO_IRQ_DATA), C_IN(8*b+7 downto 8*b), "GPIO : inputs of bank " & to_string(b), clk, sbi_if);
      wr (addr(b, GPIO_IRQ_ISR), x"FF", clk, sbi_if);
    end loop;

    -- Edges on the pin b of bank b : rising or falling, then the other one
    for b in 0 to C_NB_GPIO-1 loop
      wr (addr(b, GPIO_IRQ_IMR), x"FF", clk, sbi_if);
      chk_no_it("no edge on bank " & to_string(b), its);
      for i in 1 to 2 loop
        pins(8*b+b) := not pins(8*b+b);
        pins_i.gpio <= pins;
        wait_it(BEDLAM_IT_GPIO, 10*C_CLK_PERIOD, its);
        chk(addr(b, GPIO_IRQ_ISR), to_byte(2**b), "GPIO : isr of bank " & to_string(b), clk, sbi_if);
        wr (addr(b, GPIO_IRQ_ISR), to_byte(2**b), clk, sbi_if);
        chk_no_it("edge acknowledged", its);
      end loop;
      wr (addr(b, GPIO_IRQ_IMR), x"00", clk, sbi_if);
    end loop;

    -- Outputs
    for b in 0 to C_NB_GPIO-1 loop
      wr (addr(b, GPIO_IRQ_DATA)   , to_byte(16#A1# + b), clk, sbi_if);
      wr (addr(b, GPIO_IRQ_DATA_OE), to_byte(16#F0# + b), clk, sbi_if);
    end loop;
    check_value(pins_o.gpio   , x"A3A2A1", error, "GPIO : outputs", C_TB_SCOPE);
    check_value(pins_o.gpio_oe, x"F2F1F0", error, "GPIO : output enables", C_TB_SCOPE);
  end procedure test_gpio;

  -----------------------------------------------------------------------------
  -- uart : bytes through the cable, baud rate of the generics, CTS# and RTS#
  -----------------------------------------------------------------------------
  procedure test_uart
    (signal   clk      : in    std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   pins_i   : out   pins_i_t
    ;signal   pins_o   : in    pins_o_t
    ) is
    constant C_ISR     : natural := BEDLAM_UART_OFFSET + to_integer(UART_ISR);
    constant C_IMR     : natural := BEDLAM_UART_OFFSET + to_integer(UART_IMR);
    constant C_DATA    : natural := BEDLAM_UART_OFFSET + to_integer(UART_DATA);
    constant C_CTRL_TX : natural := BEDLAM_UART_OFFSET + to_integer(UART_CTRL_TX);
    constant C_CTRL_RX : natural := BEDLAM_UART_OFFSET + to_integer(UART_CTRL_RX);
    constant C_RX      : byte_t  := x"04"; -- isr, imr : RX FIFO not empty
    constant C_FRAME   : time    := 10*C_BAUD_PERIOD;
    variable start     : time;
  begin
    wr (C_CTRL_TX, x"11", clk, sbi_if); -- TX enabled, CTS# used
    wr (C_CTRL_RX, x"11", clk, sbi_if); -- RX enabled, RTS# used
    wr (C_ISR    , x"FF", clk, sbi_if);
    wr (C_IMR    , C_RX , clk, sbi_if);

    -- CTS# = 1 : the byte waits
    pins_i.uart_cts_b <= '1';
    wait for 5*C_CLK_PERIOD;
    wr (C_DATA   , x"5A", clk, sbi_if);
    wait for 2*C_FRAME;
    check_stable(pins_o.uart_tx, 2*C_FRAME, error, "UART : TX idle while CTS# = 1", C_TB_SCOPE);
    chk_no_it("UART stopped by CTS#", its);

    -- CTS# = 0 : start bit and bit 0 at 0, bit 1 at 1
    pins_i.uart_cts_b <= '0';
    wait until pins_o.uart_tx = '0' for C_FRAME;
    start := now;
    wait until pins_o.uart_tx = '1' for C_FRAME;
    check_value(now - start, 2*C_BAUD_PERIOD, error, "UART : two bits at the baud rate of the generics", C_TB_SCOPE);

    wait_it(BEDLAM_IT_UART, C_FRAME, its);
    chk(C_DATA   , x"5A", "UART : byte received", clk, sbi_if);
    wr (C_ISR    , C_RX , clk, sbi_if);
    chk_no_it("UART acknowledged", its);
    wr (C_IMR    , x"00", clk, sbi_if);

    -- RTS# = 1 when FIFO_DEPTH - 2 bytes wait
    for i in 1 to C_FIFO_DEPTH-2 loop
      check_value(pins_o.uart_rts_b, '0', error, "UART : RTS#, room in the RX FIFO", C_TB_SCOPE);
      wr (C_DATA , to_byte(16#C0# + i), clk, sbi_if);
      wait for C_FRAME + 2*C_BAUD_PERIOD;
    end loop;
    check_value(pins_o.uart_rts_b, '1', error, "UART : RTS#, RX FIFO almost full", C_TB_SCOPE);
    for i in 1 to C_FIFO_DEPTH-2 loop
      chk(C_DATA , to_byte(16#C0# + i), "UART : bytes of the RX FIFO", clk, sbi_if);
    end loop;
    wait for 2*C_CLK_PERIOD;
    check_value(pins_o.uart_rts_b, '0', error, "UART : RTS#, RX FIFO empty", C_TB_SCOPE);
  end procedure test_uart;

  -----------------------------------------------------------------------------
  -- spi : a byte exchanged with each slave
  -----------------------------------------------------------------------------
  procedure test_spi
    (signal   clk      : in    std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   pins_o   : in    pins_o_t
    ) is
    constant C_ISR       : natural := BEDLAM_SPI_OFFSET + to_integer(SPI_ISR);
    constant C_IMR       : natural := BEDLAM_SPI_OFFSET + to_integer(SPI_IMR);
    constant C_DATA      : natural := BEDLAM_SPI_OFFSET + to_integer(SPI_DATA);
    constant C_CMD       : natural := BEDLAM_SPI_OFFSET + to_integer(SPI_CMD);
    constant C_CFG       : natural := BEDLAM_SPI_OFFSET + to_integer(SPI_CFG);
    constant C_PRESCALER : natural := BEDLAM_SPI_OFFSET + to_integer(SPI_PRESCALER);
    constant C_DONE      : byte_t  := x"10"; -- isr, imr : end of the transaction
    variable cs_b        : std_logic_vector(4-1 downto 0);
    variable data        : byte_t;
  begin
    wr (C_PRESCALER, x"0F", clk, sbi_if); -- SCLK : 32 clock cycles, more than an access
    wr (C_IMR      , C_DONE, clk, sbi_if);

    for s in 0 to 3 loop
      cs_b    := (others => '1');
      cs_b(s) := '0';
      data    := to_byte(16#A4# + s);
      wr (C_CFG    , to_byte(16*s + 1), clk, sbi_if); -- Enabled, mode 0, slave s
      wr (C_ISR    , x"1F", clk, sbi_if);
      check_value(pins_o.spi_cs_b, x"F", error, "SPI : no slave selected", C_TB_SCOPE);
      chk_no_it("SPI idle", its);

      wr (C_DATA   , data , clk, sbi_if);
      wr (C_CMD    , x"70", clk, sbi_if); -- Send and receive 1 byte, then release CS#
      for i in 1 to 8 loop
        wait until rising_edge(pins_o.spi_sclk) for 128*C_CLK_PERIOD;
        check_value(pins_o.spi_sclk'event, error, "SPI : SCLK edge " & to_string(i), C_TB_SCOPE);
        check_value(pins_o.spi_cs_b, cs_b, error, "SPI : slave " & to_string(s) & " selected", C_TB_SCOPE);
      end loop;

      wait_it(BEDLAM_IT_SPI, 128*C_CLK_PERIOD, its);
      check_value(pins_o.spi_cs_b, x"F", error, "SPI : slave released", C_TB_SCOPE);
      chk(C_DATA   , not data, "SPI : answer of slave " & to_string(s), clk, sbi_if);
      wr (C_ISR    , C_DONE, clk, sbi_if);
      chk_no_it("SPI acknowledged", its);
    end loop;
  end procedure test_spi;

  -----------------------------------------------------------------------------
  -- i2c : the master writes two bytes to the slave of the BFM, then reads two
  -- bytes, with the reset value of the prescaler (100 kHz)
  -----------------------------------------------------------------------------
  procedure test_i2c
    (signal   clk      : in    std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   i2c_if   : inout t_i2c_if
    ) is
    constant C_ISR     : natural := BEDLAM_I2C_OFFSET + to_integer(I2C_ISR);
    constant C_IMR     : natural := BEDLAM_I2C_OFFSET + to_integer(I2C_IMR);
    constant C_DATA    : natural := BEDLAM_I2C_OFFSET + to_integer(I2C_DATA);
    constant C_CMD     : natural := BEDLAM_I2C_OFFSET + to_integer(I2C_CMD); -- write : command, read : status
    constant C_CFG     : natural := BEDLAM_I2C_OFFSET + to_integer(I2C_CFG);
    constant C_DONE    : byte_t  := x"10"; -- isr, imr : end of the commands
    constant C_SLAVE   : natural := 16#50#;
    constant C_BIT     : time    := 10 us;
    constant C_TO_BFM  : t_byte_array := (x"A5", x"5A");
    constant C_TO_DUT  : t_byte_array := (x"3C", x"C3");
    variable config    : t_i2c_bfm_config := C_I2C_BFM_CONFIG_DEFAULT;
    variable start     : time;
  begin
    config.i2c_bit_time                    := C_BIT;
    config.master_sda_to_scl               := C_BIT;
    config.master_scl_to_sda               := C_BIT;
    config.master_stop_condition_hold_time := C_BIT;
    config.max_wait_scl_change             := 10*C_BIT;
    config.max_wait_sda_change             := 10*C_BIT;
    config.max_wait_scl_change_severity    := error;
    config.max_wait_sda_change_severity    := error;
    config.acknowledge_severity            := error;
    config.slave_mode_address              := to_unsigned(C_SLAVE, 10);
    config.slave_mode_address_severity     := error;
    config.slave_rw_bit_severity           := error;

    wr (C_CFG , x"01", clk, sbi_if); -- Enabled, no slave address
    wr (C_ISR , C_DONE, clk, sbi_if);
    wr (C_IMR , C_DONE, clk, sbi_if);
    chk_no_it("I2C idle", its);

    -- The bytes before the commands : the START waits for the first command
    wr (C_DATA, to_byte(2*C_SLAVE), clk, sbi_if);
    wr (C_DATA, C_TO_BFM(0), clk, sbi_if);
    wr (C_DATA, C_TO_BFM(1), clk, sbi_if);
    start := now;
    wr (C_CMD , x"05", clk, sbi_if); -- START, write
    wr (C_CMD , x"04", clk, sbi_if); -- write
    wr (C_CMD , x"06", clk, sbi_if); -- write, STOP
    i2c_slave_check(C_TO_BFM, "I2C : bytes written", i2c_if, C_WRITE_BIT, error, C_TB_SCOPE, shared_msg_id_panel, config);
    check_value_in_range(now - start, 27*C_BIT, 31*C_BIT, error, "I2C : 3 bytes of 9 bits at 100 kHz", C_TB_SCOPE);
    wait_it(BEDLAM_IT_I2C, C_BIT, its);
    wr (C_ISR , C_DONE, clk, sbi_if);
    chk_no_it("I2C acknowledged", its);
    wait for C_BIT; -- Bus free
    chk(C_CMD , x"20", "I2C : idle, acknowledged, nothing received", clk, sbi_if);

    wr (C_DATA, to_byte(2*C_SLAVE+1), clk, sbi_if);
    wr (C_CMD , x"05", clk, sbi_if); -- START, write
    wr (C_CMD , x"08", clk, sbi_if); -- read, ACK
    wr (C_CMD , x"0E", clk, sbi_if); -- read, NACK, STOP
    i2c_slave_transmit(C_TO_DUT, "I2C : bytes read", i2c_if, C_TB_SCOPE, shared_msg_id_panel, config);
    wait_it(BEDLAM_IT_I2C, C_BIT, its);
    chk(C_DATA, C_TO_DUT(0), "I2C : first byte read" , clk, sbi_if);
    chk(C_DATA, C_TO_DUT(1), "I2C : second byte read", clk, sbi_if);
  end procedure test_i2c;

  -----------------------------------------------------------------------------
  -- timer : period between two interrupts
  -----------------------------------------------------------------------------
  procedure test_timer
    (signal   clk      : in    std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ) is
    constant C_ISR     : natural  := BEDLAM_TIMER_OFFSET + to_integer(TIMER_ISR);
    constant C_IMR     : natural  := BEDLAM_TIMER_OFFSET + to_integer(TIMER_IMR);
    constant C_CONTROL : natural  := BEDLAM_TIMER_OFFSET + to_integer(TIMER_CONTROL);
    constant C_BYTE0   : natural  := BEDLAM_TIMER_OFFSET + to_integer(TIMER_TIMER_BYTE0);
    constant C_BYTE1   : natural  := BEDLAM_TIMER_OFFSET + to_integer(TIMER_TIMER_BYTE1);
    constant C_BYTE3   : natural  := BEDLAM_TIMER_OFFSET + to_integer(TIMER_TIMER_BYTE3);
    constant C_PERIOD  : positive := 300;
    variable start     : time;
  begin
    wr (C_BYTE0  , to_byte((C_PERIOD-1) mod 256), clk, sbi_if);
    wr (C_BYTE1  , to_byte((C_PERIOD-1)  /  256), clk, sbi_if);
    wr (C_BYTE3  , x"00", clk, sbi_if); -- last : loads the 4 bytes
    wr (C_IMR    , x"01", clk, sbi_if);
    chk_no_it("timer stopped", its);
    wr (C_CONTROL, x"06", clk, sbi_if); -- enable, autostart

    wait_it(BEDLAM_IT_TIMER, 2*C_PERIOD*C_CLK_PERIOD, its);
    start := now;
    wr (C_ISR    , x"01", clk, sbi_if);
    chk_no_it("timer acknowledged", its);
    wait_it(BEDLAM_IT_TIMER, 2*C_PERIOD*C_CLK_PERIOD, its);
    check_value(now - start, C_PERIOD*C_CLK_PERIOD, error, "Timer : period", C_TB_SCOPE);
  end procedure test_timer;

  -----------------------------------------------------------------------------
  -- pwm : period and high time of the pin
  -----------------------------------------------------------------------------
  procedure test_pwm
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   pins_o   : in    pins_o_t
    ) is
    constant C_CFG       : natural := BEDLAM_PWM_OFFSET + to_integer(PWM_CFG);
    constant C_PRESCALER : natural := BEDLAM_PWM_OFFSET + to_integer(PWM_PRESCALER);
    constant C_PERIOD    : natural := BEDLAM_PWM_OFFSET + to_integer(PWM_PERIOD);
    constant C_DUTY      : natural := BEDLAM_PWM_OFFSET + to_integer(PWM_DUTY);
    constant C_TICK    : time := 2*C_CLK_PERIOD;
    variable start     : time;
  begin
    wr (C_PRESCALER, x"01", clk, sbi_if); -- prescaler : tick of 2 clock cycles
    wr (C_PERIOD, x"09", clk, sbi_if); -- period    : 10 ticks
    wr (C_DUTY, x"03", clk, sbi_if); -- duty      :  3 ticks
    check_value(pins_o.pwm, '0', error, "PWM : low while disabled", C_TB_SCOPE);
    wr (C_CFG, x"01", clk, sbi_if); -- enable

    wait until falling_edge(pins_o.pwm) for 20*C_TICK;
    wait until rising_edge (pins_o.pwm) for 20*C_TICK;
    start := now;
    wait until falling_edge(pins_o.pwm) for 20*C_TICK;
    check_value(now - start,  3*C_TICK, error, "PWM : high time", C_TB_SCOPE);
    wait until rising_edge (pins_o.pwm) for 20*C_TICK;
    check_value(now - start, 10*C_TICK, error, "PWM : period", C_TB_SCOPE);
  end procedure test_pwm;

  -----------------------------------------------------------------------------
  -- crc : CRC-16 of Modbus of "123456789"
  -----------------------------------------------------------------------------
  procedure test_crc
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
    constant C_DATA : natural := BEDLAM_CRC_OFFSET + to_integer(CRC_DATA0);
    constant C_CRC0 : natural := BEDLAM_CRC_OFFSET + to_integer(CRC_CRC0);
    constant C_CRC1 : natural := BEDLAM_CRC_OFFSET + to_integer(CRC_CRC1);
  begin
    wr (C_CRC0, x"FF", clk, sbi_if);
    wr (C_CRC1, x"FF", clk, sbi_if);
    for c in character'pos('1') to character'pos('9') loop
      wr (C_DATA, to_byte(c), clk, sbi_if);
    end loop;
    chk(C_CRC0, x"37", "CRC : low byte" , clk, sbi_if);
    chk(C_CRC1, x"4B", "CRC : high byte", clk, sbi_if);
  end procedure test_crc;

  -----------------------------------------------------------------------------
  -- spinlock : the read that takes a lock is the only one that reads 0
  -----------------------------------------------------------------------------
  procedure test_spinlock
    (signal   clk      : in    std_logic
    ;signal   sbi_if   : inout t_sbi_if
    ) is
    constant C_LOCK0 : natural := BEDLAM_SPINLOCK_OFFSET + to_integer(SPINLOCK_LOCK0);
    constant C_LOCK1 : natural := BEDLAM_SPINLOCK_OFFSET + to_integer(SPINLOCK_LOCK1);
  begin
    chk(C_LOCK0, x"00", "Spinlock : lock 0 taken"        , clk, sbi_if);
    chk(C_LOCK0, x"FF", "Spinlock : lock 0 already taken", clk, sbi_if);
    chk(C_LOCK1, x"00", "Spinlock : lock 1 taken"        , clk, sbi_if);
    wr (C_LOCK0, x"00", clk, sbi_if);
    chk(C_LOCK1, x"FF", "Spinlock : lock 1 still taken"  , clk, sbi_if);
    chk(C_LOCK0, x"00", "Spinlock : lock 0 taken again"  , clk, sbi_if);
  end procedure test_spinlock;

  -----------------------------------------------------------------------------
  -- link : each face goes through to the opposite one, and only to it
  -----------------------------------------------------------------------------
  procedure test_link
    (signal   link_tx_ini : in  bedlam_link_inis_t
    ;signal   link_tx_tgt : out bedlam_link_tgts_t
    ;signal   link_rx_ini : out bedlam_link_inis_t
    ;signal   link_rx_tgt : in  bedlam_link_tgts_t
    ) is
    type     faces_t is array (0 to BEDLAM_NB_FACE-1) of natural;
    variable opposite     : faces_t;
  begin
    opposite(BEDLAM_NORTH) := BEDLAM_SOUTH;
    opposite(BEDLAM_SOUTH) := BEDLAM_NORTH;
    opposite(BEDLAM_WEST ) := BEDLAM_EAST;
    opposite(BEDLAM_EAST ) := BEDLAM_WEST;

    for f in link_rx_ini'range loop
      link_rx_ini(f).tdata <= to_byte(16#C0# + f);
    end loop;

    -- One sender, then one receiver
    for f in link_rx_ini'range loop
      link_rx_ini(f).tvalid <= '1';
      wait for C_CLK_PERIOD;
      for o in link_tx_ini'range loop
        check_value(link_tx_ini(o).tdata, to_byte(16#C0# + opposite(o)), error, "Link : tdata on face " & to_string(o), C_TB_SCOPE);
        check_value(link_tx_ini(o).tvalid = '1', o = opposite(f), error, "Link : tvalid on face " & to_string(o) & ", sender on face " & to_string(f), C_TB_SCOPE);
      end loop;
      link_rx_ini(f).tvalid <= '0';

      link_tx_tgt(f).tready <= '1';
      wait for C_CLK_PERIOD;
      for o in link_rx_tgt'range loop
        check_value(link_rx_tgt(o).tready = '1', o = opposite(f), error, "Link : tready on face " & to_string(o) & ", receiver on face " & to_string(f), C_TB_SCOPE);
      end loop;
      link_tx_tgt(f).tready <= '0';
    end loop;
  end procedure test_link;

  -----------------------------------------------------------------------------
  procedure run_test
    (constant name     : in    string
    ;signal   clk      : in    std_logic
    ;signal   arst_b   : out   std_logic
    ;signal   its      : in    its_t
    ;signal   sbi_if   : inout t_sbi_if
    ;signal   pins_i   : out   pins_i_t
    ;signal   pins_o   : in    pins_o_t
    ;signal   i2c_if   : inout t_i2c_if
    ;signal   link_tx_ini : in  bedlam_link_inis_t
    ;signal   link_tx_tgt : out bedlam_link_tgts_t
    ;signal   link_rx_ini : out bedlam_link_inis_t
    ;signal   link_rx_tgt : in  bedlam_link_tgts_t
    ) is
  begin
    if    name = "map"      then test_map     (clk,              sbi_if);
    elsif name = "reset"    then test_reset   (clk, arst_b, its, sbi_if,         pins_o);
    elsif name = "gpio"     then test_gpio    (clk, its,         sbi_if, pins_i, pins_o);
    elsif name = "uart"     then test_uart    (clk, its,         sbi_if, pins_i, pins_o);
    elsif name = "spi"      then test_spi     (clk, its,         sbi_if,         pins_o);
    elsif name = "i2c"      then test_i2c     (clk, its,         sbi_if, i2c_if);
    elsif name = "timer"    then test_timer   (clk, its,         sbi_if);
    elsif name = "pwm"      then test_pwm     (clk,              sbi_if,         pins_o);
    elsif name = "crc"      then test_crc     (clk,              sbi_if);
    elsif name = "spinlock" then test_spinlock(clk,              sbi_if);
    elsif name = "link"     then test_link    (link_tx_ini, link_tx_tgt, link_rx_ini, link_rx_tgt);
    else
      alert(TB_FAILURE, "Unknown scenario " & name & " (" & C_TESTS & ")", C_TB_SCOPE);
    end if;
  end procedure run_test;

end package body tb_Bedlam_connectivity_tests_pkg;
