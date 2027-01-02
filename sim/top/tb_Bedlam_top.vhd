-------------------------------------------------------------------------------
-- Title      : Testbench of Bedlam_top
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_top.vhd
-- Author     : mrosiere
-------------------------------------------------------------------------------
-- Description: The harts run a program of esw, the testbench is what is around
--              the chip : it sees only the pins. One scenario per simulation
--              (TEST), the programs are esw/demo/hello.c and
--              esw/test/test_top_<TEST>.c.
--              The GPIO bank 2 gives the verdict of the harts
--              (esw/include/test_top.h).
--              The three clocks have no relation
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-02  1.1      mrosiere Scenarios isa and cycles
-- 2027-01-02  1.2      mrosiere Three clocks
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library bitvis_vip_uart;
use     bitvis_vip_uart.uart_bfm_pkg.all;

library bitvis_vip_i2c;
use     bitvis_vip_i2c.i2c_bfm_pkg.all;

library asylum_uvvm;
use     asylum_uvvm.jtag_bfm_pkg.all;

library asylum;
use     asylum.WardRV_debug_pkg.all;
use     asylum.Bedlam_pkg.all;
use     asylum.GPIO_irq_csr_pkg.all;

library work;
use     work.tb_Bedlam_dmi_pkg.all;
use     work.tb_Bedlam_cycles_pkg.all;

entity tb_Bedlam_top is
  generic
    (TEST             : string   := "hello"
    ;NB_HART          : positive := 2       -- Harts of the DUT, also NB_HART of the program
    ;COMPUTE_PERIOD   : positive := 17      -- Period in ns of each clock
    ;ICN_PERIOD       : positive := 13
    ;CONNECTIVITY_PERIOD : positive := 25
    ;DEBUG_ENABLE     : boolean  := false
    ;RV32E            : boolean  := false  -- Options of the harts, and -march of the program
    ;ZMMUL            : boolean  := false
    ;M                : boolean  := false
    ;C                : boolean  := false
    ;ALU_WIDTH        : positive := 32
    ;SHIFT_STEP       : positive := 32
    ;RF_READ_PORTS    : positive := 2
    );
end entity tb_Bedlam_top;

architecture sim of tb_Bedlam_top is

  constant C_TB_SCOPE    : string    := "TB_BEDLAM_TOP";

  -- Generics of the DUT, other values than the default ones
  constant C_CLOCK_FREQ  : positive  := 1_000_000_000 / CONNECTIVITY_PERIOD;
  constant C_COMPUTE_PERIOD : time   := COMPUTE_PERIOD      * 1 ns;
  constant C_ICN_PERIOD  : time      := ICN_PERIOD          * 1 ns;
  constant C_CLK_PERIOD  : time      := CONNECTIVITY_PERIOD * 1 ns; -- Peripherals
  constant C_RESET       : time      := 6*maximum(C_COMPUTE_PERIOD, maximum(C_ICN_PERIOD, C_CLK_PERIOD));
  constant C_BAUD_RATE   : positive  := 1_000_000;
  constant C_BAUD_PERIOD : time      := 1 sec / C_BAUD_RATE;
  constant C_FIFO_DEPTH  : positive  := 8;

  constant C_TIMEOUT     : time      := 2 ms;

  subtype  byte_t is std_logic_vector(8-1 downto 0);

  -- Verdicts of the harts (esw/include/test.h)
  constant C_PASS        : byte_t    := x"01";
  constant C_READY       : byte_t    := x"02";

  -- Pins that nobody drives
  constant C_OPEN        : byte_t    := (others => 'L');

  signal   clk_compute   : std_logic := '0';
  signal   clk_icn       : std_logic := '0';
  signal   clk           : std_logic := '0'; -- Peripherals
  signal   clk_ena       : boolean   := true;
  signal   arst_b        : std_logic := '0';

  signal   gpio          : std_logic_vector(3*8-1 downto 0);
  alias    gpio_bank0    : byte_t is gpio( 7 downto  0);
  alias    gpio_bank1    : byte_t is gpio(15 downto  8);
  alias    gpio_verdict  : byte_t is gpio(23 downto 16);

  signal   uart_tx       : std_logic;
  signal   uart_rx       : std_logic := '1';
  signal   uart_cts_b    : std_logic := '0';
  signal   uart_rts_b    : std_logic;
  signal   uart_stop     : std_logic := '0';

  signal   spi_sclk      : std_logic;
  signal   spi_cs_b      : std_logic_vector(4-1 downto 0);
  signal   spi_io        : byte_t;
  signal   spi_nb        : natural   := 0;   -- Transactions ended

  signal   i2c_if        : t_i2c_if  := (scl => 'Z', sda => 'Z');
  signal   pwm           : std_logic;
  signal   jtag_if       : t_jtag_if := init_jtag_if_signals;
  signal   jtag_tdo      : std_logic;

begin

  clock_generator(clk_compute, clk_ena, C_COMPUTE_PERIOD, "Clock of the compute cluster");
  clock_generator(clk_icn    , clk_ena, C_ICN_PERIOD    , "Clock of the bus between the clusters");
  clock_generator(clk        , clk_ena, C_CLK_PERIOD    , "Clock of the connectivity cluster");

  -----------------------------------------------------------------------------
  -- DUT
  -----------------------------------------------------------------------------
  dut : entity asylum.Bedlam_top
    generic map
    (CLOCK_FREQ       => C_CLOCK_FREQ
    ,BAUD_RATE        => C_BAUD_RATE
    ,NB_HART          => NB_HART
    ,FIFO_DEPTH       => C_FIFO_DEPTH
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
    (clk_compute_i    => clk_compute
    ,clk_icn_i        => clk_icn
    ,clk_connectivity_i => clk
    ,arst_b_i         => arst_b
    ,gpio_io          => gpio
    ,uart_tx_o        => uart_tx
    ,uart_rx_i        => uart_rx
    ,uart_cts_b_i     => uart_cts_b
    ,uart_rts_b_o     => uart_rts_b
    ,spi_sclk_io      => spi_sclk
    ,spi_cs_b_io      => spi_cs_b
    ,spi_io_io        => spi_io
    ,i2c_scl_io       => i2c_if.scl
    ,i2c_sda_io       => i2c_if.sda
    ,pwm_o            => pwm
    ,jtag_tck_i       => jtag_if.tck
    ,jtag_tms_i       => jtag_if.tms
    ,jtag_tdi_i       => jtag_if.tdi
    ,jtag_tdo_io      => jtag_tdo
    );

  -- Pull-downs and pull-ups of the board
  gpio        <= (others => 'L');
  spi_sclk    <= 'L';
  spi_cs_b    <= (others => 'H');
  spi_io      <= (others => 'L');
  i2c_if.scl  <= 'H';
  i2c_if.sda  <= 'H';
  jtag_tdo    <= 'H';

  jtag_if.tdo <= to_x01(jtag_tdo);

  -----------------------------------------------------------------------------
  -- SPI slaves. 0 to 2 : MISO = not MOSI. 3 : on 8 data lines, the opposite of
  -- the byte received. The harts select them in this order
  -----------------------------------------------------------------------------
  spi_io(1) <= not to_x01(spi_io(0)) when to_x01(spi_cs_b(2 downto 0)) /= "111" else 'Z';

  p_spi_octal : process
    variable data : byte_t;
  begin
    spi_io <= (others => 'Z');
    wait until falling_edge(spi_cs_b(3));
    wait until rising_edge (spi_sclk);
    data   := to_x01(spi_io);
    wait until falling_edge(spi_sclk);
    spi_io <= not data;
    wait until rising_edge (spi_cs_b(3));
  end process p_spi_octal;

  p_spi_order : process
    variable cs_b : std_logic_vector(4-1 downto 0);
  begin
    if arst_b = '0'
    then
      wait until arst_b = '1';
    end if;
    wait until to_x01(spi_cs_b) /= "1111";
    cs_b             := (others => '1');
    cs_b(spi_nb mod 4) := '0';
    check_value(to_x01(spi_cs_b), cs_b, error, "SPI : slave " & to_string(spi_nb) & " selected", C_TB_SCOPE);
    wait until to_x01(spi_cs_b) = "1111";
    spi_nb           <= spi_nb + 1;
  end process p_spi_order;

  -----------------------------------------------------------------------------
  -- Scenarios
  -----------------------------------------------------------------------------
  p_sequencer : process

    function uart_config return t_uart_bfm_config is
      variable config : t_uart_bfm_config := C_UART_BFM_CONFIG_DEFAULT;
    begin
      config.bit_time := C_BAUD_PERIOD;
      config.parity   := PARITY_NONE;
      config.timeout  := C_TIMEOUT;
      return config;
    end function uart_config;

    constant C_UART_CONFIG : t_uart_bfm_config := uart_config;
    constant C_FRAME       : time              := 10*C_BAUD_PERIOD;

    procedure wait_verdict(constant verdict : byte_t) is
    begin
      if to_x01(gpio_verdict) /= verdict
      then
        wait until to_x01(gpio_verdict) /= x"00" for C_TIMEOUT;
      end if;
      check_value(gpio_verdict, verdict, MATCH_EXACT, error, "Verdict of the harts (x8n : check n failed)", C_TB_SCOPE);
    end procedure wait_verdict;

    ---------------------------------------------------------------------------
    -- hello : one whole line per hart, in any order
    ---------------------------------------------------------------------------
    procedure test_hello is
      constant C_LINE  : string(1 to 8) := "Hart 0" & CR & LF;
      variable data    : byte_t;
      variable hart    : integer;
      variable seen    : std_logic_vector(0 to NB_HART-1) := (others => '0');
    begin
      for l in 1 to NB_HART loop
        for i in C_LINE'range loop
          uart_receive(data, "line " & to_string(l), uart_tx, uart_stop, C_UART_CONFIG, C_TB_SCOPE);
          if C_LINE(i) /= '0'
          then
            check_value(data, byte_t(to_unsigned(character'pos(C_LINE(i)), 8)), error, "Character " & to_string(i) & " of the line", C_TB_SCOPE);
          else
            hart := to_integer(unsigned(data)) - character'pos('0');
            check_value_in_range(hart, 0, NB_HART-1, failure, "Number of the hart", C_TB_SCOPE);
            check_value(seen(hart), '0', error, "First line of hart " & to_string(hart), C_TB_SCOPE);
            seen(hart) := '1';
          end if;
        end loop;
      end loop;
      wait for C_BAUD_PERIOD;
      check_stable(uart_tx, C_BAUD_PERIOD/2, error, "UART : idle after the last line", C_TB_SCOPE);
      wait until uart_tx = '0' for 5*C_FRAME;
      check_value(uart_tx, '1', error, "UART : nothing after the last line", C_TB_SCOPE);
    end procedure test_hello;

    ---------------------------------------------------------------------------
    -- cycles : time of the additions and of the shifts, without the marks.
    -- A mark crosses the clocks : its time changes by one cycle of each clock
    ---------------------------------------------------------------------------
    procedure test_cycles is
      constant C_MARGIN : time := 4*(C_COMPUTE_PERIOD + C_ICN_PERIOD + C_CLK_PERIOD); -- Less than one cycle per instruction
      variable marks    : marks_t;

      procedure check_time(constant duration : in time; constant cycles : in positive; constant msg : in string) is
        constant C_EXP  : time := C_NB_INST*cycles*C_COMPUTE_PERIOD;
      begin
        check_value_in_range(duration - (marks(4)-marks(3)), C_EXP - C_MARGIN, C_EXP + C_MARGIN, error, msg, C_TB_SCOPE);
      end procedure check_time;
    begin
      for i in marks'range loop
        wait until unsigned(to_x01(gpio_verdict)) = i for C_TIMEOUT;
        marks(i) := now;
      end loop;
      check_time(marks(5)-marks(4), add_cycles  (ALU_WIDTH, RF_READ_PORTS), "Time of the additions");
      check_time(marks(6)-marks(5), shift_cycles(ALU_WIDTH, SHIFT_STEP   ), "Time of the shifts");
    end procedure test_cycles;

    ---------------------------------------------------------------------------
    -- gpio : bank 1 = not bank 0, one pin at a time then all
    ---------------------------------------------------------------------------
    procedure test_gpio is
      variable pins    : byte_t := x"00";

      procedure check_pins is
      begin
        gpio_bank0 <= pins;
        wait for 10 us;
        check_value(gpio_bank1, not pins, MATCH_EXACT, error, "GPIO : bank 1 = not bank 0", C_TB_SCOPE);
      end procedure check_pins;
    begin
      gpio_bank0 <= pins;
      check_value(gpio_bank1, C_OPEN, MATCH_EXACT, error, "GPIO : bank 1 is an input after the reset", C_TB_SCOPE);
      wait_verdict(C_READY);
      for i in pins'range loop
        pins(i) := '1';
        check_pins;
      end loop;
      pins := x"5A";
      check_pins;
      gpio_bank0 <= (others => 'Z');
      wait for 10 us;
      check_value(gpio_bank0, C_OPEN, MATCH_EXACT, error, "GPIO : bank 0 is still an input", C_TB_SCOPE);
    end procedure test_gpio;

    ---------------------------------------------------------------------------
    -- uart : RTS# stops the sender, the harts answer each byte + 1, CTS# stops
    -- the harts
    ---------------------------------------------------------------------------
    procedure test_uart is
      function data(i : natural) return byte_t is
      begin
        return byte_t(to_unsigned(16#FA# + i, 9)(7 downto 0)); -- FA, FB... FF, 00, 01
      end function data;

      procedure send(constant data : byte_t) is
      begin
        uart_transmit(data, "UART : byte to the harts", uart_rx, C_UART_CONFIG, C_TB_SCOPE);
      end procedure send;

      procedure expect(constant data : byte_t) is
      begin
        uart_expect(byte_t(unsigned(data)+1), "UART : answer of the harts", uart_tx, uart_stop, config => C_UART_CONFIG, scope => C_TB_SCOPE);
      end procedure expect;
    begin
      gpio_bank0 <= x"00";
      wait_verdict(C_READY);

      -- The harts do not read : RTS# = 1 when FIFO_DEPTH - 2 bytes wait
      for i in 1 to C_FIFO_DEPTH-2 loop
        check_value(uart_rts_b, '0', error, "UART : RTS#, room in the RX FIFO", C_TB_SCOPE);
        send(data(i));
        wait for C_BAUD_PERIOD;
      end loop;
      check_value(uart_rts_b, '1', error, "UART : RTS#, RX FIFO almost full", C_TB_SCOPE);

      gpio_bank0 <= x"01"; -- The harts read
      for i in 1 to C_FIFO_DEPTH-2 loop
        expect(data(i));
      end loop;
      check_value(uart_rts_b, '0', error, "UART : RTS#, RX FIFO empty", C_TB_SCOPE);

      uart_cts_b <= '1';
      send(x"5A");
      check_stable(uart_tx, C_FRAME, error, "UART : idle while CTS# = 1, before the byte", C_TB_SCOPE);
      wait for 2*C_FRAME;
      check_stable(uart_tx, 2*C_FRAME, error, "UART : idle while CTS# = 1", C_TB_SCOPE);
      uart_cts_b <= '0';
      expect(x"5A");
    end procedure test_uart;

    ---------------------------------------------------------------------------
    -- spi : the harts check the answer of each slave
    ---------------------------------------------------------------------------
    procedure test_spi is
    begin
      wait_verdict(C_PASS);
      check_value(spi_nb, 4, error, "SPI : one transaction per slave", C_TB_SCOPE);
      check_value(spi_cs_b, "1111", MATCH_STD, error, "SPI : no slave selected", C_TB_SCOPE);
    end procedure test_spi;

    ---------------------------------------------------------------------------
    -- i2c : the harts write two bytes in a slave, then read two bytes
    ---------------------------------------------------------------------------
    procedure test_i2c is
      constant C_BIT   : time    := 10 us; -- 100 kHz
      variable config  : t_i2c_bfm_config := C_I2C_BFM_CONFIG_DEFAULT;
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
      config.slave_mode_address              := to_unsigned(16#50#, 10);
      config.slave_mode_address_severity     := error;
      config.slave_rw_bit_severity           := error;

      i2c_slave_check   (t_byte_array'(x"A5", x"5A"), "I2C : bytes written", i2c_if, C_WRITE_BIT, error, C_TB_SCOPE, shared_msg_id_panel, config);
      i2c_slave_transmit(t_byte_array'(x"3C", x"C3"), "I2C : bytes read", i2c_if, C_TB_SCOPE, shared_msg_id_panel, config);
      wait_verdict(C_PASS);
    end procedure test_i2c;

    ---------------------------------------------------------------------------
    -- timer : a pin changes at each period of 1000 clock cycles, a few cycles
    -- late : the time of the interrupt
    ---------------------------------------------------------------------------
    procedure test_timer is
      constant C_NB     : positive := 8;
      variable start    : time;
    begin
      wait until gpio(8) = '1' for C_TIMEOUT;
      start := now;
      for i in 1 to C_NB loop
        wait until gpio(8)'event for C_TIMEOUT;
      end loop;
      check_value_in_range(now - start, (C_NB*1000-50)*C_CLK_PERIOD, (C_NB*1000+50)*C_CLK_PERIOD, error, "Timer : 8 periods", C_TB_SCOPE);
    end procedure test_timer;

    ---------------------------------------------------------------------------
    -- pwm : period and high time of the pin
    ---------------------------------------------------------------------------
    procedure test_pwm is
      constant C_TICK   : time := 2*C_CLK_PERIOD;
      variable start    : time;
    begin
      wait until rising_edge (pwm) for C_TIMEOUT;
      wait until falling_edge(pwm) for 20*C_TICK;
      wait until rising_edge (pwm) for 20*C_TICK;
      start := now;
      wait until falling_edge(pwm) for 20*C_TICK;
      check_value(now - start,  3*C_TICK, error, "PWM : high time", C_TB_SCOPE);
      wait until rising_edge (pwm) for 20*C_TICK;
      check_value(now - start, 10*C_TICK, error, "PWM : period", C_TB_SCOPE);
    end procedure test_pwm;

    ---------------------------------------------------------------------------
    -- reset, debug_reset : the program has started, or everything is in reset
    ---------------------------------------------------------------------------
    procedure check_started is
    begin
      wait_verdict(C_READY);
      check_value(gpio_bank1, x"A5", MATCH_EXACT, error, "GPIO : bank 1 written by the harts", C_TB_SCOPE);
      wait for 1 us;
      check_value(pwm, '1', error, "PWM : started by the harts", C_TB_SCOPE);
    end procedure check_started;

    procedure check_in_reset is
    begin
      check_value(gpio_bank1  , C_OPEN, MATCH_EXACT, error, "GPIO : bank 1 is an input during the reset", C_TB_SCOPE);
      check_value(gpio_verdict, C_OPEN, MATCH_EXACT, error, "GPIO : bank 2 is an input during the reset", C_TB_SCOPE);
      check_value(pwm, '0', error, "PWM : stopped during the reset", C_TB_SCOPE);
      check_value(spi_cs_b & spi_sclk, "11110", MATCH_EXACT, error, "SPI : no slave selected during the reset", C_TB_SCOPE);
      check_value(spi_io, "LLLL11LL", MATCH_EXACT, error, "SPI : only WP# and HOLD# driven during the reset", C_TB_SCOPE);
    end procedure check_in_reset;

    procedure test_reset is
    begin
      check_started;

      -- The start of the reset does not wait for the clock of the pins
      wait until rising_edge(clk);
      wait for C_CLK_PERIOD/4;
      arst_b <= '0';
      wait for C_CLK_PERIOD/8;
      check_in_reset;

      wait for C_RESET;
      check_in_reset;
      arst_b <= '1';
      check_started;
    end procedure test_reset;

    procedure test_debug_reset is
    begin
      check_started;
      jtag_reset   ("Test-Logic-Reset", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
      check_value  (jtag_tdo, 'H', MATCH_EXACT, error, "JTAG : TDO not driven outside of a scan", C_TB_SCOPE);
      jtag_write_ir(JTAG_IR_IDCODE, "idcode", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
      jtag_check_dr(x"00000000", x"1B010001", "IDCODE of the cluster (1,0)", jtag_if, error, C_TB_SCOPE, config => C_JTAG_CONFIG);

      dmi_write(DM_DMCONTROL, C_NOREQ   , jtag_if);
      dmi_write(DM_DMCONTROL, C_NDMRESET, jtag_if);
      check_in_reset;
      dmi_check(DM_DMCONTROL, C_NDMRESET, "The debug unit is not in reset", jtag_if);
      dmi_write(DM_DMCONTROL, C_NOREQ, jtag_if);
      check_started;
    end procedure test_debug_reset;

    ---------------------------------------------------------------------------
    -- debug_bus : the debugger uses the pins, the harts run
    ---------------------------------------------------------------------------
    procedure test_debug_bus is
      function gpio_addr(bank : natural; reg : unsigned) return bedlam_addr_t is
      begin
        return x"00800000" or bedlam_addr_t(to_unsigned(BEDLAM_GPIO_OFFSET + 4*bank + to_integer(reg), BEDLAM_ADDR_WIDTH));
      end function gpio_addr;
    begin
      check_started;
      gpio_bank0 <= x"96";
      jtag_reset("Test-Logic-Reset", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
      dmi_write(DM_DMCONTROL, C_NOREQ, jtag_if);
      bus_check(1, gpio_addr(0, GPIO_IRQ_DATA), x"00000096", "GPIO : bank 0 read by the debugger", jtag_if);
      bus_write(1, gpio_addr(1, GPIO_IRQ_DATA), x"0000003C", jtag_if);
      check_value(gpio_bank1, x"3C", MATCH_EXACT, error, "GPIO : bank 1 written by the debugger", C_TB_SCOPE);
      dmi_check(DM_DMSTATUS, dmstatus("----", "1100"), "dmstatus : hart 0 runs", jtag_if);
    end procedure test_debug_bus;

  begin
    log(ID_LOG_HDR, "TEST " & TEST & ", " & to_string(NB_HART) & " harts", C_TB_SCOPE);

    gpio   <= (others => 'Z');
    i2c_if <= init_i2c_if_signals(VOID);
    wait for C_RESET;
    arst_b <= '1';

    if    TEST = "hello"       then test_hello;
    elsif TEST = "address"     then wait_verdict(C_PASS);
    elsif TEST = "isa"         then wait_verdict(C_PASS);
    elsif TEST = "cycles"      then test_cycles;
    elsif TEST = "gpio"        then test_gpio;
    elsif TEST = "uart"        then test_uart;
    elsif TEST = "spi"         then test_spi;
    elsif TEST = "i2c"         then test_i2c;
    elsif TEST = "timer"       then test_timer;
    elsif TEST = "pwm"         then test_pwm;
    elsif TEST = "reset"       then test_reset;
    elsif TEST = "debug_reset" then test_debug_reset;
    elsif TEST = "debug_bus"   then test_debug_bus;
    else
      alert(TB_FAILURE, "Unknown scenario " & TEST, C_TB_SCOPE);
    end if;

    report_alert_counters(FINAL);
    std.env.stop;
    wait;
  end process p_sequencer;

end architecture sim;
