-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_compute_debug_pkg
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_compute_debug_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Scenarios of the debug unit of Bedlam_compute, through its JTAG
--              pins. The harts run esw/test/test_debug.c : each one reports a
--              count that grows while it runs
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library asylum_uvvm;
use     asylum_uvvm.jtag_bfm_pkg.all;

library asylum;
use     asylum.WardRV_debug_pkg.all;

library work;
use     work.tb_Bedlam_compute_pkg.all;

package tb_Bedlam_compute_debug_pkg is

  -- debug_halt : each hart in its turn is halted, then resumed, the others run
  procedure test_debug_halt
    (constant cluster_id : in    natural
    ;constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    );

  -- debug_reset : the debugger resets the cluster, not its debug unit
  procedure test_debug_reset
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    );

end package tb_Bedlam_compute_debug_pkg;

package body tb_Bedlam_compute_debug_pkg is

  constant C_IDLE        : natural := 8;     -- TCK cycles of a DMI access, more than dtmcs.idle
  constant C_RUN         : time    := 100 us; -- Every hart reports several counts

  function jtag_config return t_jtag_bfm_config is
    variable config      : t_jtag_bfm_config := C_JTAG_BFM_CONFIG_DEFAULT;
  begin
    config.trst_enable := false;
    config.idle_cycles := C_IDLE;
    return config;
  end function jtag_config;

  constant C_JTAG_CONFIG : t_jtag_bfm_config := jtag_config;

  -- dmcontrol : hart, requests and dmactive
  constant C_HALTREQ     : word_t := x"80000001";
  constant C_RESUMEREQ   : word_t := x"40000001";
  constant C_ACKRESET    : word_t := x"10000001";
  constant C_NDMRESET    : word_t := x"00000003";
  constant C_NOREQ       : word_t := x"00000001";

  function dmcontrol(hart : natural; request : word_t) return word_t is
  begin
    return request or word_t(shift_left(to_unsigned(hart, 32), 16)); -- hartsello
  end function dmcontrol;

  -----------------------------------------------------------------------------
  -- One DMI access. op : 1 read, 2 write. A second scan returns its result
  -----------------------------------------------------------------------------
  procedure dmi
    (constant op         : in    natural
    ;constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant wdata      : in    word_t
    ;variable rdata      : out   word_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    variable v_dmi       : std_logic_vector(DMI_ABITS+34-1 downto 0);
  begin
    jtag_write_ir(JTAG_IR_DMI, "dmi", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    jtag_scan_dr (addr & wdata & std_logic_vector(to_unsigned(op, 2)), v_dmi, "request", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    jtag_scan_dr (addr & wdata & "00"                                , v_dmi, "result" , jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    check_value  (v_dmi(1 downto 0), "00", TB_ERROR, "DMI access ended", C_TB_SCOPE);
    rdata := v_dmi(33 downto 2);
  end procedure dmi;

  procedure dmi_write
    (constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant wdata      : in    word_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    variable v_rdata     : word_t;
  begin
    dmi(2, addr, wdata, v_rdata, jtag_if);
  end procedure dmi_write;

  procedure dmi_check
    (constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant expected   : in    word_t -- '-' : not checked
    ;constant msg        : in    string
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    variable v_rdata     : word_t;
  begin
    dmi(1, addr, x"00000000", v_rdata, jtag_if);
    check_value(v_rdata, expected, MATCH_STD, TB_ERROR, msg, C_TB_SCOPE);
  end procedure dmi_check;

  -- dmstatus of the selected hart : {all,any}{havereset,resumeack}, then
  -- {all,any}{running,halted}
  function dmstatus(reset_resume : std_logic_vector(3 downto 0); run_halt : std_logic_vector(3 downto 0)) return word_t is
  begin
    return 12x"---" & reset_resume & "0000" & run_halt & 8x"--";
  end function dmstatus;

  -----------------------------------------------------------------------------
  -- Harts that run : their count changes during C_RUN
  -----------------------------------------------------------------------------
  procedure check_running
    (constant nb_hart    : in    positive
    ;constant running    : in    std_logic_vector
    ;constant msg        : in    string
    ;signal   ext        : in    ext_t
    ) is
    alias    runs        : std_logic_vector(nb_hart-1 downto 0) is running;
    variable v_word      : words_t(0 to C_MAX_HART-1);
  begin
    wait for C_RUN/10;      -- End of the report in progress
    v_word := ext.word;
    wait for C_RUN;
    for h in 0 to nb_hart-1 loop
      check_value(ext.word(h) /= v_word(h), runs(h) = '1', TB_ERROR, msg & " : hart " & to_string(h) & " runs or not", C_TB_SCOPE);
    end loop;
  end procedure check_running;

  -----------------------------------------------------------------------------
  procedure test_debug_halt
    (constant cluster_id : in    natural
    ;constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    constant C_ALL       : std_logic_vector(nb_hart-1 downto 0) := (others => '1');
    variable v_halted    : std_logic_vector(nb_hart-1 downto 0);
  begin
    jtag_reset(  "Test-Logic-Reset", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    jtag_write_ir(JTAG_IR_IDCODE, "idcode", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    jtag_check_dr(x"00000000", x"1B0" & std_logic_vector(to_unsigned(cluster_id, 8)) & x"001", "IDCODE : number of the cluster", jtag_if, TB_ERROR, C_TB_SCOPE, config => C_JTAG_CONFIG);

    dmi_write(DM_DMCONTROL, C_NOREQ, jtag_if);
    check_running(nb_hart, C_ALL, "Before the halt", ext);

    for h in 0 to nb_hart-1 loop
      v_halted    := (others => '0');
      v_halted(h) := '1';

      dmi_write(DM_DMCONTROL, dmcontrol(h, C_HALTREQ), jtag_if);
      dmi_check(DM_DMSTATUS , dmstatus("----", "0011"), "dmstatus : hart " & to_string(h) & " halted", jtag_if);
      dmi_check(DM_HALTSUM0 , word_t(resize(unsigned(v_halted), 32)), "haltsum0 : hart " & to_string(h) & " only", jtag_if);
      check_running(nb_hart, not v_halted, "Hart " & to_string(h) & " halted", ext);

      -- Access register, CSR mhartid, by the halted hart
      dmi_write(DM_COMMAND  , x"00220F14", jtag_if);
      dmi_check(DM_DATA0    , word_t(to_unsigned(cluster_id*256 + h, 32)), "mhartid of hart " & to_string(h), jtag_if);

      dmi_write(DM_DMCONTROL, dmcontrol(h, C_RESUMEREQ), jtag_if);
      dmi_check(DM_DMSTATUS , dmstatus("--11", "1100"), "dmstatus : hart " & to_string(h) & " runs", jtag_if);
      check_running(nb_hart, C_ALL, "Hart " & to_string(h) & " resumed", ext);
    end loop;
  end procedure test_debug_halt;

  -----------------------------------------------------------------------------
  procedure test_debug_reset
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    constant C_ALL       : std_logic_vector(nb_hart-1 downto 0) := (others => '1');
    constant C_COUNT     : positive := 200; -- More than the counts of check_running
  begin
    jtag_reset("Test-Logic-Reset", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    dmi_write(DM_DMCONTROL, C_NOREQ, jtag_if);
    for h in 0 to nb_hart-1 loop
      dmi_write(DM_DMCONTROL, dmcontrol(h, C_ACKRESET), jtag_if);
      dmi_check(DM_DMSTATUS , dmstatus("00--", "1100"), "dmstatus : hart " & to_string(h) & " runs, its reset is acknowledged", jtag_if);
      if unsigned(ext.word(h)) < C_COUNT
      then
        wait until unsigned(ext.word(h)) >= C_COUNT for C_TIMEOUT;
      end if;
      check_value(unsigned(ext.word(h)) >= C_COUNT, TB_ERROR, "Hart " & to_string(h) & " has counted", C_TB_SCOPE);
    end loop;

    dmi_write(DM_DMCONTROL, C_NDMRESET, jtag_if);
    check_running(nb_hart, not C_ALL, "Cluster in reset", ext);
    dmi_check(DM_DMCONTROL, C_NDMRESET, "The debug unit is not in reset", jtag_if);

    dmi_write(DM_DMCONTROL, C_NOREQ, jtag_if);
    check_running(nb_hart, C_ALL, "After the reset", ext);
    check_verdict(nb_hart, C_READY, ext);
    for h in 0 to nb_hart-1 loop
      check_value(unsigned(ext.word(h)) < C_COUNT, TB_ERROR, "Hart " & to_string(h) & " counts from 0 again : " & to_string(ext.word(h), HEX), C_TB_SCOPE);
      dmi_write(DM_DMCONTROL, dmcontrol(h, C_NOREQ), jtag_if);
      dmi_check(DM_DMSTATUS , dmstatus("11--", "1100"), "dmstatus : hart " & to_string(h) & " runs after a reset", jtag_if);
    end loop;
  end procedure test_debug_reset;

end package body tb_Bedlam_compute_debug_pkg;
