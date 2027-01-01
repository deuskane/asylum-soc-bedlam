-------------------------------------------------------------------------------
-- Title      : tb_Bedlam_compute_in_pkg
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : tb_Bedlam_compute_in_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Scenarios of the accesses from the other clusters. The harts run
--              esw/test/test_in.c and test_in_wait.c : each one reports the
--              address of its box, in the RAM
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

library bitvis_vip_sbi;
use     bitvis_vip_sbi.sbi_bfm_pkg.all;

library asylum;
use     asylum.cluster_id_csr_pkg.all;
use     asylum.mailbox_axis_csr_pkg.all;
use     asylum.Bedlam_pkg.all;

library work;
use     work.tb_Bedlam_compute_pkg.all;

package tb_Bedlam_compute_in_pkg is

  -- in : every kind of target, the harts run
  procedure test_in
    (constant nb_hart    : in    positive
    ;signal   clk        : in    std_logic
    ;signal   ext        : in    ext_t
    ;signal   sbi_if     : inout t_sbi_if
    );

  -- in_wait : accesses while every hart waits for the other clusters
  procedure test_in_wait
    (constant nb_hart    : in    positive
    ;signal   clk        : in    std_logic
    ;signal   ext        : in    ext_t
    ;signal   ext_cs     : in    std_logic
    ;signal   ext_hold   : out   std_logic
    ;signal   sbi_if     : inout t_sbi_if
    );

end package tb_Bedlam_compute_in_pkg;

package body tb_Bedlam_compute_in_pkg is

  constant C_ANSWER      : time := 20 us; -- More than the answer of a hart

  -- An access waits for the turn of each hart, not more
  function sbi_config return t_sbi_bfm_config is
    variable config      : t_sbi_bfm_config := C_SBI_BFM_CONFIG_DEFAULT;
  begin
    config.max_wait_cycles          := 3*(C_MAX_HART+1);
    config.max_wait_cycles_severity := error;
    return config;
  end function sbi_config;

  constant C_SBI_CONFIG  : t_sbi_bfm_config := sbi_config;

  procedure in_write
    (constant offset     : in    natural
    ;constant data       : in    byte_t
    ;signal   clk        : in    std_logic
    ;signal   sbi_if     : inout t_sbi_if
    ) is
  begin
    sbi_write(unsigned(C_CLUSTER_BA) + offset, data, "write", clk, sbi_if, C_TB_SCOPE, shared_msg_id_panel, C_SBI_CONFIG);
  end procedure in_write;

  procedure in_check
    (constant offset     : in    natural
    ;constant data       : in    byte_t
    ;constant msg        : in    string
    ;signal   clk        : in    std_logic
    ;signal   sbi_if     : inout t_sbi_if
    ) is
  begin
    sbi_check(unsigned(C_CLUSTER_BA) + offset, data, msg, clk, sbi_if, error, C_TB_SCOPE, shared_msg_id_panel, C_SBI_CONFIG);
  end procedure in_check;

  function to_byte(value : natural) return byte_t is
  begin
    return byte_t(to_unsigned(value, 8));
  end function to_byte;

  -- Offset of the box of a hart, from its local address
  function box(ext : ext_t; hart : natural) return natural is
  begin
    return to_integer(unsigned(ext.word(hart)(BEDLAM_OFFSET_WIDTH-1 downto 0)));
  end function box;

  -----------------------------------------------------------------------------
  procedure test_in
    (constant nb_hart    : in    positive
    ;signal   clk        : in    std_logic
    ;signal   ext        : in    ext_t
    ;signal   sbi_if     : inout t_sbi_if
    ) is
    variable offset      : natural;
    variable verdict     : bytes_t(0 to C_MAX_HART-1) := (others => C_READY);
  begin
    check_verdict(nb_hart, C_READY, ext);

    -- Place of the cluster
    in_check(BEDLAM_ID_OFFSET + to_integer(CLUSTER_ID_X), to_byte(C_CLUSTER_X), "X of the cluster", clk, sbi_if);
    in_check(BEDLAM_ID_OFFSET + to_integer(CLUSTER_ID_Y), to_byte(C_CLUSTER_Y), "Y of the cluster", clk, sbi_if);

    -- RAM
    for h in 0 to nb_hart-1 loop
      in_check(box(ext, h), x"00", "Box of hart " & to_string(h) & " : empty", clk, sbi_if);
      in_write(box(ext, h), to_byte(16#A0# + h), clk, sbi_if);
      wait for C_ANSWER;
      in_check(box(ext, h), to_byte(16#50# + h), "Box of hart " & to_string(h) & " : answer", clk, sbi_if);
    end loop;

    -- Mailboxes : the testbench returns the bytes of each face, changed
    for f in 0 to BEDLAM_NB_FACE-1 loop
      offset := BEDLAM_LINK_OFFSET + f * 2**BEDLAM_LINK_ADDR_WIDTH;
      in_write(offset + to_integer(MAILBOX_AXIS_FIFO), to_byte(16#30# + f), clk, sbi_if);
      wait for 10*C_CLK_PERIOD;
      in_check(offset + to_integer(MAILBOX_AXIS_FIFO), to_byte(16#30# + f) xor to_byte(16#11# * 2**f), "Mailbox of face " & to_string(f), clk, sbi_if);
    end loop;

    -- Offset without target
    in_write(BEDLAM_RAM_OFFSET - 1, x"FF", clk, sbi_if);
    in_check(BEDLAM_RAM_OFFSET - 1, x"00", "Offset without target", clk, sbi_if);

    -- Software interrupt of one hart after the other
    check_verdict(nb_hart, C_READY, ext);
    for h in 0 to nb_hart-1 loop
      in_write(BEDLAM_HART_OFFSET + h * 2**BEDLAM_HART_ADDR_WIDTH + BEDLAM_HART_SWIRQ, x"01", clk, sbi_if);
      verdict(h) := C_PASS;
      wait for C_ANSWER;
      for i in 0 to nb_hart-1 loop
        check_value(ext.verdict(i), verdict(i), TB_ERROR, "Interrupt of hart " & to_string(h) & " : verdict of hart " & to_string(i), C_TB_SCOPE);
      end loop;
    end loop;
  end procedure test_in;

  -----------------------------------------------------------------------------
  procedure test_in_wait
    (constant nb_hart    : in    positive
    ;signal   clk        : in    std_logic
    ;signal   ext        : in    ext_t
    ;signal   ext_cs     : in    std_logic
    ;signal   ext_hold   : out   std_logic
    ;signal   sbi_if     : inout t_sbi_if
    ) is
  begin
    check_verdict(nb_hart, C_READY, ext);
    ext_hold <= '1';
    wait for C_ANSWER;

    for h in 0 to nb_hart-1 loop
      in_check(box(ext, h), x"00", "Box of hart " & to_string(h) & " : empty", clk, sbi_if);
      in_write(box(ext, h), to_byte(16#A0# + h), clk, sbi_if);
      in_check(box(ext, h), to_byte(16#A0# + h), "Box of hart " & to_string(h) & " : written", clk, sbi_if);
    end loop;

    check_value (ext_cs, '1', TB_ERROR, "The harts still wait", C_TB_SCOPE);
    check_stable(ext_cs, C_ANSWER, TB_ERROR, "The harts have waited during all the accesses", C_TB_SCOPE);
    check_verdict(nb_hart, C_READY, ext);

    ext_hold <= '0';
    check_verdict(nb_hart, C_PASS, ext);
  end procedure test_in_wait;

end package body tb_Bedlam_compute_in_pkg;
