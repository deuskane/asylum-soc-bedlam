<!-- README model: https://github.com/deuskane/asylum-project/blob/main/doc/readme-model.md -->
[![Version](https://img.shields.io/github/v/tag/deuskane/asylum-soc-bedlam?filter=asylum-soc-Bedlam-*&label=version&color=blue)](https://github.com/deuskane/asylum-soc-bedlam/tags)
[![License](https://img.shields.io/github/license/deuskane/asylum-soc-bedlam)](LICENSE)

[![CI](https://github.com/deuskane/asylum-soc-bedlam/actions/workflows/ci.yml/badge.svg)](https://github.com/deuskane/asylum-soc-bedlam/actions/workflows/ci.yml)
[![lint](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-soc-bedlam%2Fbadges%2Flint.json)](https://github.com/deuskane/asylum-soc-bedlam/actions/workflows/ci.yml)
[![sim](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdeuskane%2Fasylum-soc-bedlam%2Fbadges%2Fsim.json)](https://github.com/deuskane/asylum-soc-bedlam/actions/workflows/ci.yml)

# Bedlam

**A multiprocessor SoC in VHDL, made of clusters: RISC-V harts that share a RAM on one side, peripherals on the other.**

Part of the [Asylum project](https://github.com/deuskane/asylum-project), a collection of small IP cores, written to be read and learned from.

> [!NOTE]
> Work in progress: the top level works in simulation. It has not run on a board yet.

## Table of Contents

1. [Overview](#overview)
2. [Features](#features)
3. [Block Diagram](#block-diagram)
4. [Getting Started](#getting-started)
5. [Hardware Interfaces](#hardware-interfaces)
6. [Configuration](#configuration)
7. [Resources](#resources)
8. [Theory of Operation](#theory-of-operation)
9. [Registers](#registers)
10. [Programmer's Guide](#programmers-guide)
11. [Design Verification](#design-verification)
12. [Dependencies and Related IPs](#dependencies-and-related-ips)
13. [License](#license)

## Overview

Bedlam is built from two kinds of clusters. A **compute cluster** has several [WardRV](https://github.com/deuskane/asylum-processor-WardRV) harts, their interrupt controllers and a RAM that they share. A **connectivity cluster** has the peripherals: UART, SPI, I2C, timer... Each cluster has its own interconnect, and the harts reach the peripherals and the other clusters through one bus with 32-bit addresses. The compute clusters also talk to each other through **links**: each cluster has one on each of its four faces, north, south, west and east. The clusters are on a grid, and an address starts with the place of the cluster: X, then Y. Each cluster has its own clock, and the bus and the links between the clusters another one. The top level, `Bedlam_top`, has one cluster of each kind. For a smaller SoC, complete and on a board, see [PicoSoC](https://github.com/deuskane/asylum-soc-picosoc).

## Features

- One or several WardRV harts per compute cluster: RV32I or RV32E, with the optional extensions M, Zmmul and C, and a smaller or faster ALU
- One RAM shared by the harts, one stack per hart
- One interrupt controller per hart: each hart chooses its interrupts
- Software interrupts: a hart interrupts another one, also in another cluster
- 32-bit addresses: X and Y of the cluster on a grid of 16 x 16, then 8 MB for each cluster
- 8-bit data: a 32-bit access takes four transfers
- Globally asynchronous, locally synchronous (GALS): one clock per cluster, one for the bus and the links between them, without any relation
- Links with the four neighbor clusters: one mailbox per face, and an interrupt when a byte arrives
- Optional debug unit, one for all the harts of the cluster: GDB shows one thread per hart
- The debugger reads and writes the memory and the registers while the harts run
- The same program for every hart of every cluster: it reads its number in `mhartid`, and the place of its cluster in two registers
- A top level ready for a chip or an FPGA: two clusters, the bus between them, the resets and the pads
- Peripherals in their own cluster: GPIO, UART, SPI, I2C, timer, PWM, CRC, and spinlocks to share them between the harts

## Block Diagram

Top level:

```mermaid
flowchart LR
  RESET["arst_b_i"] --> SYNC["One synchronizer per clock"]
  JTAG["JTAG pins"] --> COMPUTE["Compute cluster<br>X = 1, Y = 0<br>clk_1_0_i"]
  COMPUTE --> ICN["Bus between the clusters<br>clk_icn_i"] --> CONN["Connectivity cluster<br>X = 0, Y = 0<br>clk_0_0_i"]
  CONN -- interrupts --> COMPUTE
  CONN <--> PADS["Pads"] <--> PINS["GPIO, SPI, I2C"]
  CONN <--> PINS2["UART, PWM"]
```

Compute cluster:

```mermaid
flowchart TB
  subgraph hart["Hart h, repeated NB_HART times"]
    ROM["ROM"] --> CPU["WardRV"]
    GIC["GIC"] -- interrupt --> CPU
    SWIRQ["Software interrupt"] -- line 7 --> GIC
  end
  ITS["its_i"] -- "lines 5 to 0, synchronized" --> GIC
  LINK["Mailbox of each face"] -- line 6 --> GIC
  DEBUG["Debug unit (DEBUG_ENABLE)"] -- "halt, resume" --> CPU
  JTAG["JTAG pins"] --> DEBUG
  CPU --> ICN["Local bus"]
  DEBUG -- "memory access" --> ICN
  ICN --> GIC
  ICN --> SWIRQ
  ICN --> RAM["RAM"]
  ICN --> LINK <--> FACES["Links: north, south, west, east"]
  ICN --> ID["X and Y of the cluster"]
  IN["sbi_ini_i: from the other clusters"] --> INCDC["sbi_cdc"] --> ICN
  CPU --> OUTCDC["sbi_cdc"] --> OUT["sbi_ini_o: to the other clusters"]
  DEBUG --> OUTCDC
```

Connectivity cluster:

```mermaid
flowchart LR
  BUS["sbi_ini_i: compute clusters"] --> CDC["sbi_cdc"] --> ICN["Interconnect"]
  ICN --> GPIO["GPIO, NB_GPIO banks"] --> PINS["Pins"]
  ICN --> UART["UART"] --> PINS
  ICN --> SPI["SPI"] --> PINS
  ICN --> I2C["I2C"] --> PINS
  ICN --> PWM["PWM"] --> PINS
  ICN --> TIMER["Timer"]
  ICN --> CRC["CRC"]
  ICN --> SPINLOCK["Spinlock"]
  GPIO & UART & SPI & I2C & TIMER -- interrupt --> ITS["its_o"]
```

Links: a compute cluster ends them in its mailboxes, a connectivity cluster lets them through. Here, A and B are neighbors, and C and D too:

```mermaid
flowchart TB
  A["Compute A"]
  C["Compute C"]
  D["Compute D"]
  B["Compute B"]
  A <-- "A south" --> N
  W <-- "C east" --> C
  E <-- "D west" --> D
  B <-- "B north" --> S
  subgraph P["Connectivity cluster"]
    N["north"] <--> S["south"]
    W["west"] <--> E["east"]
  end
```

## Getting Started

Setup of FuseSoC and of the tools: [using an Asylum IP](https://github.com/deuskane/asylum-project/blob/main/doc/using-an-ip.md). Then:

```bash
make help                   # the targets
make sim_top_2h_hello       # compile esw/demo/hello.c, each hart writes a line on the UART
make sim_compute_2h_boot    # compile esw/test/test_boot.c, simulate it on 2 harts
make sim_connectivity_uart  # the UART of the connectivity cluster
```

On a board, start from `Bedlam_top` ([hdl/Bedlam_top.vhd](hdl/Bedlam_top.vhd)): its ports are pins. To use a cluster in another design, add `asylum:soc:Bedlam` to the `depend` list of your core, generate the entity `ROM_compute` as `gen_esw` does in [Bedlam.core](Bedlam.core), then instantiate `Bedlam_compute`:

```vhdl
library asylum;
use     asylum.Bedlam_pkg.all;

  ins_compute : Bedlam_compute
    generic map
    ( CLUSTER_X       => 1                -- place on the grid
     ,CLUSTER_Y       => 2
     ,NB_HART         => 2                -- the program is compiled with -DNB_HART=2
    )
    port map
    ( clk_i           => clk              -- clock of this cluster
     ,arst_b_i        => arst_b           -- released on clk
     ,clk_icn_i       => clk_icn          -- clock of the sbi_* and link_* ports
     ,arst_b_icn_i    => arst_b_icn       -- released on clk_icn
     ,its_i           => its              -- (5 downto 0)
     ,sbi_ini_o       => sbi_ini          -- 32 address bits, 8-bit data
     ,sbi_tgt_i       => sbi_tgt
     ,sbi_ini_i       => sbi_in_ini       -- accesses of the other clusters, can stay open
     ,sbi_tgt_o       => sbi_in_tgt
     ,link_tx_ini_o   => tx_ini           -- a link without neighbor: open
     ,link_tx_tgt_i   => tx_tgt
     ,link_rx_ini_i   => rx_ini
     ,link_rx_tgt_o   => rx_tgt
     ,jtag_tgt_o      => open             -- with DEBUG_ENABLE: the JTAG pins
     ,ndmreset_o      => open             -- with DEBUG_ENABLE: reset for the other clusters
    );
```

## Hardware Interfaces

Top level: **`Bedlam_top`** ([hdl/Bedlam_top.vhd](hdl/Bedlam_top.vhd)). An `inout` pin has its tri-state buffer inside.

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Clocks | `clk_0_0_i` | in | std_logic | Clock of the cluster X = 0, Y = 0: connectivity, `CLOCK_FREQ` |
| | `clk_1_0_i` | in | std_logic | Clock of the cluster X = 1, Y = 0: compute |
| | `clk_icn_i` | in | std_logic | Clock of the bus between the clusters |
| Reset | `arst_b_i` | in | std_logic | Asynchronous reset, active low. Its end is resynchronized on each clock: it can come at any time. At least 5 cycles of the slowest clock |
| GPIO | `gpio_io` | inout | std_logic_vector(8*NB_GPIO-1 downto 0) | Bank b is `8*b+7 downto 8*b`. Inputs after the reset |
| UART | `uart_tx_o`, `uart_rx_i` | out, in | std_logic | Data |
| | `uart_cts_b_i`, `uart_rts_b_o` | in, out | std_logic | Flow control, active low. If the cable has no CTS#, put `uart_cts_b_i` at 0: otherwise nothing is sent |
| SPI | `spi_sclk_io` | inout | std_logic | Clock |
| | `spi_cs_b_io` | inout | std_logic_vector(3 downto 0) | Chip selects, active low |
| | `spi_io_io` | inout | std_logic_vector(7 downto 0) | 0 MOSI, 1 MISO, 2 WP#, 3 HOLD#, or the 2, 4 or 8 data lines |
| I2C | `i2c_scl_io`, `i2c_sda_io` | inout | std_logic | Clock, data. Open drain: put pull-ups on the board |
| PWM | `pwm_o` | out | std_logic | PWM |
| JTAG | `jtag_tck_i`, `jtag_tms_i`, `jtag_tdi_i` | in | std_logic | TCK below the frequency of `clk_1_0_i` / 8. Without debugger: TCK at 0, TMS at 1 |
| | `jtag_tdo_io` | inout | std_logic | `'Z'` outside of a scan, and always without `DEBUG_ENABLE` |

Compute cluster: **`Bedlam_compute`** ([hdl/Bedlam_compute.vhd](hdl/Bedlam_compute.vhd)).

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Cluster | `clk_i` | in | std_logic | Clock of the cluster |
| | `arst_b_i` | in | std_logic | Asynchronous reset, active low. Its end is synchronous to `clk_i` |
| Between the clusters | `clk_icn_i` | in | std_logic | Clock of the ports `sbi_*` and `link_*`, the same for all the clusters |
| | `arst_b_icn_i` | in | std_logic | Asynchronous reset, active low. Its end is synchronous to `clk_icn_i` |
| Interrupt | `its_i` | in | std_logic_vector(5 downto 0) | Interrupts of the other clusters, active high. Every hart receives them. Any clock: a level of at least 2 cycles of `clk_i`, from a register |
| Bus | `sbi_ini_o` | out | sbi_ini_t | SBI requests to the other clusters: 32 address bits, 8-bit data |
| | `sbi_tgt_i` | in | sbi_tgt_t | SBI response. Every address must be answered, otherwise the harts wait forever |
| | `sbi_ini_i` | in | sbi_ini_t | SBI requests of the other clusters. Only the offset is decoded: send only the accesses for this cluster. Can stay open |
| | `sbi_tgt_o` | out | sbi_tgt_t | SBI response |
| Links | `link_tx_ini_o`, `link_tx_tgt_i` | out, in | bedlam_link_inis_t, bedlam_link_tgts_t | AXI-Stream to the neighbor of each face: `tdata` and `tvalid`, `tready`. Index: `BEDLAM_NORTH`, `BEDLAM_SOUTH`, `BEDLAM_WEST`, `BEDLAM_EAST` |
| | `link_rx_ini_i`, `link_rx_tgt_o` | in, out | bedlam_link_inis_t, bedlam_link_tgts_t | AXI-Stream from the neighbor of each face. Without neighbor, both inputs stay open |
| JTAG | `jtag_ini_i` | in | jtag_ini_t | TCK, TMS, TDI. TRST* is not used. Can stay open without `DEBUG_ENABLE` |
| | `jtag_tgt_o` | out | jtag_tgt_t | TDO and its output enable. Without `DEBUG_ENABLE`, TDO = TDI: the cluster is a wire in the JTAG chain |
| | `ndmreset_o` | out | std_logic | Reset by the debugger, active high, synchronous to `clk_i`: for what must be reset with this cluster |

Connectivity cluster: **`Bedlam_connectivity`** ([hdl/Bedlam_connectivity.vhd](hdl/Bedlam_connectivity.vhd)). The pins have no tri-state buffer: each output has its output enable, active high.

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Cluster | `clk_i` | in | std_logic | Clock of the cluster |
| | `arst_b_i` | in | std_logic | Asynchronous reset, active low. Its end is synchronous to `clk_i` |
| Between the clusters | `clk_icn_i` | in | std_logic | Clock of the ports `sbi_*` and `link_*`, the same for all the clusters |
| | `arst_b_icn_i` | in | std_logic | Asynchronous reset, active low. Its end is synchronous to `clk_icn_i` |
| Bus | `sbi_ini_i` | in | sbi_ini_t | SBI requests of the compute clusters. Only the offset is decoded: send only the accesses for this cluster |
| | `sbi_tgt_o` | out | sbi_tgt_t | SBI response |
| Interrupt | `its_o` | out | std_logic_vector(4 downto 0) | [Interrupt lines](#peripherals-and-interrupts), active high, registers of `clk_i` |
| Links | `link_tx_ini_o`, `link_tx_tgt_i` | out, in | bedlam_link_inis_t, bedlam_link_tgts_t | AXI-Stream to the neighbor of each face: `tdata` and `tvalid`, `tready`. Index: `BEDLAM_NORTH`, `BEDLAM_SOUTH`, `BEDLAM_WEST`, `BEDLAM_EAST` |
| | `link_rx_ini_i`, `link_rx_tgt_o` | in, out | bedlam_link_inis_t, bedlam_link_tgts_t | AXI-Stream from the neighbor of each face: it leaves on the opposite face, without register |
| GPIO | `gpio_i`, `gpio_o`, `gpio_oe_o` | in, out, out | std_logic_vector(8*NB_GPIO-1 downto 0) | Bank b is `8*b+7 downto 8*b`. Inputs after the reset |
| UART | `uart_tx_o`, `uart_rx_i` | out, in | std_logic | Data |
| | `uart_cts_b_i`, `uart_rts_b_o` | in, out | std_logic | Flow control, active low |
| SPI | `spi_sclk_o`, `spi_sclk_oe_o` | out | std_logic | Clock |
| | `spi_cs_b_o`, `spi_cs_b_oe_o` | out | std_logic_vector(3 downto 0) | Chip selects, active low |
| | `spi_io_i`, `spi_io_o`, `spi_io_oe_o` | in, out, out | std_logic_vector(7 downto 0) | 0 MOSI, 1 MISO, 2 WP#, 3 HOLD#, or the 2, 4 or 8 data lines |
| I2C | `i2c_scl_i`, `i2c_scl_o`, `i2c_scl_oe_o` | in, out, out | std_logic | Clock, open drain |
| | `i2c_sda_i`, `i2c_sda_o`, `i2c_sda_oe_o` | in, out, out | std_logic | Data, open drain |
| PWM | `pwm_o` | out | std_logic | PWM |

## Configuration

`Bedlam_top`: `NB_HART`, `RAM_DEPTH`, `DEBUG_ENABLE`, `NB_TRIGGERS`, `SIM_RANDOM_INIT` and the options of the harts go to the compute cluster, `CLOCK_FREQ`, `BAUD_RATE`, `NB_GPIO` and `FIFO_DEPTH` to the connectivity cluster. Same types and same default values as below.

`Bedlam_compute`:

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `CLUSTER_X` | natural | `0` | Place of the cluster on the grid, 0 to 15: bits 31:28 of its addresses, bits 15:12 of `mhartid` |
| `CLUSTER_Y` | natural | `0` | Place of the cluster on the grid, 0 to 15: bits 27:24 of its addresses, bits 11:8 of `mhartid` |
| `NB_HART` | positive | `2` | Number of harts. Simulated with 1, 2 and 4 |
| `RAM_DEPTH` | positive | `1024` | Bytes of the RAM, a power of 2. Another size: also `_ram_size` of [link.ld](esw/system/link.ld) |
| `LINK_DEPTH` | positive | `4` | Depth of each FIFO of the mailboxes of the links, a power of 2 |
| `DEBUG_ENABLE` | boolean | `false` | Debug unit of the cluster. 32 harts at most |
| `NB_TRIGGERS` | natural | `2` | Hardware breakpoints of each hart, with `DEBUG_ENABLE` |
| `RV32E` | boolean | `false` | 16 registers instead of 32 |
| `ZMMUL` | boolean | `false` | Multiplications |
| `M` | boolean | `false` | Multiplications and divisions |
| `C` | boolean | `false` | Compressed instructions: a smaller program |
| `ALU_WIDTH` | positive | `32` | Bits computed by the ALU per cycle, 8 or 32. 8: smaller harts, about 3 times more cycles |
| `SHIFT_STEP` | positive | `32` | Largest shift per pass of the ALU: 1, 2, 4, 8, 16 or 32, limited to `ALU_WIDTH` |
| `RF_READ_PORTS` | positive | `2` | Read ports of the registers, 1 or 2 |
| `SIM_RANDOM_INIT` | boolean | `false` | Simulation only: random content of the RAM at the start, otherwise `'U'` |

The options from `RV32E` to `RF_READ_PORTS` are those of [WardRV](https://github.com/deuskane/asylum-processor-WardRV#configuration), the same for all the harts of the cluster. `RV32E`, `ZMMUL`, `M` and `C` change the instruction set: [compile the program for it](#instruction-set). With `RV32E`, a program compiled for RV32I gives wrong results, without exception.

`Bedlam_connectivity`:

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `CLOCK_FREQ` | positive | `50_000_000` | Frequency of the clock of this cluster in Hz, 102 MHz at most: for the speed of the UART and of the I2C (100 kHz) after the reset |
| `BAUD_RATE` | positive | `115_200` | Speed of the UART after the reset |
| `NB_GPIO` | positive | `3` | Number of GPIO banks, 1 to 4, of 8 pins each |
| `FIFO_DEPTH` | positive | `4` | Depth of each FIFO of the UART, the SPI and the I2C, a power of 2 |

## Resources

Not measured yet.

## Theory of Operation

| File | Unit | Role |
|------|------|------|
| [hdl/Bedlam_pkg.vhd](hdl/Bedlam_pkg.vhd) | `Bedlam_pkg` | Address map, interrupt lines, components |
| [hdl/Bedlam_top.vhd](hdl/Bedlam_top.vhd) | `Bedlam_top` | Top level: two clusters, bus, resets, pads |
| [hdl/Bedlam_compute.vhd](hdl/Bedlam_compute.vhd) | `Bedlam_compute` | Compute cluster |
| [hdl/Bedlam_connectivity.vhd](hdl/Bedlam_connectivity.vhd) | `Bedlam_connectivity` | Connectivity cluster |

### Addresses

| Bits | Field |
|------|-------|
| 31:28 | X of the cluster |
| 27:24 | Y of the cluster |
| 23 | 1: global address, the cluster at X, Y<br>0: local address, the cluster of the hart. X and Y are ignored, write 0 |
| 22:0 | Offset in the cluster |

North is Y + 1, south Y - 1, east X + 1 and west X - 1.

The same program runs on every cluster, at any place: its variables, its stack and the registers of its cluster have local addresses. It reads X and Y in two registers, then computes the addresses in the other clusters. In the cluster (1, 2), the harts see their RAM at `0x0040_0000`, and every cluster sees it at `0x12C0_0000`.

### Top level

The connectivity cluster is at (0, 0), the compute cluster at (1, 0): the global addresses of the peripherals start at `0x0080_0000`. [esw/include/top.h](esw/include/top.h) gives the address of each peripheral. The bus between the clusters answers the accesses to the other places of the grid: a read gives 0, a write is ignored.

The lines 0 to 4 of `its_o` go to the lines 0 to 4 of `its_i`: every hart receives the [interrupts of the peripherals](#peripherals-and-interrupts), and chooses them in its GIC. There is only one compute cluster, so the links stay open.

To add a cluster, give it a place on the grid, add it to the targets of the bus, and for a compute cluster to the masters too: [tb_Bedlam_mesh.vhd](sim/mesh/tb_Bedlam_mesh.vhd) connects five of them.

### Clocks

| Clock | In `Bedlam_top` | What it drives |
|-------|-----------------|----------------|
| `clk_i` of each cluster | `clk_<x>_<y>_i`: `clk_0_0_i`, `clk_1_0_i` | The whole cluster, its debug unit included |
| `clk_icn_i` | `clk_icn_i` | The bus between the clusters, the links between the mailboxes |

The clocks have no relation: each one can have any frequency. Every crossing is inside a cluster, so what is between the clusters has one clock only:

| Crossing | Where | How |
|----------|-------|-----|
| Bus | `sbi_ini_o` and `sbi_ini_i` of a compute cluster, `sbi_ini_i` of a connectivity cluster | [`sbi_cdc`](https://github.com/deuskane/asylum-infrastructure_icn#clock-domain-crossing), a handshake |
| Links | [Mailbox](https://github.com/deuskane/asylum-system-mailbox#two-clocks) of each face | Asynchronous FIFOs |
| Interrupts | `its_o`, then the GIC of each hart | A register, then a synchronizer |

- **Time of an access**: each `sbi_cdc` adds 4 to 5 cycles of each of its two clocks. An access from a compute cluster to a peripheral crosses two of them.
- **Interrupts**: a hart that clears an interrupt in a peripheral gets the end of its access after the line has gone back to 0. The handler does not run twice.
- **Resets**: each clock has its own reset. A cluster can be reset alone: its accesses to the others end normally, and an access to it waits for the end of the reset. This access keeps the bus between the clusters in the meantime.

> [!IMPORTANT]
> Timing constraints: declare the clocks as asynchronous, and limit the delay of the paths between them, as explained for [`sbi_cdc`](https://github.com/deuskane/asylum-infrastructure_icn#clock-domain-crossing) and for the [mailbox](https://github.com/deuskane/asylum-system-mailbox#two-clocks).

### Compute cluster

| Offset | Size | Target |
|--------|------|--------|
| `0x20_0000` + h * `0x10` | 2 B | [GIC](https://github.com/deuskane/asylum-system-gic) of hart h |
| `0x20_0004` + h * `0x10` | 4 B | Software interrupt of hart h: a [GPIO](https://github.com/deuskane/asylum-component-gpio) of 1 bit |
| `0x21_0000` + f * `0x10` | 2 B | [Mailbox](https://github.com/deuskane/asylum-system-mailbox) of face f: 0 north, 1 south, 2 west, 3 east |
| `0x22_0000` | 2 B | X, then Y of the cluster |
| `0x40_0000` | 1 KB | RAM |
| Others | | Nothing: a read gives 0, a write is ignored |

The local address of a target is its offset. Its global address is `0xXY80_0000` + offset.

The ROM is not on the bus: a hart only reads its instructions in it, from the address 0.

### Accesses between clusters

An access to another cluster leaves through `sbi_ini_o` and enters the other one through `sbi_ini_i`. It reaches every target of the table: a hart can write in the RAM of another cluster, and interrupt its harts.

These accesses do not use the local bus of the cluster that they leave. Otherwise, two clusters that access each other would block: each one would keep its bus and wait for the other one.

> [!IMPORTANT]
> Hart 0 clears `.bss` at the start: a write that comes before is lost. Before you write in the RAM of another cluster, wait for a first byte from it, on a link or in your RAM.

### Peripherals and interrupts

The peripherals are the other Asylum IPs, without any change: the cluster only adds an interconnect, which gives to each one its addresses. A peripheral is at the X and Y of the cluster, then this offset: in the cluster (0, 0), the UART is at `0x0080_0010`.

| Offset | Peripheral | Line of `its_o` |
|---------|------------|-----------------|
| `0x00_0000` + b * `0x4` | [GPIO](https://github.com/deuskane/asylum-component-gpio) bank b | 0, common to the banks, on both edges of the inputs |
| `0x00_0010` | [UART](https://github.com/deuskane/asylum-communication-uart) | 1 |
| `0x00_0020` | [SPI](https://github.com/deuskane/asylum-communication-spi) | 2 |
| `0x00_0030` | [I2C](https://github.com/deuskane/asylum-communication-i2c) | 4 |
| `0x00_0040` | [Timer](https://github.com/deuskane/asylum-component-timer) | 3 |
| `0x00_0050` | [PWM](https://github.com/deuskane/asylum-component-pwm) | |
| `0x00_0060` | [CRC](https://github.com/deuskane/asylum-component-crc): CRC-16 of Modbus | |
| `0x00_0070` | [Spinlock](https://github.com/deuskane/asylum-system-spinlock) | |
| Others | Nothing: a read gives 0, a write is ignored | |

Two harts that use the same peripheral must first take a lock of the spinlock: a read takes the lock and says if it was free, in one access.

### Links

On each face, a [mailbox](https://github.com/deuskane/asylum-system-mailbox) gives the bytes written by the harts to the neighbor, and keeps the bytes of the neighbor until a hart reads them. Between two compute clusters, a link holds `2 * LINK_DEPTH` bytes in each direction, then `full = 1`: no byte is lost if the software reads `status` before each access.

An access to a mailbox never waits: a neighbor that does not read cannot stop the bus. A write to a full mailbox is dropped.

A connectivity cluster only connects its opposite faces: north with south, west with east. The two compute clusters on each side are neighbors, as if it was not there. The links do not reach the peripherals, which are on the bus.

Only the neighbors are connected: to reach another cluster, the software of the clusters in between must forward the bytes.

### Shared bus

The local bus serves one access at a time, each hart in its turn (round-robin), and the debug unit and the other clusters as two more harts. The bus has 8 data bits: a 16-bit or 32-bit access is a sequence of bytes, and another hart can come in between. **Only the accesses of 8 bits are atomic.**

### Start

After a power-up, the content of the RAM is unknown. Hart 0 clears `.bss`, and the other harts wait. They cannot wait for a flag in the RAM, so they read their software interrupt register, which is 0 after the reset: hart 0 writes 1 in it to release them. Then every hart calls `main` ([esw/system/start.S](esw/system/start.S)).

### Debug

With `DEBUG_ENABLE`, the cluster has one [debug unit](https://github.com/deuskane/asylum-processor-WardRV/blob/main/doc/debug-unit.md) for all its harts: one JTAG TAP, with the IDCODE `0x1B0xy001` where `x` is `CLUSTER_X` and `y` is `CLUSTER_Y`. The debugger halts, resumes and reads each hart separately.

The debug unit is also a master of the bus (System Bus Access): the debugger reads and writes the RAM and the registers of its cluster and of the other ones, while the harts run or not. It does not see the ROM, as the harts. An access of 16 or 32 bits is a sequence of bytes: a hart can change the variable in between.

A reset by the debugger restarts the whole cluster, except its debug unit: harts, interrupt controllers, software interrupts, mailboxes of the links, interconnect. The bytes that were in these mailboxes are lost. An access of the debugger during this reset waits for its end. The RAM keeps its content. The other clusters are not reset, except if they use `ndmreset_o`: in `Bedlam_top`, the bus and the peripherals are reset too, so the program finds its locks free and its pins as after a power-up.

## Registers

| Register | Offset | Access | Description |
|----------|--------|--------|-------------|
| `x` | `0x0` | read only | X of the cluster, 0 to 15 |
| `y` | `0x1` | read only | Y of the cluster, 0 to 15 |

These two registers are generated from [hdl/csr/cluster_id.hjson](hdl/csr/cluster_id.hjson). For the other ones, see the section Registers of the [GIC](https://github.com/deuskane/asylum-system-gic#registers), of the [mailbox](https://github.com/deuskane/asylum-system-mailbox#registers) (`sbi_mailbox_axis`) and of each [peripheral](#peripherals-and-interrupts).

## Programmer's Guide

1. Write a `main`: every hart runs it. `cpu_hart()` gives the number of the hart in its cluster, 0 to `NB_HART - 1`.
2. Add a target to [Bedlam.core](Bedlam.core), with the file and `-DNB_HART=<n>` given to `gen_esw`.
3. Share data with global variables. Another hart sees them only if they are `volatile`.
4. To wait for another hart, use a flag of 8 bits that only one hart writes, as `test_barrier` in [esw/include/test.h](esw/include/test.h).
5. To access another cluster, use [esw/include/cluster.h](esw/include/cluster.h): `cluster_x()` and `cluster_y()` give the place of this cluster, `CLUSTER_BASE(x,y)` the global address of another one, and `CLUSTER_ADDR(x,y,&v)` the address of the variable `v` in it.
6. To use a peripheral of `Bedlam_top`, include [top.h](esw/include/top.h) for its address, and its header in [esw/include](esw/include): `gpio.h`, `uart.h`, `spi.h`, `i2c.h`, `timer.h`, `pwm.h`, `spinlock.h`. Example: [esw/demo/hello.c](esw/demo/hello.c).
7. To talk to a neighbor cluster, use `link_send` and `link_receive` of [esw/include/link.h](esw/include/link.h). They never wait: they return 0 when there is no room, or no byte.

> [!IMPORTANT]
> Use one hart per face, or take a lock: two harts that send on the same face can lose a byte. And receive while you send: if both sides only send, the link fills and both wait forever.

> [!WARNING]
> WardRV has no atomic instruction: two harts that do `n++` on the same variable can lose a count.

> [!WARNING]
> A read of an empty FIFO, or a write to a full one, in the UART, the SPI or the I2C, waits and keeps the bus between the clusters: the harts only reach their own cluster, and the debugger too. Read the status of the peripheral first, as `uart_putc` and `uart_receive` of [uart.h](esw/include/uart.h).

> [!WARNING]
> No constant table and no initialized global variable: the harts cannot read the ROM as data. The link stops with an error.

> [!IMPORTANT]
> In the handler of an interrupt, clear it in the peripheral first, then in the GIC. In the other order, the GIC sees the line still at 1, and the handler runs twice.

### Instruction set

The compiler and the harts must use the same one. Add the flags to the `cflags` of `gen_esw`, after `-DNB_HART=<n>`:

| Options | Flags |
|---------|-------|
| None | None: `-march=rv32i_zicsr -mabi=ilp32` is the default |
| `RV32E` | `-march=rv32e_zicsr -mabi=ilp32e` |
| `ZMMUL` | `-march=rv32i_zicsr_zmmul -mabi=ilp32` |
| `M` | `-march=rv32im_zicsr -mabi=ilp32` |
| `C` | `-march=rv32ic_zicsr -mabi=ilp32` |
| `RV32E`, `M` and `C` | `-march=rv32emc_zicsr -mabi=ilp32e` |

Without `M`, a division does not link, because the programs use no library. Without `M` or `ZMMUL`, a multiplication does not link either, except by a simple constant such as 10. With `C`, define the interrupt handlers with `ISR_FCT`, which aligns them on 4 bytes: `mtvec` needs it.

### Example

Hart 0 interrupts hart 1:

```c
#include "gic.h"
#include "swirq.h"

volatile uint8_t nb_it;

ISR_FCT
{
  swirq_clr(cpu_hart());
  nb_it++;                                     // only hart 1 writes it
}

void main(void)
{
  if (cpu_hart() == 1)
    {
      interrupt_setup(isr);
      gic_it_enable(GIC(1),GIC_SWIRQ_MSK);
      interrupt_enable();
    }
  else if (cpu_hart() == 0)
    swirq_set(1);                              // kept by the GIC until hart 1 unmasks it

  while (1);
}
```

### Debug with GDB

Start from [sim/openocd/bedlam.cfg](sim/openocd/bedlam.cfg): replace the `remote_bitbang` lines by your JTAG probe, put your `CLUSTER_X` and `CLUSTER_Y` in `-expected-id` (`0x1B010001` for `Bedlam_top`), and give the number of harts in the variable `NB_HART`. The ELF file is in the directory `build` of the files generated by `gen_esw`.

```
NB_HART=2 openocd -f bedlam.cfg
gdb-multiarch test_debug.elf
(gdb) set trust-readonly-sections on
(gdb) target extended-remote localhost:3333
(gdb) monitor reset halt
(gdb) break count_first
(gdb) continue
(gdb) thread 2
```

- The program is in a ROM: GDB reads the code in the ELF file (`trust-readonly-sections`), and every breakpoint is a hardware one (`gdb_breakpoint_override hard`). With `NB_TRIGGERS = 2`, keep one free for `next`, `stepi` and `finish`.
- All the harts halt and resume together. During a `next` or a `stepi`, the other harts run.
- A hart can halt in the middle of a `n++`, between the read and the write: if the debugger changes `n` at that moment, the hart overwrites the new value.

To read and write the memory without a halt, use the commands of OpenOCD (GDB itself waits for a halt):

```
(gdb) print &count
(gdb) monitor resume
(gdb) monitor mdw 0x00400000
(gdb) monitor mww 0x00400100 0x12345678
(gdb) monitor halt
```

OpenOCD 0.12 prints `Failed to read priv register` at each of these accesses: the access is correct.

> [!WARNING]
> Reading a register can change it. If nothing answers an access to another cluster, the harts and the debugger only reach their own cluster until the reset.

## Design Verification

[sim/top/tb_Bedlam_top.vhd](sim/top/tb_Bedlam_top.vhd) tests `Bedlam_top` from its pins: the harts run `esw/test/test_top_<name>.c`, or `esw/demo/hello.c`, and give their verdict on the GPIO bank 2. Targets: `sim_top_<n>h_<name>`, with 2 harts, and `hello` also with 1 and 4. The three clocks have periods of 17, 13 and 25 ns. `hello` and `gpio` also run with a slow clock for the bus (`_icn_slow`) or for the harts (`_compute_slow`), and `gpio` with the same clock everywhere (`_same_clock`).

| Scenario | Checks |
|----------|--------|
| `hello` | One whole line per hart on the UART, baud rate |
| `isa_<options>`, `cycles_<options>` | Options of the harts, as for `Bedlam_compute`. `cycles` with 1 hart |
| `address` | X and Y of the harts, places without cluster, CRC, count of all the harts protected by a spinlock |
| `gpio` | Inputs copied to outputs by the interrupt of the GPIO, direction of the pins |
| `uart` | Bytes returned by the interrupt of the UART, CTS# and RTS# |
| `spi` | One byte exchanged with each of the 4 slaves, on 8 data lines with the last one, interrupt |
| `i2c` | Two bytes written then read in a slave (UVVM BFM), interrupt |
| `timer` | A pin changes at each interrupt of the timer |
| `pwm` | Period and high time of the pin |
| `reset` | Reset pin: pins after it, the program starts again |
| `debug_reset` | Through the JTAG pins: IDCODE, reset of the harts and of the peripherals, not of the debug unit |
| `debug_bus` | Through the JTAG pins: GPIO read and written while the harts run |

[sim/compute/tb_Bedlam_compute.vhd](sim/compute/tb_Bedlam_compute.vhd) tests `Bedlam_compute`. For each scenario, every hart runs `esw/test/test_<name>.c`, checks what it sees and writes its verdict outside the cluster, where the testbench reads it. The RAM has a random content at the start. Targets: `sim_compute_<n>h_<name>`, with 2 and 4 harts, and `boot` also with 1. `isa` and `reset` run with 2 harts only. The bus and the links have a clock of 13 ns, and of 53 ns for the targets `_icn_slow`; the cluster has one of 20 ns. In every scenario, the testbench checks that the outputs to the other clusters change only on the clock of the bus, and that an access stays until its answer.

| Scenario | Checks |
|----------|--------|
| `boot` | `mhartid` of each hart, `.bss` cleared before the `main` of every hart |
| `stack` | One stack per hart, each in its own part of the RAM |
| `ram` | Data written by a hart and read by another one, accesses of 8, 16 and 32 bits |
| `ext` | Accesses to other clusters: the 32 address bits, nothing written in this one |
| `local` | X and Y of the cluster, its targets at their local and global addresses, offsets without target |
| `in` | Accesses from another cluster: X and Y, RAM, mailboxes, software interrupt of each hart |
| `in_wait` | Accesses from another cluster while every hart waits for its answer |
| `reset` | The cluster is reset alone, 50 times, at each moment of an access of a hart and of an access from another cluster: every access ends, with the right data |
| `gic` | A line interrupts only the harts that unmask it |
| `swirq` | Each hart interrupts the next one, in a ring |
| `link` | Mailbox of each face: filled, read, accesses when full and empty, interrupt. The testbench returns the bytes of each face, changed |
| `isa`, `isa_<option>` | Instruction set of the harts: `misa`, results of a multiplication and of a division, exception if the option is off. The program is compiled for the option |
| `cycles`, `cycles_<option>` | Cycles of an addition and of a shift, which depend on `ALU_WIDTH`, `SHIFT_STEP` and `RF_READ_PORTS`. With 1 hart |
| `debug_halt` | Through the JTAG pins: each hart halted then resumed while the others run, its `mhartid` |
| `debug_reset` | Through the JTAG pins: the cluster restarts, the debug unit keeps its state |
| `debug_bus` | Through the JTAG pins, while the harts run: RAM with 8, 16 and 32 bits, registers of each hart, addresses in other clusters |
| `debug_bus_reset` | Through the JTAG pins: an access during the reset ends after it, the RAM keeps its content, the links are empty |

[sim/openocd/tb_Bedlam_openocd.vhd](sim/openocd/tb_Bedlam_openocd.vhd) connects OpenOCD and GDB to the cluster. Each scenario is a function of [bedlam.py](sim/openocd/bedlam.py): `reset`, `breakpoint`, `step`, `ram` (shared RAM from the thread of each hart), and `bus` (RAM while the harts run). Targets: `sim_compute_<n>h_openocd_<name>`, with 2 and 4 harts.

[sim/connectivity/tb_Bedlam_connectivity.vhd](sim/connectivity/tb_Bedlam_connectivity.vhd) tests `Bedlam_connectivity`, without a hart: the testbench reads and writes the registers itself. It checks the connections, each IP has its own tests. Targets: `sim_connectivity_<name>`, with a bus clock of 13 ns, and of 53 ns for the targets `_icn_slow`.

| Scenario | Checks |
|----------|--------|
| `map` | Registers of each peripheral at their address, whatever X and Y, addresses without peripheral |
| `reset` | Reset values of these registers and of the pins |
| `gpio` | Pins of each bank, interrupt on both edges |
| `uart` | Bytes through a cable from TX to RX, baud rate, CTS# and RTS#, interrupt |
| `spi` | One byte exchanged with each of the 4 slaves, interrupt |
| `i2c` | Two bytes written then read in a slave (UVVM BFM), 100 kHz, interrupt |
| `timer` | Period between two interrupts |
| `pwm` | Period and high time of the pin |
| `crc` | CRC-16 of Modbus of `"123456789"` |
| `spinlock` | Two locks taken and released |
| `link` | Each face goes through to the opposite one, and only to it |

[sim/mesh/tb_Bedlam_mesh.vhd](sim/mesh/tb_Bedlam_mesh.vhd) puts a compute cluster on each side of a connectivity cluster, and one bus between the five. Each cluster has its own clock. Targets: `sim_mesh_<name>`, and with a slow clock between the clusters `sim_mesh_<name>_icn_slow`.

| Scenario | Checks |
|----------|--------|
| `link` | 64 bytes in each direction through the connectivity cluster, north with south and west with east at the same time. The faces without neighbor fill up and receive nothing |
| `bus` | Each cluster writes in the RAM of all the others at the same time, then interrupts the opposite one. They share a count in a peripheral, with a spinlock |

Not simulated: metastability (a missing synchronizer on a reset, on TCK or on an interrupt is not detected), OpenOCD on `Bedlam_top`, `NB_GPIO` other than 3 (synthesis checked with 1, 2 and 4), dual and quad SPI, more than 4 harts, several clusters in a JTAG chain, `RAM_DEPTH` other than 1024, the debug unit with an option of the harts, each option alone in `Bedlam_top`, the order of the harts on the bus (tested by the [interconnect](https://github.com/deuskane/asylum-infrastructure_icn#design-verification)). How to run the targets, and the CI: [verification flow](https://github.com/deuskane/asylum-project/blob/main/doc/verification.md).

## Dependencies and Related IPs

| Core | Repository | Purpose |
|------|------------|---------|
| `asylum:processor:WardRV` (>= 1.8.16) | [asylum-processor-WardRV](https://github.com/deuskane/asylum-processor-WardRV) | Harts, debug unit |
| `asylum:debug:jtag` (>= 1.4.0) | [asylum-debug-jtag](https://github.com/deuskane/asylum-debug-jtag) | JTAG records |
| `asylum:target:techmap` (>= 1.0.0) | [asylum-target-techmap](https://github.com/deuskane/asylum-target-techmap) | Pads, synchronizers |
| `asylum:infrastructure:icn` (>= 1.6.0) | [asylum-infrastructure_icn](https://github.com/deuskane/asylum-infrastructure_icn) | Interconnects, crossing of the clocks (`sbi_cdc`) |
| `asylum:system:GIC` (>= 3.0.0) | [asylum-system-gic](https://github.com/deuskane/asylum-system-gic) | Interrupt controllers |
| `asylum:component:GPIO` (>= 2.2.0) | [asylum-component-gpio](https://github.com/deuskane/asylum-component-gpio) | Software interrupts, GPIO banks |
| `asylum:communication:uart` (>= 4.0.0) | [asylum-communication-uart](https://github.com/deuskane/asylum-communication-uart) | UART |
| `asylum:communication:SPI` (>= 4.0.0) | [asylum-communication-spi](https://github.com/deuskane/asylum-communication-spi) | SPI master: interrupt, 4 chip selects |
| `asylum:communication:I2C` (>= 3.0.0) | [asylum-communication-i2c](https://github.com/deuskane/asylum-communication-i2c) | I2C master and slave |
| `asylum:component:timer` (>= 4.1.0) | [asylum-component-timer](https://github.com/deuskane/asylum-component-timer) | Timer |
| `asylum:component:PWM` (>= 1.0.0) | [asylum-component-pwm](https://github.com/deuskane/asylum-component-pwm) | PWM |
| `asylum:component:crc` (>= 1.2.0) | [asylum-component-crc](https://github.com/deuskane/asylum-component-crc) | CRC |
| `asylum:system:spinlock` (>= 1.0.2) | [asylum-system-spinlock](https://github.com/deuskane/asylum-system-spinlock) | Locks between the harts |
| `asylum:component:ram` (>= 1.4.0) | [asylum-component-ram](https://github.com/deuskane/asylum-component-ram) | RAM |
| `asylum:system:mailbox` (>= 2.0.0) | [asylum-system-mailbox](https://github.com/deuskane/asylum-system-mailbox) | Links: `sbi_mailbox_axis` |
| `asylum:utils:pkg` (>= 1.14.0) | [asylum-utils-pkg](https://github.com/deuskane/asylum-utils-pkg) | `sbi_pkg`, `math_pkg` |
| `asylum:utils:generators` (>= 2.13.0) | [asylum-utils-generators](https://github.com/deuskane/asylum-utils-generators) | `rvcc_gen` (ROM from a C program), `ghdl_synth` for the lint targets |
| `asylum:verification:uvvm`, `asylum:verification:openocd` | [asylum-verification-uvvm](https://github.com/deuskane/asylum-verification-uvvm) | JTAG BFM, OpenOCD co-simulation |
| `bitvis:verification:uvvm` | [UVVM](https://github.com/UVVM/UVVM) | Verification library |

All the IPs: [asylum-project](https://github.com/deuskane/asylum-project).

## License

Apache License 2.0, see [LICENSE](LICENSE).
