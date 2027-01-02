-------------------------------------------------------------------------------
-- Title      : Number of cycles of the instructions of the harts
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_cycles_pkg.vhd
-- Author     : mrosiere
-------------------------------------------------------------------------------
-- Description: Expected values for esw/test/test_cycles.c, from the README of
--              WardRV (Cycles per instruction)
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-02  1.0      mrosiere Created
-------------------------------------------------------------------------------

package tb_Bedlam_cycles_pkg is

  constant C_NB_INST     : positive := 64; -- Additions, then shifts

  -- Times of the marks of the program
  type     marks_t is array (3 to 6) of time;

  -- add : reads two registers
  function add_cycles
    (alu_width     : positive
    ;rf_read_ports : positive
    ) return positive;

  -- slli of 31 bits
  function shift_cycles
    (alu_width     : positive
    ;shift_step    : positive
    ) return positive;

end package tb_Bedlam_cycles_pkg;

package body tb_Bedlam_cycles_pkg is

  function add_cycles
    (alu_width     : positive
    ;rf_read_ports : positive
    ) return positive is
  begin
    if alu_width = 8
    then
      return 9;
    end if;
    return 5 - rf_read_ports;
  end function add_cycles;

  function shift_cycles
    (alu_width     : positive
    ;shift_step    : positive
    ) return positive is
    constant step  : positive := minimum(shift_step, alu_width);
    constant pass  : positive := (31 + step - 1) / step;
  begin
    if alu_width = 8
    then
      return 5 + 4*pass;
    end if;
    return 2 + pass;
  end function shift_cycles;

end package body tb_Bedlam_cycles_pkg;
