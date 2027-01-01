-------------------------------------------------------------------------------
-- Title      : Bedlam_compute
-- Project    : Bedlam
-------------------------------------------------------------------------------
-- File       : Bedlam_compute.vhd
-- Author     : Mathieu Rosiere
-------------------------------------------------------------------------------
-- Description: Compute cluster : NB_HART WardRV harts that share one RAM.
--              Each hart has its instruction ROM (the same program for all),
--              its interrupt controller and its software interrupt register :
--              a hart writes 1 in the register of another one to interrupt it.
--              One interconnect, one access at a time. An access outside the
--              cluster leaves through sbi_ini_o.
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

library asylum;
use     asylum.sbi_pkg.all;
use     asylum.math_pkg.all;
use     asylum.icn_pkg.all;
use     asylum.ram_pkg.all;
use     asylum.gpio_pkg.all;
use     asylum.GPIO_csr_pkg.all;
use     asylum.GIC_pkg.all;
use     asylum.GIC_csr_pkg.all;
use     asylum.ROM_compute_pkg.all;
use     asylum.Bedlam_pkg.all;

entity Bedlam_compute is
  generic
    (CLUSTER_ID       : natural range 0 to 255 := 0     -- mhartid = CLUSTER_ID * 256 + index of the hart in the cluster
    ;NB_HART          : positive               := 2     -- Number of harts
    ;RAM_DEPTH        : positive               := 1024  -- Size of the RAM in bytes, a power of 2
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
    );
end entity Bedlam_compute;

architecture rtl of Bedlam_compute is

  -- Targets of the interconnect : GIC of each hart, software interrupt of
  -- each hart, RAM, and last the outside (every other address)
  constant TARGET_GIC            : natural  := 0;
  constant TARGET_SWIRQ          : natural  := NB_HART;
  constant TARGET_RAM            : natural  := 2*NB_HART;
  constant TARGET_EXT            : natural  := 2*NB_HART+1;
  constant NB_TARGET             : positive := 2*NB_HART+2;

  function target_id return sbi_addrs_t is
    variable hart_ba : unsigned(BEDLAM_ADDR_WIDTH-1 downto 0);
    variable ba      : sbi_addrs_t(NB_TARGET-1 downto 0)(BEDLAM_ADDR_WIDTH-1 downto 0);
  begin
    for h in 0 to NB_HART-1 loop
      hart_ba              := unsigned(BEDLAM_HART_BA) + h * 2**BEDLAM_HART_ADDR_WIDTH;
      ba(TARGET_GIC  +h)   := std_logic_vector(hart_ba + BEDLAM_HART_GIC);
      ba(TARGET_SWIRQ+h)   := std_logic_vector(hart_ba + BEDLAM_HART_SWIRQ);
    end loop;
    ba(TARGET_RAM)         := BEDLAM_RAM_BA;
    ba(TARGET_EXT)         := (others => '0');
    return ba;
  end function target_id;

  function target_addr_width return naturals_t is
    variable width   : naturals_t(NB_TARGET-1 downto 0);
  begin
    for h in 0 to NB_HART-1 loop
      width(TARGET_GIC  +h) := GIC_ADDR_WIDTH;
      width(TARGET_SWIRQ+h) := GPIO_ADDR_WIDTH;
    end loop;
    width(TARGET_RAM)       := log2(RAM_DEPTH);
    width(TARGET_EXT)       := BEDLAM_ADDR_WIDTH;
    return width;
  end function target_addr_width;

  -- Harts -> interconnect
  signal   hart_inis             : sbi_inis_t(NB_HART-1 downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                  wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   hart_tgts             : sbi_tgts_t(NB_HART-1 downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));

  -- Interconnect -> targets
  signal   target_inis           : sbi_inis_t(NB_TARGET-1 downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   target_tgts           : sbi_tgts_t(NB_TARGET-1 downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));

begin  -- architecture rtl

  gen_hart : for h in 0 to NB_HART-1 generate
    -- Instructions
    signal ics                   : std_logic;
    signal iaddr                 : std_logic_vector(ROM_compute_ADDR_WIDTH-1 downto 0);
    signal idata                 : std_logic_vector(ROM_compute_DATA_WIDTH-1 downto 0);

    -- Interrupts
    signal swirq                 : std_logic_vector(0 downto 0);
    signal its                   : std_logic_vector(BEDLAM_COMPUTE_NB_ITS downto 0);
    signal itm                   : std_logic;
  begin

    ---------------------------------------------------------------------------
    -- Hart and its instruction ROM
    ---------------------------------------------------------------------------
    ins_hart : entity asylum.sbi_WardRV_fsm
      generic map
      (HARTID            => std_logic_vector(to_unsigned(CLUSTER_ID * 256 + h, 32))
      ,IADDR_WIDTH       => ROM_compute_ADDR_WIDTH
      ,IADDR_ALIGN_BITS  => 2 -- iaddr_o counts words of 32 bits
      )
      port map
      (clk_i             => clk_i
      ,cke_i             => '1'
      ,arstn_i           => arst_b_i
      ,ics_o             => ics
      ,iaddr_o           => iaddr
      ,idata_i           => idata
      ,sbi_ini_o         => hart_inis(h)
      ,sbi_tgt_i         => hart_tgts(h)
      ,interrupt_i       => itm
      ,interrupt_ack_o   => open
      ,dbg_mem_ini_o     => open
      );

    ins_ROM : entity asylum.ROM_compute(rom)
      port map
      (clk_i             => clk_i
      ,cke_i             => ics
      ,address_i         => iaddr
      ,instruction_o     => idata
      );

    ---------------------------------------------------------------------------
    -- Interrupt controller : the inputs of the cluster and the software
    -- interrupt of this hart
    ---------------------------------------------------------------------------
    its(BEDLAM_COMPUTE_NB_ITS-1 downto 0) <= its_i;
    its(BEDLAM_GIC_SWIRQ)                 <= swirq(0);

    ins_GIC : sbi_GIC
      generic map
      (NAME              => "GIC" & integer'image(h)
      ,ITS_SYNC_ENABLE   => (its'range => '0')
      )
      port map
      (clk_i             => clk_i
      ,arst_b_i          => arst_b_i
      ,sbi_ini_i         => target_inis(TARGET_GIC+h)
      ,sbi_tgt_o         => target_tgts(TARGET_GIC+h)
      ,its_i             => its
      ,itm_o             => itm
      );

    ---------------------------------------------------------------------------
    -- Software interrupt : a GPIO of 1 bit, 0 after reset. It also holds the
    -- hart at boot until hart 0 has cleared the RAM (esw/system/start.S)
    ---------------------------------------------------------------------------
    ins_swirq : sbi_GPIO
      generic map
      (NAME              => "SWIRQ" & integer'image(h)
      ,NB_IO             => 1
      ,DATA_OE_INIT      => x"01"
      )
      port map
      (clk_i             => clk_i
      ,cke_i             => '1'
      ,arstn_i           => arst_b_i
      ,sbi_ini_i         => target_inis(TARGET_SWIRQ+h)
      ,sbi_tgt_o         => target_tgts(TARGET_SWIRQ+h)
      ,data_i            => "0"
      ,data_o            => swirq
      ,data_oe_o         => open
      ,it_o              => open
      );
  end generate gen_hart;

  -----------------------------------------------------------------------------
  -- Interconnect. Round-robin : every hart gets its turn, whatever the
  -- accesses of the others
  -----------------------------------------------------------------------------
  ins_icn : sbi_icn
    generic map
    (NAME                   => "ICN_COMPUTE"
    ,NB_MASTER              => NB_HART
    ,MASTER_SEL             => "roundrobin"
    ,NB_TARGET              => NB_TARGET
    ,TARGET_SEL             => "or"
    ,TARGET_ID              => target_id
    ,TARGET_ADDR_WIDTH      => target_addr_width
    ,TARGET_ADDR_ENCODING   => "binary"
    ,INTERNAL_DEFAULT_SLAVE => false -- The last target answers every other address
    )
    port map
    (clk_i                  => clk_i
    ,cke_i                  => '1'
    ,arst_b_i               => arst_b_i
    ,sbi_inis_i             => hart_inis
    ,sbi_tgts_o             => hart_tgts
    ,sbi_inis_o             => target_inis
    ,sbi_tgts_i             => target_tgts
    );

  sbi_ini_o               <= target_inis(TARGET_EXT);
  target_tgts(TARGET_EXT) <= sbi_tgt_i;

  -----------------------------------------------------------------------------
  -- RAM of the cluster
  -----------------------------------------------------------------------------
  ins_RAM : sbi_ram
    generic map
    (NAME              => "RAM"
    ,DEPTH             => RAM_DEPTH
    ,SIM_RANDOM_INIT   => SIM_RANDOM_INIT
    )
    port map
    (clk_i             => clk_i
    ,arst_b_i          => arst_b_i
    ,sbi_ini_i         => target_inis(TARGET_RAM)
    ,sbi_tgt_o         => target_tgts(TARGET_RAM)
    );

end architecture rtl;
