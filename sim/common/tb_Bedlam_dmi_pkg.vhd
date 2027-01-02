-------------------------------------------------------------------------------
-- Title      : Accesses to the debug unit through JTAG
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_dmi_pkg.vhd
-- Author     : mrosiere
-------------------------------------------------------------------------------
-- Description: Registers of the debug unit of a compute cluster (DMI), and
--              through them the bus of its harts
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created (from tb_Bedlam_compute_debug_pkg)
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
use     asylum.Bedlam_pkg.all;

package tb_Bedlam_dmi_pkg is

  constant C_DMI_SCOPE   : string  := "DMI";

  subtype  dmi_word_t is std_logic_vector(32-1 downto 0);

  -- dmcontrol : hart, requests and dmactive
  constant C_HALTREQ     : dmi_word_t := x"80000001";
  constant C_RESUMEREQ   : dmi_word_t := x"40000001";
  constant C_ACKRESET    : dmi_word_t := x"10000001";
  constant C_NDMRESET    : dmi_word_t := x"00000003";
  constant C_NOREQ       : dmi_word_t := x"00000001";

  -- sbcs : sbversion 1, sbasize 32, accesses of 8, 16 and 32 bits
  constant C_SBCS        : dmi_word_t := x"20000407";
  constant C_SBBUSY      : dmi_word_t := x"00200000";
  constant C_SBREAD      : dmi_word_t := x"00100000"; -- sbreadonaddr : a write of the address starts a read
  constant C_SBAUTO      : dmi_word_t := x"00018000"; -- sbautoincrement, sbreadondata

  constant C_JTAG_CONFIG : t_jtag_bfm_config; -- No TRST*, TCK at 5 MHz

  function dmcontrol(hart : natural; request : dmi_word_t) return dmi_word_t;

  -----------------------------------------------------------------------------
  -- One DMI access. op : 1 read, 2 write. A second scan returns its result
  -----------------------------------------------------------------------------
  procedure dmi
    (constant op         : in    natural
    ;constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant wdata      : in    dmi_word_t
    ;variable rdata      : out   dmi_word_t
    ;signal   jtag_if    : inout t_jtag_if
    );

  procedure dmi_write
    (constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant wdata      : in    dmi_word_t
    ;signal   jtag_if    : inout t_jtag_if
    );

  procedure dmi_check
    (constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant expected   : in    dmi_word_t -- '-' : not checked
    ;constant msg        : in    string
    ;signal   jtag_if    : inout t_jtag_if
    );

  -- dmstatus of the selected hart : {all,any}{havereset,resumeack}, then
  -- {all,any}{running,halted}
  function dmstatus(reset_resume : std_logic_vector(3 downto 0); run_halt : std_logic_vector(3 downto 0)) return dmi_word_t;

  -----------------------------------------------------------------------------
  -- Access of the debugger to the bus. size : 1, 2 or 4 bytes
  -----------------------------------------------------------------------------
  function sbaccess(size : positive) return dmi_word_t;

  procedure bus_write
    (constant size       : in    positive
    ;constant addr       : in    bedlam_addr_t
    ;constant data       : in    dmi_word_t
    ;signal   jtag_if    : inout t_jtag_if
    );

  procedure bus_check
    (constant size       : in    positive
    ;constant addr       : in    bedlam_addr_t
    ;constant expected   : in    dmi_word_t
    ;constant msg        : in    string
    ;signal   jtag_if    : inout t_jtag_if
    );

end package tb_Bedlam_dmi_pkg;

package body tb_Bedlam_dmi_pkg is

  constant C_IDLE        : natural := 8;     -- TCK cycles of a DMI access, more than dtmcs.idle

  function jtag_config return t_jtag_bfm_config is
    variable config      : t_jtag_bfm_config := C_JTAG_BFM_CONFIG_DEFAULT;
  begin
    config.trst_enable := false;
    config.idle_cycles := C_IDLE;
    config.tck_period  := 200 ns; -- Below the clock / 8
    return config;
  end function jtag_config;

  constant C_JTAG_CONFIG : t_jtag_bfm_config := jtag_config;

  function dmcontrol(hart : natural; request : dmi_word_t) return dmi_word_t is
  begin
    return request or dmi_word_t(shift_left(to_unsigned(hart, 32), 16)); -- hartsello
  end function dmcontrol;

  -----------------------------------------------------------------------------
  -- One DMI access. op : 1 read, 2 write. A second scan returns its result
  -----------------------------------------------------------------------------
  procedure dmi
    (constant op         : in    natural
    ;constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant wdata      : in    dmi_word_t
    ;variable rdata      : out   dmi_word_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    variable v_dmi       : std_logic_vector(DMI_ABITS+34-1 downto 0);
  begin
    jtag_write_ir(JTAG_IR_DMI, "dmi", jtag_if, C_DMI_SCOPE, config => C_JTAG_CONFIG);
    jtag_scan_dr (addr & wdata & std_logic_vector(to_unsigned(op, 2)), v_dmi, "request", jtag_if, C_DMI_SCOPE, config => C_JTAG_CONFIG);
    jtag_scan_dr (addr & wdata & "00"                                , v_dmi, "result" , jtag_if, C_DMI_SCOPE, config => C_JTAG_CONFIG);
    check_value  (v_dmi(1 downto 0), "00", TB_ERROR, "DMI access ended", C_DMI_SCOPE);
    rdata := v_dmi(33 downto 2);
  end procedure dmi;

  procedure dmi_write
    (constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant wdata      : in    dmi_word_t
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    variable v_rdata     : dmi_word_t;
  begin
    dmi(2, addr, wdata, v_rdata, jtag_if);
  end procedure dmi_write;

  procedure dmi_check
    (constant addr       : in    std_logic_vector(DMI_ABITS-1 downto 0)
    ;constant expected   : in    dmi_word_t -- '-' : not checked
    ;constant msg        : in    string
    ;signal   jtag_if    : inout t_jtag_if
    ) is
    variable v_rdata     : dmi_word_t;
  begin
    dmi(1, addr, x"00000000", v_rdata, jtag_if);
    check_value(v_rdata, expected, MATCH_STD, TB_ERROR, msg, C_DMI_SCOPE);
  end procedure dmi_check;

  -- dmstatus of the selected hart : {all,any}{havereset,resumeack}, then
  -- {all,any}{running,halted}
  function dmstatus(reset_resume : std_logic_vector(3 downto 0); run_halt : std_logic_vector(3 downto 0)) return dmi_word_t is
  begin
    return 12x"---" & reset_resume & "0000" & run_halt & 8x"--";
  end function dmstatus;

  -----------------------------------------------------------------------------
  -- Access of the debugger to the bus. size : 1, 2 or 4 bytes
  -----------------------------------------------------------------------------
  function sbaccess(size : positive) return dmi_word_t is
  begin
    return dmi_word_t(shift_left(to_unsigned(size/2, 32), 17)); -- 0, 1, 2
  end function sbaccess;

  procedure bus_write
    (constant size       : in    positive
    ;constant addr       : in    bedlam_addr_t
    ;constant data       : in    dmi_word_t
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
    ;constant expected   : in    dmi_word_t
    ;constant msg        : in    string
    ;signal   jtag_if    : inout t_jtag_if
    ) is
  begin
    dmi_write(DM_SBCS      , sbaccess(size) or C_SBREAD, jtag_if);
    dmi_write(DM_SBADDRESS0, addr                      , jtag_if);
    dmi_check(DM_SBCS      , C_SBCS or sbaccess(size) or C_SBREAD, "sbcs : no error, read at x" & to_hstring(addr) & " ended", jtag_if);
    dmi_check(DM_SBDATA0   , expected, msg, jtag_if);
  end procedure bus_check;

end package body tb_Bedlam_dmi_pkg;
