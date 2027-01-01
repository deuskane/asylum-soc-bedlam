-------------------------------------------------------------------------------
-- Title      : Bedlam_pkg
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : Bedlam_pkg.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Address map, interrupt lines and components of Bedlam.
--              esw/include/addrmap.h is the same map for the software
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-------------------------------------------------------------------------------

library ieee;
use     ieee.std_logic_1164.all;

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.jtag_pkg.all;

package Bedlam_pkg is

  -----------------------------------------------------------------------------
  -- Bus : 32-bit addresses, 8-bit data (SBI_DATA_WIDTH)
  -----------------------------------------------------------------------------
  constant BEDLAM_ADDR_WIDTH           : positive := 32;

  subtype  bedlam_addr_t is std_logic_vector(BEDLAM_ADDR_WIDTH-1 downto 0);

  -----------------------------------------------------------------------------
  -- Address map of a compute cluster : the same for every cluster, each one
  -- sees its own targets. Any other address leaves the cluster
  -----------------------------------------------------------------------------
  -- Block of hart h : BEDLAM_HART_BA + h * 2**BEDLAM_HART_ADDR_WIDTH
  constant BEDLAM_HART_BA              : bedlam_addr_t := x"02000000";
  constant BEDLAM_HART_ADDR_WIDTH      : positive      := 4;
  constant BEDLAM_HART_GIC             : natural       := 16#0#; -- Offset in the block : interrupt controller
  constant BEDLAM_HART_SWIRQ           : natural       := 16#4#; -- Offset in the block : software interrupt

  -- RAM shared by the harts of the cluster
  constant BEDLAM_RAM_BA               : bedlam_addr_t := x"80000000";

  -----------------------------------------------------------------------------
  -- Lines of the GIC of each hart
  -----------------------------------------------------------------------------
  constant BEDLAM_COMPUTE_NB_ITS       : positive := 7; -- Lines 6:0 : inputs of the cluster, the same for every hart
  constant BEDLAM_GIC_SWIRQ            : natural  := 7; -- Line  7   : software interrupt of the hart

-- [COMPONENT_INSERT][BEGIN]
component Bedlam_compute is
  generic
    (CLUSTER_ID       : natural range 0 to 255 := 0     -- mhartid = CLUSTER_ID * 256 + index of the hart in the cluster
    ;NB_HART          : positive               := 2     -- Number of harts
    ;RAM_DEPTH        : positive               := 1024  -- Size of the RAM in bytes, a power of 2
    ;DEBUG_ENABLE     : boolean                := false -- Debug unit of the cluster, 32 harts at most
    ;NB_TRIGGERS      : natural                := 2     -- Hardware breakpoints of each hart (DEBUG_ENABLE)
    ;SIM_RANDOM_INIT  : boolean                := false -- Simulation only : pseudo-random initial content of the RAM (else 'U')
    );
  port
    (clk_i            : in  std_logic
    ;arst_b_i         : in  std_logic -- asynchronous reset

    -- Interrupts of the other clusters, synchronous to clk_i
    ;its_i            : in  std_logic_vector(BEDLAM_COMPUTE_NB_ITS-1 downto 0)

    -- To the other clusters
    ;sbi_ini_o        : out sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                      wdata(SBI_DATA_WIDTH   -1 downto 0))
    ;sbi_tgt_i        : in  sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0))

    -- JTAG pins of the debug unit, without TRST*. TDO = TDI without DEBUG_ENABLE
    ;jtag_ini_i       : in  jtag_ini_t := JTAG_INI_NULL
    ;jtag_tgt_o       : out jtag_tgt_t
    );
end component Bedlam_compute;

-- [COMPONENT_INSERT][END]

end package Bedlam_pkg;
