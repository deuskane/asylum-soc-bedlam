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
use     asylum.GIC_csr_pkg.all;
use     asylum.WardRV_debug_pkg.all;
use     asylum.Bedlam_pkg.all;

library work;
use     work.tb_Bedlam_compute_pkg.all;

package tb_Bedlam_compute_debug_pkg is

  -- debug_halt : each hart in its turn is halted, then resumed, the others run
  procedure test_debug_halt
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    );

  -- debug_reset : the debugger resets the cluster, not its debug unit
  procedure test_debug_reset
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    );

  -- debug_bus : the debugger accesses every target of the bus, the harts run
  procedure test_debug_bus
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    );

  -- debug_bus_reset : an access of the debugger during the reset of the cluster
  -- ends after it, the RAM has kept its content, the links are empty
  procedure test_debug_bus_reset
    (signal   jtag_if    : inout t_jtag_if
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

  -- sbcs : sbversion 1, sbasize 32, accesses of 8, 16 and 32 bits
  constant C_SBCS        : word_t := x"20000407";
  constant C_SBBUSY      : word_t := x"00200000";
  constant C_SBREAD      : word_t := x"00100000"; -- sbreadonaddr : a write of the address starts a read
  constant C_SBAUTO      : word_t := x"00018000"; -- sbautoincrement, sbreadondata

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
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    constant C_ALL       : std_logic_vector(nb_hart-1 downto 0) := (others => '1');
    variable v_halted    : std_logic_vector(nb_hart-1 downto 0);
  begin
    jtag_reset(  "Test-Logic-Reset", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    jtag_write_ir(JTAG_IR_IDCODE, "idcode", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    jtag_check_dr(x"00000000", x"1B0" & C_MHARTID(15 downto 8) & x"001", "IDCODE : X and Y of the cluster", jtag_if, TB_ERROR, C_TB_SCOPE, config => C_JTAG_CONFIG);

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
      dmi_check(DM_DATA0    , word_t(unsigned(C_MHARTID) + h), "mhartid of hart " & to_string(h), jtag_if);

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

  -----------------------------------------------------------------------------
  -- Access of the debugger to the bus. size : 1, 2 or 4 bytes
  -----------------------------------------------------------------------------
  function sbaccess(size : positive) return word_t is
  begin
    return word_t(shift_left(to_unsigned(size/2, 32), 17)); -- 0, 1, 2
  end function sbaccess;

  -- Register of the mailbox of a face : 0 fifo, 1 status
  function link_addr(face : natural; offset : natural) return bedlam_addr_t is
  begin
    return bedlam_addr_t(unsigned(BEDLAM_LOCAL_BA) + BEDLAM_LINK_OFFSET + face * 2**BEDLAM_LINK_ADDR_WIDTH + offset);
  end function link_addr;

  procedure bus_write
    (constant size       : in    positive
    ;constant addr       : in    bedlam_addr_t
    ;constant data       : in    word_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
  begin
    dmi_write(DM_SBCS      , sbaccess(size), jtag_if);
    dmi_write(DM_SBADDRESS0, addr          , jtag_if);
    dmi_write(DM_SBDATA0   , data          , jtag_if);
    dmi_check(DM_SBCS      , C_SBCS or sbaccess(size), "sbcs : no error, write at x" & to_hstring(addr) & " ended", jtag_if);
  end procedure bus_write;

  procedure bus_check
    (constant size       : in    positive
    ;constant addr       : in    bedlam_addr_t
    ;constant expected   : in    word_t
    ;constant msg        : in    string
    ;signal   jtag_if    : inout t_jtag_if
    ) is
  begin
    dmi_write(DM_SBCS      , sbaccess(size) or C_SBREAD, jtag_if);
    dmi_write(DM_SBADDRESS0, addr                      , jtag_if);
    dmi_check(DM_SBCS      , C_SBCS or sbaccess(size) or C_SBREAD, "sbcs : no error, read at x" & to_hstring(addr) & " ended", jtag_if);
    dmi_check(DM_SBDATA0   , expected, msg, jtag_if);
  end procedure bus_check;

  -- Part of the RAM that test_debug.c does not use : after .bss, before the stacks
  function ram_addr(offset : natural) return bedlam_addr_t is
  begin
    return bedlam_addr_t(unsigned(BEDLAM_LOCAL_BA) + BEDLAM_RAM_OFFSET + 16#100# + offset);
  end function ram_addr;

  function hart_addr(hart : natural; offset : natural) return bedlam_addr_t is
  begin
    return bedlam_addr_t(unsigned(BEDLAM_LOCAL_BA) + BEDLAM_HART_OFFSET + hart * 2**BEDLAM_HART_ADDR_WIDTH + offset);
  end function hart_addr;

  -----------------------------------------------------------------------------
  procedure test_debug_bus
    (constant nb_hart    : in    positive
    ;signal   ext        : in    ext_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    constant C_ALL       : std_logic_vector(nb_hart-1 downto 0) := (others => '1');
    variable v_word      : words_t(0 to C_MAX_HART-1);
  begin
    jtag_reset("Test-Logic-Reset", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    dmi_write(DM_DMCONTROL, C_NOREQ, jtag_if);
    check_verdict(nb_hart, C_READY, ext);
    v_word := ext.word;

    -- RAM : 32, 16 and 8 bits
    bus_write(4, ram_addr(0), x"76543210", jtag_if);
    bus_write(4, ram_addr(4), x"FEDCBA98", jtag_if);
    bus_write(2, ram_addr(2), x"0000A55A", jtag_if);
    bus_write(1, ram_addr(5), x"000000C3", jtag_if);
    bus_check(4, ram_addr(0), x"A55A3210", "RAM : 16 bits written in a word"  , jtag_if);
    bus_check(4, ram_addr(4), x"FEDCC398", "RAM : 8 bits written in a word"   , jtag_if);
    bus_check(2, ram_addr(6), x"0000FEDC", "RAM : 16 bits read"               , jtag_if);
    bus_check(1, ram_addr(3), x"000000A5", "RAM : 8 bits read"                , jtag_if);

    -- Block : the address increments, a read of sbdata0 starts the next one
    dmi_write(DM_SBCS      , sbaccess(4) or C_SBREAD or C_SBAUTO, jtag_if);
    dmi_write(DM_SBADDRESS0, ram_addr(0), jtag_if);
    dmi_check(DM_SBDATA0   , x"A55A3210", "RAM : first word of a block" , jtag_if);
    dmi_check(DM_SBDATA0   , x"FEDCC398", "RAM : second word of a block", jtag_if);

    -- RAM, address with the place of the cluster on the grid
    bus_check(4, C_CLUSTER_BA or (ram_addr(0) and not BEDLAM_LOCAL_BA), x"A55A3210", "RAM : address on the grid", jtag_if);

    -- Registers of each hart, as test_debug.c left them
    for h in 0 to nb_hart-1 loop
      bus_check(1, hart_addr(h, BEDLAM_HART_SWIRQ)                    , x"00000001", "Software interrupt of hart " & to_string(h), jtag_if);
      bus_check(1, hart_addr(h, BEDLAM_HART_GIC + to_integer(GIC_IMR)), x"00000080", "Mask of the GIC of hart "   & to_string(h), jtag_if);
    end loop;

    -- Outside of the cluster, the 32 address bits
    for step in C_EXT_ADDR'range loop
      bus_write(1, C_EXT_ADDR(step), word_t(to_unsigned(step, 32)), jtag_if);
      check_value(ext.step_nb(step), 1, TB_ERROR, "One write at x" & to_hstring(C_EXT_ADDR(step)), C_TB_SCOPE);
      bus_check(1, C_EXT_ADDR(step), word_t(to_unsigned(16#80# + step, 32)), "Read at x" & to_hstring(C_EXT_ADDR(step)), jtag_if);
    end loop;

    -- The harts have never stopped
    for h in 0 to nb_hart-1 loop
      check_value(ext.word(h) /= v_word(h), TB_ERROR, "Hart " & to_string(h) & " has run during the accesses", C_TB_SCOPE);
      dmi_write(DM_DMCONTROL, dmcontrol(h, C_NOREQ), jtag_if);
      dmi_check(DM_DMSTATUS , dmstatus("----", "1100"), "dmstatus : hart " & to_string(h) & " runs", jtag_if);
    end loop;
    check_running(nb_hart, C_ALL, "After the accesses", ext);
    check_verdict(nb_hart, C_READY, ext);
  end procedure test_debug_bus;

  -----------------------------------------------------------------------------
  procedure test_debug_bus_reset
    (signal   jtag_if    : inout t_jtag_if
    ) is
  begin
    jtag_reset("Test-Logic-Reset", jtag_if, C_TB_SCOPE, config => C_JTAG_CONFIG);
    dmi_write(DM_DMCONTROL , C_NOREQ, jtag_if);
    bus_write(4, ram_addr(0), x"76543210", jtag_if);

    -- A byte in each mailbox : the testbench returns it (status : 1 when empty)
    for f in 0 to BEDLAM_NB_FACE-1 loop
      bus_check(1, link_addr(f, 1), x"00000001", "Link " & to_string(f) & " : empty", jtag_if);
      bus_write(1, link_addr(f, 0), x"000000C3", jtag_if);
      bus_check(1, link_addr(f, 1), x"00000000", "Link " & to_string(f) & " : a byte waits", jtag_if);
    end loop;

    dmi_write(DM_DMCONTROL , C_NDMRESET, jtag_if);
    dmi_write(DM_SBCS      , sbaccess(4) or C_SBREAD, jtag_if);
    dmi_write(DM_SBADDRESS0, ram_addr(0), jtag_if);
    dmi_check(DM_SBCS      , C_SBCS or sbaccess(4) or C_SBREAD or C_SBBUSY, "sbcs : the access waits for the end of the reset", jtag_if);

    dmi_write(DM_DMCONTROL , C_NOREQ, jtag_if);
    dmi_check(DM_SBCS      , C_SBCS or sbaccess(4) or C_SBREAD, "sbcs : no error, the access has ended", jtag_if);
    dmi_check(DM_SBDATA0   , x"76543210", "The RAM has kept its content", jtag_if);
    for f in 0 to BEDLAM_NB_FACE-1 loop
      bus_check(1, link_addr(f, 1), x"00000001", "Link " & to_string(f) & " : empty after the reset", jtag_if);
    end loop;
  end procedure test_debug_bus_reset;

end package body tb_Bedlam_compute_debug_pkg;
