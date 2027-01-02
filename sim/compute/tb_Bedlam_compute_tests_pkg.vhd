-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_compute_tests_pkg
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_compute_tests_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Scenarios of tb_Bedlam_compute. Each one has the name of its
--              program (esw/test/test_<name>.c) : the harts check what they see, the
--              testbench checks their verdicts and what they report
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-02  1.1      mrosiere Clock of the other clusters, scenario reset
-- 2027-01-01  1.1      mrosiere Scenarios debug_*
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
use     asylum.string_pkg.all;
use     asylum.Bedlam_pkg.all;

library work;
use     work.tb_Bedlam_cycles_pkg.all;
use     work.tb_Bedlam_compute_pkg.all;
use     work.tb_Bedlam_compute_in_pkg.all;
use     work.tb_Bedlam_compute_debug_pkg.all;

package tb_Bedlam_compute_tests_pkg is

  constant C_TESTS : string := "boot,stack,ram,ext,local,in,in_wait,reset,gic,swirq,link,debug_halt,debug_reset,debug_bus,debug_bus_reset,isa,cycles";

  -- Run the scenario name
  procedure run_test
    (constant name       : in    string
    ;constant nb_hart    : in    positive
    ;constant ram_depth  : in    positive
    ;constant alu_width  : in    positive
    ;constant shift_step : in    positive
    ;constant rf_read_ports : in positive
    ;signal   clk        : in    std_logic -- Clock of the other clusters
    ;signal   arst_b     : out   std_logic
    ;signal   its        : out   std_logic_vector
    ;signal   ext        : in    ext_t
    ;signal   ext_cs     : in    std_logic
    ;signal   ext_hold   : out   std_logic
    ;signal   sbi_if     : inout t_sbi_if
    ;signal   jtag_if    : inout t_jtag_if
    );

end package tb_Bedlam_compute_tests_pkg;

package body tb_Bedlam_compute_tests_pkg is

  -----------------------------------------------------------------------------
  -- boot : mhartid of each hart
  -----------------------------------------------------------------------------
  procedure test_boot
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ) is
  begin
    check_verdict(nb_hart, C_PASS, ext);
    for h in 0 to nb_hart-1 loop
      check_value(ext.word(h), word_t(unsigned(C_MHARTID) + h), TB_ERROR, "mhartid of hart " & to_string(h), C_TB_SCOPE);
    end loop;
  end procedure test_boot;

  -----------------------------------------------------------------------------
  -- stack : one stack of 128 bytes per hart, from the top of the RAM
  -----------------------------------------------------------------------------
  procedure test_stack
    (constant nb_hart    : in    positive
    ;constant ram_depth  : in    positive
    ;signal   ext        : in    ext_t
    ) is
    constant C_STACK_SIZE : positive := 128;
    variable offset       : unsigned(31 downto 0); -- of the array of the hart in the RAM
  begin
    check_verdict(nb_hart, C_PASS, ext);
    for h in 0 to nb_hart-1 loop
      offset := unsigned(ext.word(h)) - BEDLAM_RAM_OFFSET;
      check_value(offset >= ram_depth - (h+1)*C_STACK_SIZE and
                  offset <  ram_depth -  h   *C_STACK_SIZE, TB_ERROR, "Stack of hart " & to_string(h) & " at x" & to_hstring(ext.word(h)), C_TB_SCOPE);
    end loop;
  end procedure test_stack;

  -----------------------------------------------------------------------------
  -- ext : one write of each hart at each address
  -----------------------------------------------------------------------------
  procedure test_ext
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ) is
  begin
    check_verdict(nb_hart, C_PASS, ext);
    for step in C_EXT_ADDR'range loop
      check_value(ext.step_nb(step), nb_hart, TB_ERROR, "Writes at x" & to_hstring(C_EXT_ADDR(step)), C_TB_SCOPE);
    end loop;
  end procedure test_ext;

  -----------------------------------------------------------------------------
  -- gic : pulse of two cycles on the lines 0 to nb_hart-1, at another time than
  -- the edges of the clock. Only the hart that unmasks the line serves it. Then line 5, unmasked by every hart
  -----------------------------------------------------------------------------
  procedure test_gic
    (constant nb_hart    : in    positive
    ;signal   its        : out   std_logic_vector
    ;signal   ext        : in    ext_t
    ) is
    constant C_LAST      : natural := 5;
    constant C_LATENCY   : time    := 50 us; -- More than the handlers of all the harts

    procedure pulse(constant line : in natural) is
    begin
      its(line) <= '1';
      wait for 2*C_CLK_PERIOD;
      its(line) <= '0';
      wait for C_LATENCY + 3 ns;
    end procedure pulse;

    -- Report of a hart : number of interrupts, lines served
    function to_report(nb : natural; lines : natural) return word_t is
    begin
      return word_t(to_unsigned(nb*256 + lines, 32));
    end function to_report;
  begin
    check_verdict(nb_hart, C_READY, ext);

    for line in 0 to nb_hart-1 loop
      pulse(line);
      for h in 0 to nb_hart-1 loop
        if h <= line
        then
          check_value(ext.word(h), to_report(1, 2**h), TB_ERROR, "Pulse on line " & to_string(line) & " : hart " & to_string(h) & " has served its line", C_TB_SCOPE);
        else
          check_value(ext.word(h), to_report(0, 0),    TB_ERROR, "Pulse on line " & to_string(line) & " : no interrupt yet for hart " & to_string(h), C_TB_SCOPE);
        end if;
      end loop;
    end loop;

    pulse(C_LAST);
    check_verdict(nb_hart, C_PASS, ext);
    for h in 0 to nb_hart-1 loop
      check_value(ext.word(h), to_report(2, 2**h + 2**C_LAST), TB_ERROR, "Hart " & to_string(h) & " has served its line and the line of all", C_TB_SCOPE);
    end loop;
  end procedure test_gic;

  -----------------------------------------------------------------------------
  -- swirq : every hart is interrupted once per round of the ring
  -----------------------------------------------------------------------------
  procedure test_swirq
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ) is
    constant C_NB_ROUND  : positive := 3;
  begin
    check_verdict(nb_hart, C_PASS, ext);
    for h in 0 to nb_hart-1 loop
      check_value(ext.word(h), word_t(to_unsigned(C_NB_ROUND, 32)), TB_ERROR, "Software interrupts of hart " & to_string(h), C_TB_SCOPE);
    end loop;
  end procedure test_swirq;

  -----------------------------------------------------------------------------
  -- cycles : time of the additions and of the shifts, without the marks.
  -- A mark crosses the clocks : its time changes by one cycle of each clock
  -----------------------------------------------------------------------------
  procedure test_cycles
    (constant alu_width  : in    positive
    ;constant shift_step : in    positive
    ;constant rf_read_ports : in positive
    ;signal   ext        : in    ext_t
    ) is
    constant C_MARGIN    : time := 4*(C_CLK_PERIOD + C_ICN_MAX); -- Less than one cycle per instruction
    variable marks       : marks_t;

    procedure check_time(constant duration : in time; constant cycles : in positive; constant msg : in string) is
      constant C_EXP     : time := C_NB_INST*cycles*C_CLK_PERIOD;
    begin
      check_value_in_range(duration - (marks(4)-marks(3)), C_EXP - C_MARGIN, C_EXP + C_MARGIN, TB_ERROR, msg, C_TB_SCOPE);
    end procedure check_time;
  begin
    for i in marks'range loop
      wait until unsigned(ext.verdict(0)) = i for C_TIMEOUT;
      marks(i) := now;
    end loop;
    check_time(marks(5)-marks(4), add_cycles  (alu_width, rf_read_ports), "Time of the additions");
    check_time(marks(6)-marks(5), shift_cycles(alu_width, shift_step   ), "Time of the shifts");
  end procedure test_cycles;

  -----------------------------------------------------------------------------
  procedure run_test
    (constant name       : in    string
    ;constant nb_hart    : in    positive
    ;constant ram_depth  : in    positive
    ;constant alu_width  : in    positive
    ;constant shift_step : in    positive
    ;constant rf_read_ports : in positive
    ;signal   clk        : in    std_logic -- Clock of the other clusters
    ;signal   arst_b     : out   std_logic
    ;signal   its        : out   std_logic_vector
    ;signal   ext        : in    ext_t
    ;signal   ext_cs     : in    std_logic
    ;signal   ext_hold   : out   std_logic
    ;signal   sbi_if     : inout t_sbi_if
    ;signal   jtag_if    : inout t_jtag_if
    ) is
  begin
    if    string_eq(name, "boot"       ) then test_boot    (nb_hart, ext);
    elsif string_eq(name, "stack"      ) then test_stack   (nb_hart, ram_depth, ext);
    elsif string_eq(name, "ram"        ) then check_verdict(nb_hart, C_PASS, ext);
    elsif string_eq(name, "ext"        ) then test_ext     (nb_hart, ext);
    elsif string_eq(name, "local"      ) then check_verdict(nb_hart, C_PASS, ext);
    elsif string_eq(name, "in"         ) then test_in      (nb_hart, clk, ext, sbi_if);
    elsif string_eq(name, "in_wait"    ) then test_in_wait (nb_hart, clk, ext, ext_cs, ext_hold, sbi_if);
    elsif string_eq(name, "reset"      ) then test_reset   (nb_hart, clk, arst_b, ext, ext_cs, sbi_if);
    elsif string_eq(name, "gic"        ) then test_gic     (nb_hart, its, ext);
    elsif string_eq(name, "swirq"      ) then test_swirq   (nb_hart, ext);
    elsif string_eq(name, "link"       ) then check_verdict(nb_hart, C_PASS, ext);
    elsif string_eq(name, "debug_halt" ) then test_debug_halt (nb_hart, ext, jtag_if);
    elsif string_eq(name, "debug_reset") then test_debug_reset(nb_hart, ext, jtag_if);
    elsif string_eq(name, "debug_bus"  ) then test_debug_bus  (nb_hart, ext, jtag_if);
    elsif string_eq(name, "debug_bus_reset") then test_debug_bus_reset(jtag_if);
    elsif string_eq(name, "isa"        ) then check_verdict(nb_hart, C_PASS, ext);
    elsif string_eq(name, "cycles"     ) then test_cycles  (alu_width, shift_step, rf_read_ports, ext);
    else
      alert(TB_ERROR, "Unknown test """ & name & """ (tests : " & C_TESTS & ")", C_TB_SCOPE);
    end if;
  end procedure run_test;

end package body tb_Bedlam_compute_tests_pkg;
