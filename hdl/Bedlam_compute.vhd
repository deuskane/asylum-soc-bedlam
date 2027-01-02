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
--              One local bus, one access at a time. An access to another
--              cluster leaves through sbi_ini_o. The other clusters access
--              every target of this one through sbi_ini_i.
--              The cluster is at CLUSTER_X, CLUSTER_Y on the grid : the harts
--              read this place in two registers.
--              A mailbox per face (north, south, west, east) : bytes to and
--              from the neighbor cluster, through AXI-Streams.
--              With DEBUG_ENABLE, one debug unit (one JTAG TAP) for all the
--              harts : hart h of the debugger is hart h of the cluster. It is
--              also a master of the bus : the debugger accesses the
--              bus without the harts, while they run.
--              The cluster has its own clock, clk_i. The bus between the
--              clusters and the links are on clk_icn_i : the crossings are here
--              (sbi_cdc, FIFOs of the mailboxes, synchronizers of the GICs).
-------------------------------------------------------------------------------
-- Copyright (c) 2027
-------------------------------------------------------------------------------
-- Revisions  :
-- Date        Version  Author   Description
-- 2027-01-01  1.0      mrosiere Created
-- 2027-01-01  1.1      mrosiere Debug unit of the cluster (DEBUG_ENABLE)
-- 2027-01-01  1.2      mrosiere Links with the neighbors : one mailbox per face, line 6
--                               of the GIC
-- 2027-01-01  1.3      mrosiere CLUSTER_X, CLUSTER_Y (was CLUSTER_ID) : place of the
--                               cluster, in the addresses and in two registers.
--                               The accesses to the other clusters do not use the
--                               local bus
-- 2027-01-01  1.4      mrosiere Input for the accesses of the other clusters
-- 2027-01-01  1.5      mrosiere ndmreset_o
-- 2027-01-02  1.6      mrosiere Options of the harts : RV32E, ZMMUL, M, C, ALU_WIDTH,
--                               SHIFT_STEP, RF_READ_PORTS
-- 2027-01-02  2.0      mrosiere The bus to the other clusters, the links (clk_icn_i) and
--                               the interrupts are asynchronous to clk_i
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
use     asylum.cluster_id_csr_pkg.all;
use     asylum.Bedlam_pkg.all;

entity Bedlam_compute is
  generic
    (CLUSTER_X        : natural range 0 to 15  := 0     -- Place on the grid : bits 31:28 of the addresses, 15:12 of mhartid
    ;CLUSTER_Y        : natural range 0 to 15  := 0     -- Place on the grid : bits 27:24 of the addresses, 11:8  of mhartid
    ;NB_HART          : positive               := 2     -- Number of harts, 256 at most
    ;RAM_DEPTH        : positive               := 1024  -- Size of the RAM in bytes, a power of 2
    ;LINK_DEPTH       : positive               := 4     -- Depth of the FIFOs of the links, a power of 2
    ;DEBUG_ENABLE     : boolean                := false -- Debug unit of the cluster, 32 harts at most
    ;NB_TRIGGERS      : natural                := 2     -- Hardware breakpoints of each hart (DEBUG_ENABLE)

    -- Options of the harts, the same for all : see WardRV. Compile the program for
    -- the same instruction set
    ;RV32E            : boolean                := false -- 16 registers instead of 32
    ;ZMMUL            : boolean                := false -- Multiplications
    ;M                : boolean                := false -- Multiplications and divisions
    ;C                : boolean                := false -- Compressed instructions
    ;ALU_WIDTH        : positive               := 32    -- Bits computed by the ALU per cycle, 8 or 32
    ;SHIFT_STEP       : positive               := 32    -- Largest shift per pass of the ALU : 1, 2, 4, 8, 16 or 32, ALU_WIDTH at most
    ;RF_READ_PORTS    : positive               := 2     -- Read ports of the registers, 1 or 2

    ;SIM_RANDOM_INIT  : boolean                := false -- Simulation only : pseudo-random initial content of the RAM (else 'U')
    );
  port
    (clk_i            : in  std_logic -- Clock of the cluster
    ;arst_b_i         : in  std_logic -- asynchronous reset

    -- Clock of the bus between the clusters (sbi_*) and of the links (link_*)
    ;clk_icn_i        : in  std_logic
    ;arst_b_icn_i     : in  std_logic -- asynchronous reset

    -- Interrupts of the other clusters : levels from registers of any clock
    ;its_i            : in  std_logic_vector(BEDLAM_COMPUTE_NB_ITS-1 downto 0)

    -- To the other clusters
    ;sbi_ini_o        : out sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                      wdata(SBI_DATA_WIDTH   -1 downto 0))
    ;sbi_tgt_i        : in  sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0))

    -- From the other clusters. Every access is for this cluster : only the
    -- offset of the address is decoded
    ;sbi_ini_i        : in  sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                      wdata(SBI_DATA_WIDTH   -1 downto 0)) := BEDLAM_SBI_INI_NULL
    ;sbi_tgt_o        : out sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0))

    -- Links with the neighbors, one per face (BEDLAM_NORTH, ...). A face
    -- without neighbor stays open
    ;link_tx_ini_o    : out bedlam_link_inis_t
    ;link_tx_tgt_i    : in  bedlam_link_tgts_t := (others => BEDLAM_LINK_TGT_NULL)
    ;link_rx_ini_i    : in  bedlam_link_inis_t := (others => BEDLAM_LINK_INI_NULL)
    ;link_rx_tgt_o    : out bedlam_link_tgts_t

    -- JTAG pins of the debug unit, without TRST*. TDO = TDI without DEBUG_ENABLE
    ;jtag_ini_i       : in  jtag_ini_t := JTAG_INI_NULL
    ;jtag_tgt_o       : out jtag_tgt_t

    -- Reset requested by the debugger, active high, register of clk_i. This
    -- cluster is already reset by it : for what the debugger must also reset
    ;ndmreset_o       : out std_logic
    );
end entity Bedlam_compute;

architecture rtl of Bedlam_compute is

  -- X and Y of the cluster, as in an address
  constant CLUSTER_XY            : std_logic_vector(2*BEDLAM_XY_WIDTH-1 downto 0) := std_logic_vector(to_unsigned(CLUSTER_X, BEDLAM_XY_WIDTH)) &
                                                                                     std_logic_vector(to_unsigned(CLUSTER_Y, BEDLAM_XY_WIDTH));

  -- Targets of the local bus : GIC of each hart, software interrupt of each
  -- hart, mailbox of each face, place of the cluster, RAM
  constant TARGET_GIC            : natural  := 0;
  constant TARGET_SWIRQ          : natural  := NB_HART;
  constant TARGET_LINK           : natural  := 2*NB_HART;
  constant TARGET_ID             : natural  := 2*NB_HART+BEDLAM_NB_FACE;
  constant TARGET_RAM            : natural  := TARGET_ID+1;
  constant NB_TARGET             : positive := TARGET_RAM+1;

  function target_offset return sbi_addrs_t is
    variable ba      : sbi_addrs_t(NB_TARGET-1 downto 0)(BEDLAM_OFFSET_WIDTH-1 downto 0);

    function offset(value : natural) return std_logic_vector is
    begin
      return std_logic_vector(to_unsigned(value, BEDLAM_OFFSET_WIDTH));
    end function offset;
  begin
    for h in 0 to NB_HART-1 loop
      ba(TARGET_GIC  +h)   := offset(BEDLAM_HART_OFFSET + h * 2**BEDLAM_HART_ADDR_WIDTH + BEDLAM_HART_GIC);
      ba(TARGET_SWIRQ+h)   := offset(BEDLAM_HART_OFFSET + h * 2**BEDLAM_HART_ADDR_WIDTH + BEDLAM_HART_SWIRQ);
    end loop;
    for f in 0 to BEDLAM_NB_FACE-1 loop
      ba(TARGET_LINK +f)   := offset(BEDLAM_LINK_OFFSET + f * 2**BEDLAM_LINK_ADDR_WIDTH);
    end loop;
    ba(TARGET_ID)          := offset(BEDLAM_ID_OFFSET);
    ba(TARGET_RAM)         := offset(BEDLAM_RAM_OFFSET);
    return ba;
  end function target_offset;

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
    width(TARGET_ID)        := CLUSTER_ID_ADDR_WIDTH;
    width(TARGET_RAM)       := log2(RAM_DEPTH);
    return width;
  end function target_addr_width;

  -- Masters : harts, and last the debug unit
  constant MASTER_DEBUG          : natural  := NB_HART;
  constant NB_MASTER             : positive := NB_HART + boolean'pos(DEBUG_ENABLE);

  signal   master_inis           : sbi_inis_t(NB_MASTER-1 downto 0)(addr (BEDLAM_ADDR_WIDTH  -1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   master_tgts           : sbi_tgts_t(NB_MASTER-1 downto 0)(rdata(SBI_DATA_WIDTH     -1 downto 0));

  -- Masters, and last the other clusters -> local bus
  constant LOCAL_IN              : natural  := NB_MASTER;
  constant NB_LOCAL              : positive := LOCAL_IN+1;

  signal   local_inis            : sbi_inis_t(NB_LOCAL -1 downto 0)(addr (BEDLAM_OFFSET_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   local_tgts            : sbi_tgts_t(NB_LOCAL -1 downto 0)(rdata(SBI_DATA_WIDTH     -1 downto 0));

  -- Masters -> other clusters
  signal   out_inis              : sbi_inis_t(NB_MASTER-1 downto 0)(addr (BEDLAM_ADDR_WIDTH  -1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   out_tgts              : sbi_tgts_t(NB_MASTER-1 downto 0)(rdata(SBI_DATA_WIDTH     -1 downto 0));

  -- Local bus -> targets
  signal   target_inis           : sbi_inis_t(NB_TARGET-1 downto 0)(addr (BEDLAM_OFFSET_WIDTH-1 downto 0),
                                                                    wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   target_tgts           : sbi_tgts_t(NB_TARGET-1 downto 0)(rdata(SBI_DATA_WIDTH     -1 downto 0));

  -- Other clusters : the same accesses on each side of sbi_cdc
  signal   in_ini                : sbi_ini_t(addr (BEDLAM_OFFSET_WIDTH-1 downto 0), -- clk_icn_i
                                             wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   out_ini               : sbi_ini_t(addr (BEDLAM_ADDR_WIDTH  -1 downto 0), -- clk_i
                                             wdata(SBI_DATA_WIDTH     -1 downto 0));
  signal   out_tgt               : sbi_tgt_t(rdata(SBI_DATA_WIDTH     -1 downto 0));

  signal   id                    : cluster_id_hw2sw_t;

  -- Mailboxes of the faces : nothing to read
  signal   link_empty            : std_logic_vector(0 to BEDLAM_NB_FACE-1);

  -- Reset of the cluster, without its debug unit
  signal   ndmreset              : std_logic; -- Request of the debugger
  signal   sys_arst_b            : std_logic;

  -- Lines of the GIC to synchronize : the inputs of the cluster
  constant GIC_ITS_SYNC          : std_logic_vector(BEDLAM_GIC_SWIRQ downto 0) := (BEDLAM_COMPUTE_NB_ITS-1 downto 0 => '1', others => '0');

  -- Harts <-> debug unit
  signal   dbg_hart_reqs         : dbg_hart_reqs_t(NB_HART-1 downto 0);
  signal   dbg_mem_inis          : dmem_inis_t    (NB_HART-1 downto 0);
  signal   dbg_mem_tgts          : dmem_tgts_t    (NB_HART-1 downto 0);

begin  -- architecture rtl

  sys_arst_b <= arst_b_i and not ndmreset; -- ndmreset is a register of clk_i
  ndmreset_o <= ndmreset;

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
      (HARTID            => x"0000" & CLUSTER_XY & std_logic_vector(to_unsigned(h, 8))
      ,IADDR_WIDTH       => ROM_compute_ADDR_WIDTH
      ,IADDR_ALIGN_BITS  => 2 -- iaddr_o counts words of 32 bits
      ,RV32E             => RV32E
      ,ZMMUL             => ZMMUL
      ,M                 => M
      ,C                 => C
      ,ALU_WIDTH         => ALU_WIDTH
      ,SHIFT_STEP        => SHIFT_STEP
      ,RF_READ_PORTS     => RF_READ_PORTS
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
      ,ITS_SYNC_ENABLE   => GIC_ITS_SYNC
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
  -- An access goes to the local bus or to the other clusters
  -----------------------------------------------------------------------------
  gen_master : for m in 0 to NB_MASTER-1 generate
    signal is_local              : std_logic;
  begin
    is_local            <= '1' when master_inis(m).addr(BEDLAM_GLOBAL) = '0' or
                                    master_inis(m).addr(BEDLAM_ADDR_WIDTH-1 downto BEDLAM_ADDR_WIDTH-CLUSTER_XY'length) = CLUSTER_XY else
                           '0';

    local_inis(m).cs    <= master_inis(m).cs and is_local;
    local_inis(m).re    <= master_inis(m).re;
    local_inis(m).we    <= master_inis(m).we;
    local_inis(m).addr  <= master_inis(m).addr(BEDLAM_OFFSET_WIDTH-1 downto 0);
    local_inis(m).wdata <= master_inis(m).wdata;

    out_inis(m).cs      <= master_inis(m).cs and not is_local;
    out_inis(m).re      <= master_inis(m).re;
    out_inis(m).we      <= master_inis(m).we;
    out_inis(m).addr    <= master_inis(m).addr;
    out_inis(m).wdata   <= master_inis(m).wdata;

    master_tgts(m)      <= local_tgts(m) when is_local = '1' else
                           out_tgts  (m);
  end generate gen_master;

  -----------------------------------------------------------------------------
  -- From the other clusters : clk_icn_i -> clk_i
  -----------------------------------------------------------------------------
  in_ini.cs    <= sbi_ini_i.cs;
  in_ini.re    <= sbi_ini_i.re;
  in_ini.we    <= sbi_ini_i.we;
  in_ini.addr  <= sbi_ini_i.addr(BEDLAM_OFFSET_WIDTH-1 downto 0);
  in_ini.wdata <= sbi_ini_i.wdata;

  ins_in_cdc : sbi_cdc
    generic map
    (NAME                   => "IN_COMPUTE"
    )
    port map
    (s_clk_i                => clk_icn_i
    ,s_arst_b_i             => arst_b_icn_i
    ,s_sbi_ini_i            => in_ini
    ,s_sbi_tgt_o            => sbi_tgt_o
    ,m_clk_i                => clk_i
    ,m_arst_b_i             => sys_arst_b
    ,m_sbi_ini_o            => local_inis(LOCAL_IN)
    ,m_sbi_tgt_i            => local_tgts(LOCAL_IN)
    );

  -----------------------------------------------------------------------------
  -- Local bus. Round-robin : every master gets its turn, whatever the accesses
  -- of the others. Its internal default slave answers the offsets without
  -- target (reads 0)
  -----------------------------------------------------------------------------
  ins_icn : sbi_icn
    generic map
    (NAME                   => "ICN_COMPUTE"
    ,NB_MASTER              => NB_LOCAL
    ,MASTER_SEL             => "roundrobin"
    ,NB_TARGET              => NB_TARGET
    ,TARGET_SEL             => "or"
    ,TARGET_ID              => target_offset
    ,TARGET_ADDR_WIDTH      => target_addr_width
    ,TARGET_ADDR_ENCODING   => "binary"
    ,INTERNAL_DEFAULT_SLAVE => true
    )
    port map
    (clk_i                  => clk_i
    ,cke_i                  => '1'
    ,arst_b_i               => sys_arst_b
    ,sbi_inis_i             => local_inis
    ,sbi_tgts_o             => local_tgts
    ,sbi_inis_o             => target_inis
    ,sbi_tgts_i             => target_tgts
    );

  -----------------------------------------------------------------------------
  -- To the other clusters, one access at a time. Not through the local bus :
  -- two clusters that access each other would both keep their local bus, and
  -- wait for the one of the other forever. Then clk_i -> clk_icn_i
  -----------------------------------------------------------------------------
  ins_out : sbi_icn_mux_mst
    generic map
    (NAME                   => "OUT_COMPUTE"
    ,NB_MASTER              => NB_MASTER
    ,MASTER_SEL             => "roundrobin"
    )
    port map
    (clk_i                  => clk_i
    ,cke_i                  => '1'
    ,arst_b_i               => sys_arst_b
    ,sbi_inis_i             => out_inis
    ,sbi_tgts_o             => out_tgts
    ,sbi_ini_o              => out_ini
    ,sbi_tgt_i              => out_tgt
    );

  ins_out_cdc : sbi_cdc
    generic map
    (NAME                   => "OUT_COMPUTE"
    )
    port map
    (s_clk_i                => clk_i
    ,s_arst_b_i             => sys_arst_b
    ,s_sbi_ini_i            => out_ini
    ,s_sbi_tgt_o            => out_tgt
    ,m_clk_i                => clk_icn_i
    ,m_arst_b_i             => arst_b_icn_i
    ,m_sbi_ini_o            => sbi_ini_o
    ,m_sbi_tgt_i            => sbi_tgt_i
    );

  -----------------------------------------------------------------------------
  -- Place of the cluster on the grid
  -----------------------------------------------------------------------------
  ins_id : cluster_id_registers
    generic map
    (MODULE_NAME       => "ID"
    )
    port map
    (clk_i             => clk_i
    ,arst_b_i          => sys_arst_b
    ,sbi_ini_i         => target_inis(TARGET_ID)
    ,sbi_tgt_o         => target_tgts(TARGET_ID)
    ,sw2hw_o           => open
    ,hw2sw_i           => id
    );

  id.x <= (we => '0', value => CLUSTER_XY(2*BEDLAM_XY_WIDTH-1 downto BEDLAM_XY_WIDTH));
  id.y <= (we => '0', value => CLUSTER_XY(  BEDLAM_XY_WIDTH-1 downto 0));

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
  -- not read cannot stop the bus. Their FIFOs are between clk_i and clk_icn_i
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
      ,axis_clk_i        => clk_icn_i
      ,axis_arst_b_i     => arst_b_icn_i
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
      ,IDCODE_VALUE      => x"1B0" & CLUSTER_XY & x"001"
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
