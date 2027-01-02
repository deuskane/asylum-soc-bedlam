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
-- 2027-01-01  1.1      mrosiere Connectivity cluster
-- 2027-01-01  1.2      mrosiere X and Y of the cluster in the address
-- 2027-01-01  1.3      mrosiere Top level
-- 2027-01-02  1.4      mrosiere Interrupt of the I2C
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
  -- The clusters are on a grid of 16 x 16. An address is :
  --   31:28 X of the cluster
  --   27:24 Y of the cluster
  --   23    1 : global, the cluster at X, Y
  --         0 : local, the cluster of the hart. X and Y are ignored, write 0
  --   22:0  offset in the cluster
  -- The same program runs on every cluster : its variables, its stack and the
  -- registers that give X and Y (csr/cluster_id.hjson) have local addresses
  -----------------------------------------------------------------------------
  constant BEDLAM_XY_WIDTH             : positive      := 4;
  constant BEDLAM_GLOBAL               : natural       := 23; -- Index of the bit
  constant BEDLAM_OFFSET_WIDTH         : positive      := 23;

  -----------------------------------------------------------------------------
  -- Address map of a compute cluster : offset of each target in the cluster
  -----------------------------------------------------------------------------
  -- Block of hart h : BEDLAM_HART_OFFSET + h * 2**BEDLAM_HART_ADDR_WIDTH
  constant BEDLAM_HART_OFFSET          : natural       := 16#20_0000#;
  constant BEDLAM_HART_ADDR_WIDTH      : positive      := 4;
  constant BEDLAM_HART_GIC             : natural       := 16#0#; -- Offset in the block : interrupt controller
  constant BEDLAM_HART_SWIRQ           : natural       := 16#4#; -- Offset in the block : software interrupt

  -- Mailbox of face f : BEDLAM_LINK_OFFSET + f * 2**BEDLAM_LINK_ADDR_WIDTH
  constant BEDLAM_LINK_OFFSET          : natural       := 16#21_0000#;
  constant BEDLAM_LINK_ADDR_WIDTH      : positive      := 4;

  -- Place of the cluster on the grid : X and Y
  constant BEDLAM_ID_OFFSET            : natural       := 16#22_0000#;

  -- RAM shared by the harts of the cluster
  constant BEDLAM_RAM_OFFSET           : natural       := 16#40_0000#;

  -----------------------------------------------------------------------------
  -- Lines of the GIC of each hart
  -----------------------------------------------------------------------------
  constant BEDLAM_COMPUTE_NB_ITS       : positive := 6; -- Lines 5:0 : inputs of the cluster, the same for every hart
  constant BEDLAM_GIC_LINK             : natural  := 6; -- Line  6   : a byte waits in the mailbox of a face, the same for every hart
  constant BEDLAM_GIC_SWIRQ            : natural  := 7; -- Line  7   : software interrupt of the hart

  -----------------------------------------------------------------------------
  -- Address map of a connectivity cluster : offset of each peripheral in the
  -- cluster
  -----------------------------------------------------------------------------
  constant BEDLAM_GPIO_OFFSET          : natural       := 16#00#; -- + 4 * bank
  constant BEDLAM_UART_OFFSET          : natural       := 16#10#;
  constant BEDLAM_SPI_OFFSET           : natural       := 16#20#;
  constant BEDLAM_I2C_OFFSET           : natural       := 16#30#;
  constant BEDLAM_TIMER_OFFSET         : natural       := 16#40#;
  constant BEDLAM_PWM_OFFSET           : natural       := 16#50#;
  constant BEDLAM_CRC_OFFSET           : natural       := 16#60#;
  constant BEDLAM_SPINLOCK_OFFSET      : natural       := 16#70#;

  -----------------------------------------------------------------------------
  -- Interrupt lines of a connectivity cluster (its_o)
  -----------------------------------------------------------------------------
  constant BEDLAM_CONNECTIVITY_NB_ITS  : positive := 5;
  constant BEDLAM_IT_GPIO              : natural  := 0;
  constant BEDLAM_IT_UART              : natural  := 1;
  constant BEDLAM_IT_SPI               : natural  := 2;
  constant BEDLAM_IT_TIMER             : natural  := 3;
  constant BEDLAM_IT_I2C               : natural  := 4;

  -----------------------------------------------------------------------------
  -- Input of a cluster that no other one accesses
  -----------------------------------------------------------------------------
  constant BEDLAM_SBI_INI_NULL         : sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                                   wdata(SBI_DATA_WIDTH   -1 downto 0)) :=
    (cs    => '0'
    ,re    => '0'
    ,we    => '0'
    ,addr  => (BEDLAM_ADDR_WIDTH-1 downto 0 => '0')
    ,wdata => (SBI_DATA_WIDTH   -1 downto 0 => '0'));

  -----------------------------------------------------------------------------
  -- Links : a cluster has four faces. On each face, an AXI-Stream goes to the
  -- neighbor (tx) and another one comes from it (rx).
  -- Neighbors : north Y+1, south Y-1, west X-1, east X+1
  -- ini : from the sender, tgt : from the receiver
  -----------------------------------------------------------------------------
  constant BEDLAM_NB_FACE              : positive := 4;
  constant BEDLAM_NORTH                : natural  := 0;
  constant BEDLAM_SOUTH                : natural  := 1;
  constant BEDLAM_WEST                 : natural  := 2;
  constant BEDLAM_EAST                 : natural  := 3;

  type     bedlam_link_ini_t is record
    tdata                              : std_logic_vector(8-1 downto 0);
    tvalid                             : std_logic;
  end record bedlam_link_ini_t;

  type     bedlam_link_tgt_t is record
    tready                             : std_logic;
  end record bedlam_link_tgt_t;

  type     bedlam_link_inis_t is array (0 to BEDLAM_NB_FACE-1) of bedlam_link_ini_t;
  type     bedlam_link_tgts_t is array (0 to BEDLAM_NB_FACE-1) of bedlam_link_tgt_t;

  -- Inputs of a face without neighbor
  constant BEDLAM_LINK_INI_NULL        : bedlam_link_ini_t := (tdata => (others => '0'), tvalid => '0');
  constant BEDLAM_LINK_TGT_NULL        : bedlam_link_tgt_t := (tready => '0');

-- [COMPONENT_INSERT][BEGIN]
component Bedlam_compute is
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
end component Bedlam_compute;

component Bedlam_connectivity is
  generic
    (CLOCK_FREQ       : positive               := 50_000_000 -- Frequency of clk_i in Hz : reset value of the UART and I2C prescalers
    ;BAUD_RATE        : positive               := 115_200    -- Reset value of the UART baud rate
    ;NB_GPIO          : positive range 1 to 4  := 3          -- Number of GPIO banks, 8 lines each
    ;FIFO_DEPTH       : positive               := 4          -- Depth of each FIFO of the UART, the SPI and the I2C, a power of 2
    );
  port
    (clk_i            : in  std_logic -- Clock of the cluster
    ;arst_b_i         : in  std_logic -- asynchronous reset

    -- Clock of the bus between the clusters (sbi_*). The links are wires, on
    -- the same clock
    ;clk_icn_i        : in  std_logic
    ;arst_b_icn_i     : in  std_logic -- asynchronous reset

    -- From the compute clusters. Every access is for this cluster : only the
    -- offset of the address is decoded
    ;sbi_ini_i        : in  sbi_ini_t(addr (BEDLAM_ADDR_WIDTH-1 downto 0),
                                      wdata(SBI_DATA_WIDTH   -1 downto 0))
    ;sbi_tgt_o        : out sbi_tgt_t(rdata(SBI_DATA_WIDTH   -1 downto 0))

    -- Interrupts to the compute clusters (BEDLAM_IT_*) : levels, registers of clk_i
    ;its_o            : out std_logic_vector(BEDLAM_CONNECTIVITY_NB_ITS-1 downto 0)

    -- Links of the compute clusters, one per face (BEDLAM_NORTH,
    -- ...), that only go through
    ;link_tx_ini_o    : out bedlam_link_inis_t
    ;link_tx_tgt_i    : in  bedlam_link_tgts_t := (others => BEDLAM_LINK_TGT_NULL)
    ;link_rx_ini_i    : in  bedlam_link_inis_t := (others => BEDLAM_LINK_INI_NULL)
    ;link_rx_tgt_o    : out bedlam_link_tgts_t

    -- GPIO : bank b is 8*b+7 downto 8*b, inputs after reset
    ;gpio_i           : in  std_logic_vector(8*NB_GPIO-1 downto 0)
    ;gpio_o           : out std_logic_vector(8*NB_GPIO-1 downto 0)
    ;gpio_oe_o        : out std_logic_vector(8*NB_GPIO-1 downto 0)

    -- UART
    ;uart_tx_o        : out std_logic
    ;uart_rx_i        : in  std_logic
    ;uart_cts_b_i     : in  std_logic -- Clear   To Send (active low)
    ;uart_rts_b_o     : out std_logic -- Request To Send (active low)

    -- SPI master, 4 slaves. io : 0 MOSI, 1 MISO, 2 WP#, 3 HOLD#, or 8 data lines
    ;spi_sclk_o       : out std_logic
    ;spi_sclk_oe_o    : out std_logic
    ;spi_cs_b_o       : out std_logic_vector(4-1 downto 0)
    ;spi_cs_b_oe_o    : out std_logic_vector(4-1 downto 0)
    ;spi_io_i         : in  std_logic_vector(8-1 downto 0)
    ;spi_io_o         : out std_logic_vector(8-1 downto 0)
    ;spi_io_oe_o      : out std_logic_vector(8-1 downto 0)

    -- I2C master and slave, open drain : oe = 1 pulls the line low
    ;i2c_scl_i        : in  std_logic
    ;i2c_scl_o        : out std_logic
    ;i2c_scl_oe_o     : out std_logic
    ;i2c_sda_i        : in  std_logic
    ;i2c_sda_o        : out std_logic
    ;i2c_sda_oe_o     : out std_logic

    -- PWM
    ;pwm_o            : out std_logic
    );
end component Bedlam_connectivity;

component Bedlam_top is
  generic
    (CLOCK_FREQ       : positive               := 50_000_000 -- Frequency of clk_connectivity_i in Hz
    ;BAUD_RATE        : positive               := 115_200    -- UART baud rate after the reset
    ;NB_HART          : positive               := 2          -- Number of harts
    ;RAM_DEPTH        : positive               := 1024       -- Size of the RAM in bytes, a power of 2
    ;NB_GPIO          : positive range 1 to 4  := 3          -- Number of GPIO banks, 8 pins each
    ;FIFO_DEPTH       : positive               := 4          -- Depth of each FIFO of the UART, the SPI and the I2C, a power of 2
    ;DEBUG_ENABLE     : boolean                := false      -- Debug unit of the harts, on the JTAG pins
    ;NB_TRIGGERS      : natural                := 2          -- Hardware breakpoints of each hart (DEBUG_ENABLE)

    -- Options of the harts, the same for all : see WardRV. Compile the program for
    -- the same instruction set
    ;RV32E            : boolean                := false      -- 16 registers instead of 32
    ;ZMMUL            : boolean                := false      -- Multiplications
    ;M                : boolean                := false      -- Multiplications and divisions
    ;C                : boolean                := false      -- Compressed instructions
    ;ALU_WIDTH        : positive               := 32         -- Bits computed by the ALU per cycle, 8 or 32
    ;SHIFT_STEP       : positive               := 32         -- Largest shift per pass of the ALU : 1, 2, 4, 8, 16 or 32, ALU_WIDTH at most
    ;RF_READ_PORTS    : positive               := 2          -- Read ports of the registers, 1 or 2

    ;SIM_RANDOM_INIT  : boolean                := false      -- Simulation only : pseudo-random initial content of the RAM (else 'U')
    );
  port
    -- Clocks, without any relation between them
    (clk_compute_i    : in    std_logic -- Compute cluster : harts, RAM, debug unit
    ;clk_icn_i        : in    std_logic -- Bus between the clusters
    ;clk_connectivity_i : in  std_logic -- Connectivity cluster : peripherals

    ;arst_b_i         : in    std_logic -- asynchronous reset, its end is resynchronized on each clock

    -- GPIO : bank b is 8*b+7 downto 8*b, inputs after the reset
    ;gpio_io          : inout std_logic_vector(8*NB_GPIO-1 downto 0)

    -- UART
    ;uart_tx_o        : out   std_logic
    ;uart_rx_i        : in    std_logic
    ;uart_cts_b_i     : in    std_logic -- Clear   To Send (active low)
    ;uart_rts_b_o     : out   std_logic -- Request To Send (active low)

    -- SPI master, 4 slaves. io : 0 MOSI, 1 MISO, 2 WP#, 3 HOLD#, or 8 data lines
    ;spi_sclk_io      : inout std_logic
    ;spi_cs_b_io      : inout std_logic_vector(4-1 downto 0)
    ;spi_io_io        : inout std_logic_vector(8-1 downto 0)

    -- I2C, open drain : external pull-ups
    ;i2c_scl_io       : inout std_logic
    ;i2c_sda_io       : inout std_logic

    -- PWM
    ;pwm_o            : out   std_logic

    -- JTAG, without TRST* (DEBUG_ENABLE)
    ;jtag_tck_i       : in    std_logic
    ;jtag_tms_i       : in    std_logic
    ;jtag_tdi_i       : in    std_logic
    ;jtag_tdo_io      : inout std_logic -- 'Z' when the TAP does not shift
    );
end component Bedlam_top;

-- [COMPONENT_INSERT][END]

end package Bedlam_pkg;
