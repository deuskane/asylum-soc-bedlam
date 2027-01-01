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
--              A mailbox per face (north, south, west, east) : bytes to and
--              from the neighbor cluster, through AXI-Streams.
--              With DEBUG_ENABLE, one debug unit (one JTAG TAP) for all the
--              harts : hart h of the debugger is hart h of the cluster. It is
--              also a master of the interconnect : the debugger accesses the
--              bus without the harts, while they run.
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-01  1.1      mrosiere Debug unit of the cluster (DEBUG_ENABLE)
-- 2027-01-01  1.2      mrosiere Links with the neighbors : one mailbox per face, line 6
--                               of the GIC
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
use     asylum.jtag_pkg.all;
use     asylum.WardRV_pkg.all;
use     asylum.WardRV_debug_pkg.all;
use     asylum.ROM_compute_pkg.all;
use     asylum.mailbox_pkg.all;
use     asylum.mailbox_axis_csr_pkg.all;
use     asylum.Bedlam_pkg.all;

entity Bedlam_compute is
  generic
    (CLUSTER_ID       : natural range 0 to 255 := 0     -- mhartid = CLUSTER_ID * 256 + index of the hart in the cluster
    ;NB_HART          : positive               := 2     -- Number of harts
    ;RAM_DEPTH        : positive               := 1024  -- Size of the RAM in bytes, a power of 2
    ;LINK_DEPTH       : positive               := 4     -- Depth of the FIFOs of the links, a power of 2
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

    -- Links with the neighbors, one per face (BEDLAM_NORTH, ...). A face
    -- without neighbor stays open
    ;link_tx_ini_o    : out bedlam_link_inis_t
    ;link_tx_tgt_i    : in  bedlam_link_tgts_t := (others => BEDLAM_LINK_TGT_NULL)
    ;link_rx_ini_i    : in  bedlam_link_inis_t := (others => BEDLAM_LINK_INI_NULL)
    ;link_rx_tgt_o    : out bedlam_link_tgts_t

    -- JTAG pins of the debug unit, without TRST*. TDO = TDI without DEBUG_ENABLE
    ;jtag_ini_i       : in  jtag_ini_t := JTAG_INI_NULL
    ;jtag_tgt_o       : out jtag_tgt_t
    );
end entity Bedlam_compute;

architecture rtl of Bedlam_compute is

  -- Targets of the interconnect : GIC of each hart, software interrupt of
  -- each hart, mailbox of each face, RAM, and last the outside (every other address)
  constant TARGET_GIC            : natural  := 0;
  constant TARGET_SWIRQ          : natural  := NB_HART;
  constant TARGET_LINK           : natural  := 2*NB_HART;
  constant TARGET_RAM            : natural  := 2*NB_HART+BEDLAM_NB_FACE;
  constant TARGET_EXT            : natural  := TARGET_RAM+1;
  constant NB_TARGET             : positive := TARGET_EXT+1;

  function target_id return sbi_addrs_t is
    variable hart_ba : unsigned(BEDLAM_ADDR_WIDTH-1 downto 0);
    variable ba      : sbi_addrs_t(NB_TARGET-1 downto 0)(BEDLAM_ADDR_WIDTH-1 downto 0);
  begin
    for h in 0 to NB_HART-1 loop
      hart_ba              := unsigned(BEDLAM_HART_BA) + h * 2**BEDLAM_HART_ADDR_WIDTH;
      ba(TARGET_GIC  +h)   := std_logic_vector(hart_ba + BEDLAM_HART_GIC);
      ba(TARGET_SWIRQ+h)   := std_logic_vector(hart_ba + BEDLAM_HART_SWIRQ);
    end loop;
    for f in 0 to BEDLAM_NB_FACE-1 loop
      ba(TARGET_LINK +f)   := std_logic_vector(unsigned(BEDLAM_LINK_BA) + f * 2**BEDLAM_LINK_ADDR_WIDTH);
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
    for f in 0 to BEDLAM_NB_FACE-1 loop
      width(TARGET_LINK +f) := MAILBOX_AXIS_ADDR_WIDTH;
    end loop;
    width(TARGET_RAM)       := log2(RAM_DEPTH);
    width(TARGET_EXT)       := BEDLAM_ADDR_WIDTH;
    return width;
  end function target_addr_width;

  -- Masters of the interconnect : harts, and last the debug unit
  constant MASTER_DEBUG          : natural  := NB_HART;
  constant NB_MASTER             : positive := NB_HART + boolean'pos(DEBUG_ENABLE);

  -- Masters -> interconnect
  signal   master_inis           : sbi_inis_t(NB_MASTER-1 downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   master_tgts           : sbi_tgts_t(NB_MASTER-1 downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));

  -- Interconnect -> targets
  signal   target_inis           : sbi_inis_t(NB_TARGET-1 downto 0)(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH   -1 downto 0));
  signal   target_tgts           : sbi_tgts_t(NB_TARGET-1 downto 0)(rdata(SBI_DATA_WIDTH   -1 downto 0));

  -- Mailboxes of the faces : nothing to read
  signal   link_empty            : std_logic_vector(0 to BEDLAM_NB_FACE-1);

  -- Reset of the cluster, without its debug unit
  signal   ndmreset              : std_logic; -- Request of the debugger
  signal   sys_arst_b            : std_logic;

  -- Harts <-> debug unit
  signal   dbg_hart_reqs         : dbg_hart_reqs_t(NB_HART-1 downto 0);
  signal   dbg_mem_inis          : dmem_inis_t    (NB_HART-1 downto 0);
  signal   dbg_mem_tgts          : dmem_tgts_t    (NB_HART-1 downto 0);

begin  -- architecture rtl

  sys_arst_b <= arst_b_i and not ndmreset; -- ndmreset is a register of clk_i

  gen_hart : for h in 0 to NB_HART-1 generate
    -- Instructions
    signal ics                   : std_logic;
    signal iaddr                 : std_logic_vector(ROM_compute_ADDR_WIDTH-1 downto 0);
    signal idata                 : std_logic_vector(ROM_compute_DATA_WIDTH-1 downto 0);

    -- Interrupts
    signal swirq                 : std_logic_vector(0 downto 0);
    signal its                   : std_logic_vector(BEDLAM_GIC_SWIRQ downto 0);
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
      ,DEBUG_ENABLE      => DEBUG_ENABLE
      ,NB_TRIGGERS       => NB_TRIGGERS
      )
      port map
      (clk_i             => clk_i
      ,cke_i             => '1'
      ,arstn_i           => sys_arst_b
      ,ics_o             => ics
      ,iaddr_o           => iaddr
      ,idata_i           => idata
      ,sbi_ini_o         => master_inis(h)
      ,sbi_tgt_i         => master_tgts(h)
      ,interrupt_i       => itm
      ,interrupt_ack_o   => open
      ,dbg_hart_req_i    => dbg_hart_reqs(h)
      ,dbg_mem_ini_o     => dbg_mem_inis (h)
      ,dbg_mem_tgt_i     => dbg_mem_tgts (h)
      );

    ins_ROM : entity asylum.ROM_compute(rom)
      port map
      (clk_i             => clk_i
      ,cke_i             => ics
      ,address_i         => iaddr
      ,instruction_o     => idata
      );

    ---------------------------------------------------------------------------
    -- Interrupt controller : the inputs of the cluster, the links and the
    -- software interrupt of this hart
    ---------------------------------------------------------------------------
    its(BEDLAM_COMPUTE_NB_ITS-1 downto 0) <= its_i;
    its(BEDLAM_GIC_LINK)                  <= nand link_empty;
    its(BEDLAM_GIC_SWIRQ)                 <= swirq(0);

    ins_GIC : sbi_GIC
      generic map
      (NAME              => "GIC" & integer'image(h)
      ,ITS_SYNC_ENABLE   => (its'range => '0')
      )
      port map
      (clk_i             => clk_i
      ,arst_b_i          => sys_arst_b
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
      ,arstn_i           => sys_arst_b
      ,sbi_ini_i         => target_inis(TARGET_SWIRQ+h)
      ,sbi_tgt_o         => target_tgts(TARGET_SWIRQ+h)
      ,data_i            => "0"
      ,data_o            => swirq
      ,data_oe_o         => open
      ,it_o              => open
      );
  end generate gen_hart;

  -----------------------------------------------------------------------------
  -- Interconnect. Round-robin : every master gets its turn, whatever the
  -- accesses of the others
  -----------------------------------------------------------------------------
  ins_icn : sbi_icn
    generic map
    (NAME                   => "ICN_COMPUTE"
    ,NB_MASTER              => NB_MASTER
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
    ,arst_b_i               => sys_arst_b
    ,sbi_inis_i             => master_inis
    ,sbi_tgts_o             => master_tgts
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
    ,arst_b_i          => sys_arst_b
    ,sbi_ini_i         => target_inis(TARGET_RAM)
    ,sbi_tgt_o         => target_tgts(TARGET_RAM)
    );

  -----------------------------------------------------------------------------
  -- Links : one mailbox per face. Accesses without wait : a neighbor that does
  -- not read cannot stop the bus
  -----------------------------------------------------------------------------
  gen_link : for f in 0 to BEDLAM_NB_FACE-1 generate
    ins_link : sbi_mailbox_axis
      generic map
      (NAME              => "LINK" & integer'image(f)
      ,DEPTH_TX          => LINK_DEPTH
      ,DEPTH_RX          => LINK_DEPTH
      ,BLOCKING_READ     => false
      ,BLOCKING_WRITE    => false
      )
      port map
      (clk_i             => clk_i
      ,arst_b_i          => sys_arst_b
      ,sbi_ini_i         => target_inis(TARGET_LINK+f)
      ,sbi_tgt_o         => target_tgts(TARGET_LINK+f)
      ,m_axis_tdata_o    => link_tx_ini_o(f).tdata
      ,m_axis_tvalid_o   => link_tx_ini_o(f).tvalid
      ,m_axis_tready_i   => link_tx_tgt_i(f).tready
      ,s_axis_tdata_i    => link_rx_ini_i(f).tdata
      ,s_axis_tvalid_i   => link_rx_ini_i(f).tvalid
      ,s_axis_tready_o   => link_rx_tgt_o(f).tready
      ,fifo_empty_o      => link_empty(f)
      ,fifo_full_o       => open
      );
  end generate gen_link;

  -----------------------------------------------------------------------------
  -- Debug unit : one for all the harts
  -----------------------------------------------------------------------------
  gen_debug : if DEBUG_ENABLE generate
    signal sba_dmem_ini          : dmem_ini_t;
    signal sba_dmem_tgt          : dmem_tgt_t;
  begin
    ins_debug : entity asylum.WardRV_debug
      generic map
      (NB_HART           => NB_HART
      ,IDCODE_VALUE      => x"1B0" & std_logic_vector(to_unsigned(CLUSTER_ID, 8)) & x"001"
      ,TRST_ENABLE       => false
      ,SBA_ENABLE        => true
      )
      port map
      (jtag_ini_i        => jtag_ini_i
      ,jtag_tgt_o        => jtag_tgt_o
      ,clk_i             => clk_i
      ,arst_b_i          => arst_b_i -- Not reset by its own request
      ,hart_rst_b_i      => (NB_HART-1 downto 0 => sys_arst_b)
      ,dbg_hart_req_o    => dbg_hart_reqs
      ,dbg_mem_ini_i     => dbg_mem_inis
      ,dbg_mem_tgt_o     => dbg_mem_tgts
      ,ndmreset_o        => ndmreset
      ,sba_dmem_ini_o    => sba_dmem_ini
      ,sba_dmem_tgt_i    => sba_dmem_tgt
      );

    -- Accesses of the debugger to the bus, one per byte. An access
    -- interrupted by ndmreset starts again after the reset
    ins_sba_dmem2sbi : entity asylum.dmem2sbi
      port map
      (clk_i             => clk_i
      ,arst_b_i          => sys_arst_b
      ,dmem_ini_i        => sba_dmem_ini
      ,dmem_tgt_o        => sba_dmem_tgt
      ,sbi_ini_o         => master_inis(MASTER_DEBUG)
      ,sbi_tgt_i         => master_tgts(MASTER_DEBUG)
      );
  end generate gen_debug;

  gen_debug_b : if not DEBUG_ENABLE generate
    jtag_tgt_o    <= (tdo => jtag_ini_i.tdi, tdo_en => '0');
    ndmreset      <= '0';
    dbg_hart_reqs <= (others => DBG_HART_REQ_NULL);
    dbg_mem_tgts  <= (others => DMEM_TGT_NULL);
  end generate gen_debug_b;

end architecture rtl;
