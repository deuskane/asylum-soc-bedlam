-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_compute_pkg
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_compute_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Testbench of Bedlam_compute : model of the outside of the cluster
--              (results of the harts, see esw/include/test.h) and helpers
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-02  1.1      mrosiere Clock of the other clusters
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;
use     ieee.numeric_std.all;

library uvvm_util;
context uvvm_util.uvvm_util_context;

library asylum;
use     asylum.Bedlam_pkg.all;

package tb_Bedlam_compute_pkg is

  constant C_TB_SCOPE    : string := "TB_BEDLAM_COMPUTE";
  constant C_CLK_PERIOD  : time   := 20 ns;  -- Clock of the DUT
  constant C_ICN_MIN     : time   := 13 ns;  -- Fastest clock of the other clusters
  constant C_ICN_MAX     : time   := 53 ns;  -- Slowest one
  constant C_RESET       : time   := 6*C_ICN_MAX; -- More than 5 cycles of the slowest clock
  constant C_TIMEOUT     : time   := 5 ms;

  subtype  byte_t is std_logic_vector( 8-1 downto 0);
  subtype  word_t is std_logic_vector(32-1 downto 0);

  constant C_MAX_HART    : positive := 8;

  -- Place of the cluster on the grid
  constant C_CLUSTER_X   : natural       := 5;
  constant C_CLUSTER_Y   : natural       := 10;
  constant C_CLUSTER_BA  : bedlam_addr_t := x"5A800000";
  constant C_MHARTID     : word_t        := x"00005A00"; -- + h

  type     bytes_t is array (natural range <>) of byte_t;
  type     words_t is array (natural range <>) of word_t;

  -- Verdicts of the harts
  constant C_RUNNING     : byte_t := x"00";
  constant C_PASS        : byte_t := x"01";
  constant C_READY       : byte_t := x"02";

  -- Base addresses of the results
  constant C_VERDICT_BA  : bedlam_addr_t := x"FF800000"; -- + h
  constant C_REPORT_BA   : bedlam_addr_t := x"FF800020"; -- + 4*h

  -- Scenario ext : address of each step (esw/test/test_ext.c)
  type     bedlam_addrs_t is array (natural range <>) of bedlam_addr_t;
  constant C_EXT_ADDR    : bedlam_addrs_t(1 to 9) :=
    (x"00C00000", x"50C00000", x"0AC00000", x"A5C00000", x"FFA00000"
    ,x"00800000", x"FFFFFFFF", x"A5AAAAAA", x"5BD55555");

  -- What the harts wrote outside the cluster
  type     ext_t is record
    verdict : bytes_t(0 to C_MAX_HART-1);
    word    : words_t(0 to C_MAX_HART-1);
    step_nb : integer_vector(C_EXT_ADDR'range); -- Writes at each address of C_EXT_ADDR
  end record ext_t;

  constant C_EXT_INIT    : ext_t := (verdict => (others => C_RUNNING)
                                    ,word    => (others => (others => '0'))
                                    ,step_nb => (others => 0));

  -- Write of a hart : an unexpected address is an error
  procedure ext_write
    (signal   ext     : inout ext_t
    ;constant addr    : in    bedlam_addr_t
    ;constant data    : in    byte_t
    );

  -- Data read by a hart : 0x80 + step at the addresses of C_EXT_ADDR
  function ext_read
    (addr : bedlam_addr_t
    ) return byte_t;

  -- Wait until every hart has the verdict value, or one of them has failed,
  -- then check all of them
  procedure check_verdict
    (constant nb_hart : in    positive
    ;constant value   : in    byte_t
    ;signal   ext     : in    ext_t
    );

end package tb_Bedlam_compute_pkg;

package body tb_Bedlam_compute_pkg is

  procedure ext_write
    (signal   ext     : inout ext_t
    ;constant addr    : in    bedlam_addr_t
    ;constant data    : in    byte_t
    ) is
    constant offset   : natural := to_integer(unsigned(addr(5-1 downto 0)));
  begin
    if    addr(31 downto 5) = C_VERDICT_BA(31 downto 5) and offset < C_MAX_HART
    then
      ext.verdict(offset) <= data;
    elsif addr(31 downto 5) = C_REPORT_BA(31 downto 5)
    then
      ext.word(offset/4)(8*(offset mod 4)+7 downto 8*(offset mod 4)) <= data;
    else
      for step in C_EXT_ADDR'range loop
        if addr = C_EXT_ADDR(step) and unsigned(data) = step
        then
          ext.step_nb(step) <= ext.step_nb(step) + 1;
          return;
        end if;
      end loop;
      alert(TB_ERROR, "Write of x" & to_hstring(data) & " at the unexpected address x" & to_hstring(addr), C_TB_SCOPE);
    end if;
  end procedure ext_write;

  function ext_read
    (addr : bedlam_addr_t
    ) return byte_t is
  begin
    for step in C_EXT_ADDR'range loop
      if addr = C_EXT_ADDR(step)
      then
        return std_logic_vector(to_unsigned(16#80# + step, 8));
      end if;
    end loop;
    return x"00";
  end function ext_read;

  procedure check_verdict
    (constant nb_hart : in    positive
    ;constant value   : in    byte_t
    ;signal   ext     : in    ext_t
    ) is
    -- Every hart has the verdict value, or one has failed
    impure function is_over return boolean is
      variable all_value : boolean := true;
    begin
      for h in 0 to nb_hart-1 loop
        if ext.verdict(h)(7) = '1'
        then
          return true;
        end if;
        all_value := all_value and ext.verdict(h) = value;
      end loop;
      return all_value;
    end function is_over;

    constant start    : time := now;
  begin
    while not is_over and now < start + C_TIMEOUT loop
      wait on ext for C_TIMEOUT;
    end loop;

    for h in 0 to nb_hart-1 loop
      check_value(ext.verdict(h), value, TB_ERROR, "Verdict of hart " & to_string(h) & " (x00 : running, x8n : check n failed)", C_TB_SCOPE);
    end loop;
  end procedure check_verdict;

end package body tb_Bedlam_compute_pkg;
