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
> Work in progress: the clusters exist and talk to each other through their links. There is no top level yet: no hart has used a peripheral.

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

Bedlam is built from two kinds of clusters. A **compute cluster** has several [WardRV](https://github.com/deuskane/asylum-processor-WardRV) harts, their interrupt controllers and a RAM that they share. A **connectivity cluster** has the peripherals: UART, SPI, I2C, timer... Each cluster has its own interconnect, and a compute cluster reaches the peripherals through one bus with 32-bit addresses. The compute clusters talk to each other through **links**: each cluster has one on each of its four faces, north, south, west and east, and the clusters are placed side by side as on a grid. For a smaller SoC, complete and on a board, see [PicoSoC](https://github.com/deuskane/asylum-soc-picosoc).

## Features

- One or several WardRV harts (RV32I) per compute cluster
- One RAM shared by the harts, one stack per hart
- One interrupt controller per hart: each hart chooses its interrupts
- Software interrupts: a hart interrupts another one
- 32-bit addresses, 8-bit data: a 32-bit access takes four transfers
- Links with the four neighbor clusters: one mailbox per face, and an interrupt when a byte arrives
- Optional debug unit, one for all the harts of the cluster: GDB shows one thread per hart
- The debugger reads and writes the memory and the registers while the harts run
- The same program for every hart, which reads its number in `mhartid`
- Peripherals in their own cluster: GPIO, UART, SPI, I2C, timer, PWM, CRC, and spinlocks to share them between the harts

## Block Diagram

Compute cluster:

```mermaid
flowchart TB
  subgraph hart["Hart h, repeated NB_HART times"]
    ROM["ROM"] --> CPU["WardRV"]
    GIC["GIC"] -- interrupt --> CPU
    SWIRQ["Software interrupt"] -- line 7 --> GIC
  end
  ITS["its_i"] -- lines 5 to 0 --> GIC
  LINK["Mailbox of each face"] -- line 6 --> GIC
  DEBUG["Debug unit (DEBUG_ENABLE)"] -- "halt, resume" --> CPU
  JTAG["JTAG pins"] --> DEBUG
  CPU --> ICN["Interconnect"]
  DEBUG -- "memory access" --> ICN
  ICN --> GIC
  ICN --> SWIRQ
  ICN --> RAM["RAM"]
  ICN --> LINK <--> FACES["Links: north, south, west, east"]
  ICN --> EXT["sbi_ini_o: other clusters"]
```

Connectivity cluster:

```mermaid
flowchart LR
  BUS["sbi_ini_i: compute clusters"] --> ICN["Interconnect"]
  ICN --> GPIO["GPIO, NB_GPIO banks"] --> PINS["Pins"]
  ICN --> UART["UART"] --> PINS
  ICN --> SPI["SPI"] --> PINS
  ICN --> I2C["I2C"] --> PINS
  ICN --> PWM["PWM"] --> PINS
  ICN --> TIMER["Timer"]
  ICN --> CRC["CRC"]
  ICN --> SPINLOCK["Spinlock"]
  GPIO & UART & SPI & TIMER -- interrupt --> ITS["its_o"]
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
make sim_compute_2h_boot    # compile esw/test/test_boot.c, simulate it on 2 harts
make sim_connectivity_uart  # the UART of the connectivity cluster
```

To use the cluster in a design, add `asylum:soc:Bedlam` to the `depend` list of your core, generate the entity `ROM_compute` as `gen_esw` does in [Bedlam.core](Bedlam.core), then instantiate `Bedlam_compute`:

```vhdl
library asylum;
use     asylum.Bedlam_pkg.all;

  ins_compute : Bedlam_compute
    generic map
    ( CLUSTER_ID      => 0
     ,NB_HART         => 2                -- the program is compiled with -DNB_HART=2
    )
    port map
    ( clk_i           => clk
     ,arst_b_i        => arst_b
     ,its_i           => its              -- (5 downto 0)
     ,sbi_ini_o       => sbi_ini          -- 32 address bits, 8-bit data
     ,sbi_tgt_i       => sbi_tgt
     ,link_tx_ini_o   => tx_ini           -- a link without neighbor: open
     ,link_tx_tgt_i   => tx_tgt
     ,link_rx_ini_i   => rx_ini
     ,link_rx_tgt_o   => rx_tgt
     ,jtag_tgt_o      => open             -- with DEBUG_ENABLE: the JTAG pins
    );
```

## Hardware Interfaces

Compute cluster: **`Bedlam_compute`** ([hdl/Bedlam_compute.vhd](hdl/Bedlam_compute.vhd)).

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Clock, reset | `clk_i` | in | std_logic | Clock |
| | `arst_b_i` | in | std_logic | Asynchronous reset, active low |
| Interrupt | `its_i` | in | std_logic_vector(5 downto 0) | Interrupts of the other clusters, active high, synchronous to `clk_i`. Every hart receives them |
| Bus | `sbi_ini_o` | out | sbi_ini_t | SBI requests outside the cluster: 32 address bits, 8-bit data |
| | `sbi_tgt_i` | in | sbi_tgt_t | SBI response. Every address must be answered, otherwise the cluster stops |
| Links | `link_tx_ini_o`, `link_tx_tgt_i` | out, in | bedlam_link_inis_t, bedlam_link_tgts_t | AXI-Stream to the neighbor of each face: `tdata` and `tvalid`, `tready`. Index: `BEDLAM_NORTH`, `BEDLAM_SOUTH`, `BEDLAM_WEST`, `BEDLAM_EAST` |
| | `link_rx_ini_i`, `link_rx_tgt_o` | in, out | bedlam_link_inis_t, bedlam_link_tgts_t | AXI-Stream from the neighbor of each face. Without neighbor, both inputs stay open |
| JTAG | `jtag_ini_i` | in | jtag_ini_t | TCK, TMS, TDI. TRST* is not used. Can stay open without `DEBUG_ENABLE` |
| | `jtag_tgt_o` | out | jtag_tgt_t | TDO and its output enable. Without `DEBUG_ENABLE`, TDO = TDI: the cluster is a wire in the JTAG chain |

Connectivity cluster: **`Bedlam_connectivity`** ([hdl/Bedlam_connectivity.vhd](hdl/Bedlam_connectivity.vhd)). The pins have no tri-state buffer: each output has its output enable, active high.

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Clock, reset | `clk_i` | in | std_logic | Clock |
| | `arst_b_i` | in | std_logic | Asynchronous reset, active low |
| Bus | `sbi_ini_i` | in | sbi_ini_t | SBI requests: 32 address bits, the offset in the cluster, and 8-bit data |
| | `sbi_tgt_o` | out | sbi_tgt_t | SBI response |
| Interrupt | `its_o` | out | std_logic_vector(3 downto 0) | [Interrupt lines](#peripherals-and-interrupts), active high, synchronous to `clk_i` |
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

`Bedlam_compute`:

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `CLUSTER_ID` | natural | `0` | Number of the cluster, 0 to 255: bits 15:8 of `mhartid` |
| `NB_HART` | positive | `2` | Number of harts. Simulated with 1, 2 and 4 |
| `RAM_DEPTH` | positive | `1024` | Bytes of the RAM, a power of 2. Another size: also `_ram_size` of [link.ld](esw/system/link.ld) |
| `LINK_DEPTH` | positive | `4` | Depth of each FIFO of the mailboxes of the links, a power of 2 |
| `DEBUG_ENABLE` | boolean | `false` | Debug unit of the cluster. 32 harts at most |
| `NB_TRIGGERS` | natural | `2` | Hardware breakpoints of each hart, with `DEBUG_ENABLE` |
| `SIM_RANDOM_INIT` | boolean | `false` | Simulation only: random content of the RAM at the start, otherwise `'U'` |

`Bedlam_connectivity`:

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `CLOCK_FREQ` | positive | `50_000_000` | Frequency of `clk_i` in Hz, 102 MHz at most: for the speed of the UART and of the I2C (100 kHz) after the reset |
| `BAUD_RATE` | positive | `115_200` | Speed of the UART after the reset |
| `NB_GPIO` | positive | `3` | Number of GPIO banks, 1 to 4, of 8 pins each |
| `FIFO_DEPTH` | positive | `4` | Depth of each FIFO of the UART, the SPI and the I2C, a power of 2 |

## Resources

Not measured yet.

## Theory of Operation

| File | Unit | Role |
|------|------|------|
| [hdl/Bedlam_pkg.vhd](hdl/Bedlam_pkg.vhd) | `Bedlam_pkg` | Address map, interrupt lines, components |
| [hdl/Bedlam_compute.vhd](hdl/Bedlam_compute.vhd) | `Bedlam_compute` | Compute cluster |
| [hdl/Bedlam_connectivity.vhd](hdl/Bedlam_connectivity.vhd) | `Bedlam_connectivity` | Connectivity cluster |

### Memory map

Every compute cluster has the same map, and sees its own targets.

| Address | Size | Target |
|---------|------|--------|
| `0x0000_0000` | 4 KB | ROM of the hart, for its instructions only: a load or a store leaves the cluster |
| `0x0200_0000` + h * `0x10` | 2 B | [GIC](https://github.com/deuskane/asylum-system-gic) of hart h |
| `0x0200_0004` + h * `0x10` | 4 B | Software interrupt of hart h: a [GPIO](https://github.com/deuskane/asylum-component-gpio) of 1 bit |
| `0x0201_0000` + f * `0x10` | 2 B | [Mailbox](https://github.com/deuskane/asylum-system-mailbox) of face f: 0 north, 1 south, 2 west, 3 east |
| `0x8000_0000` | 1 KB | RAM |
| Others | | Outside the cluster (`sbi_ini_o`) |

Outside the cluster, `0x1000_0000` is the connectivity cluster and `0x2000_0000` is reserved for what the clusters share.

### Peripherals and interrupts

The peripherals are the other Asylum IPs, without any change: the cluster only adds an interconnect, which gives to each one its addresses. The cluster receives offsets: the interconnect of the top level will remove the base address.

| Address | Peripheral | Line of `its_o` |
|---------|------------|-----------------|
| `0x1000_0000` + b * `0x4` | [GPIO](https://github.com/deuskane/asylum-component-gpio) bank b | 0, common to the banks, on both edges of the inputs |
| `0x1000_0010` | [UART](https://github.com/deuskane/asylum-communication-uart) | 1 |
| `0x1000_0020` | [SPI](https://github.com/deuskane/asylum-communication-spi) | 2 |
| `0x1000_0030` | [I2C](https://github.com/deuskane/asylum-communication-i2c) | None: the software reads `status` |
| `0x1000_0040` | [Timer](https://github.com/deuskane/asylum-component-timer) | 3 |
| `0x1000_0050` | [PWM](https://github.com/deuskane/asylum-component-pwm) | |
| `0x1000_0060` | [CRC](https://github.com/deuskane/asylum-component-crc): CRC-16 of Modbus | |
| `0x1000_0070` | [Spinlock](https://github.com/deuskane/asylum-system-spinlock) | |
| Others | Nothing: a read gives 0, a write is ignored | |

Two harts that use the same peripheral must first take a lock of the spinlock: a read takes the lock and says if it was free, in one access.

### Links

On each face, a [mailbox](https://github.com/deuskane/asylum-system-mailbox) gives the bytes written by the harts to the neighbor, and keeps the bytes of the neighbor until a hart reads them. Between two compute clusters, a link holds `2 * LINK_DEPTH` bytes in each direction, then `full = 1`: no byte is lost if the software reads `status` before each access.

An access to a mailbox never waits: a neighbor that does not read cannot stop the bus. A write to a full mailbox is dropped.

A connectivity cluster only connects its opposite faces: north with south, west with east. The two compute clusters on each side are neighbors, as if it was not there. The links do not reach the peripherals, which are on the bus.

Only the neighbors are connected: to reach another cluster, the software of the clusters in between must forward the bytes. All the clusters use the same clock.

### Shared bus

The interconnect serves one access at a time, each hart in its turn (round-robin), and the debug unit as one more hart. The bus has 8 data bits: a 16-bit or 32-bit access is a sequence of bytes, and another hart can come in between. **Only the accesses of 8 bits are atomic.**

### Start

After a power-up, the content of the RAM is unknown. Hart 0 clears `.bss`, and the other harts wait. They cannot wait for a flag in the RAM, so they read their software interrupt register, which is 0 after the reset: hart 0 writes 1 in it to release them. Then every hart calls `main` ([esw/system/start.S](esw/system/start.S)).

### Debug

With `DEBUG_ENABLE`, the cluster has one [debug unit](https://github.com/deuskane/asylum-processor-WardRV/blob/main/doc/debug-unit.md) for all its harts: one JTAG TAP, with the IDCODE `0x1B0cc001` where `cc` is `CLUSTER_ID`. The debugger halts, resumes and reads each hart separately.

The debug unit is also a master of the interconnect (System Bus Access): the debugger reads and writes the RAM, the registers of the cluster and the addresses outside it, while the harts run or not. It does not see the ROM, as the harts. An access of 16 or 32 bits is a sequence of bytes: a hart can change the variable in between.

A reset by the debugger restarts the whole cluster, except its debug unit: harts, interrupt controllers, software interrupts, mailboxes of the links, interconnect. The bytes that were in these mailboxes are lost. An access of the debugger during this reset waits for its end. The RAM keeps its content, and the other clusters are not reset.

## Registers

Bedlam has no register of its own: see the section Registers of the [GIC](https://github.com/deuskane/asylum-system-gic#registers), of the [mailbox](https://github.com/deuskane/asylum-system-mailbox#registers) (`sbi_mailbox_axis`) and of each [peripheral](#peripherals-and-interrupts).

## Programmer's Guide

1. Write a `main`: every hart runs it. `cpu_hart()` gives the number of the hart in its cluster, 0 to `NB_HART - 1`.
2. Add a target to [Bedlam.core](Bedlam.core), with the file and `-DNB_HART=<n>` given to `gen_esw`.
3. Share data with global variables. Another hart sees them only if they are `volatile`.
4. To wait for another hart, use a flag of 8 bits that only one hart writes, as `test_barrier` in [esw/include/test.h](esw/include/test.h).

5. To talk to a neighbor cluster, use `link_send` and `link_receive` of [esw/include/link.h](esw/include/link.h). They never wait: they return 0 when there is no room, or no byte.

> [!IMPORTANT]
> Use one hart per face, or take a lock: two harts that send on the same face can lose a byte. And receive while you send: if both sides only send, the link fills and both wait forever.

> [!WARNING]
> WardRV has no atomic instruction: two harts that do `n++` on the same variable can lose a count.

> [!WARNING]
> A read of an empty FIFO, or a write to a full one, in the UART, the SPI or the I2C, waits and keeps the bus: every hart stops, and the debugger too. Read the status of the peripheral first.

> [!WARNING]
> No constant table and no initialized global variable: the harts cannot read the ROM as data. The link stops with an error.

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

Start from [sim/openocd/bedlam.cfg](sim/openocd/bedlam.cfg): replace the `remote_bitbang` lines by your JTAG probe, put your `CLUSTER_ID` in `-expected-id`, and give the number of harts in the variable `NB_HART`. The ELF file is in the directory `build` of the files generated by `gen_esw`.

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
(gdb) monitor mdw 0x80000000
(gdb) monitor mww 0x80000100 0x12345678
(gdb) monitor halt
```

OpenOCD 0.12 prints `Failed to read priv register` at each of these accesses: the access is correct.

> [!WARNING]
> Reading a register can change it. An access that no target answers stops the bus, for the harts and for the debugger.

## Design Verification

[sim/compute/tb_Bedlam_compute.vhd](sim/compute/tb_Bedlam_compute.vhd) tests `Bedlam_compute`. For each scenario, every hart runs `esw/test/test_<name>.c`, checks what it sees and writes its verdict outside the cluster, where the testbench reads it. The RAM has a random content at the start. Targets: `sim_compute_<n>h_<name>`, with 2 and 4 harts, and `boot` also with 1.

| Scenario | Checks |
|----------|--------|
| `boot` | `mhartid` of each hart, `.bss` cleared before the `main` of every hart |
| `stack` | One stack per hart, each in its own part of the RAM |
| `ram` | Data written by a hart and read by another one, accesses of 8, 16 and 32 bits |
| `ext` | The 32 address bits of the accesses outside the cluster, around each target |
| `gic` | A line interrupts only the harts that unmask it |
| `swirq` | Each hart interrupts the next one, in a ring |
| `link` | Mailbox of each face: filled, read, accesses when full and empty, interrupt. The testbench returns the bytes of each face, changed |
| `debug_halt` | Through the JTAG pins: each hart halted then resumed while the others run, its `mhartid` |
| `debug_reset` | Through the JTAG pins: the cluster restarts, the debug unit keeps its state |
| `debug_bus` | Through the JTAG pins, while the harts run: RAM with 8, 16 and 32 bits, registers of each hart, addresses outside the cluster |
| `debug_bus_reset` | Through the JTAG pins: an access during the reset ends after it, the RAM keeps its content, the links are empty |

[sim/openocd/tb_Bedlam_openocd.vhd](sim/openocd/tb_Bedlam_openocd.vhd) connects OpenOCD and GDB to the cluster. Each scenario is a function of [bedlam.py](sim/openocd/bedlam.py): `reset`, `breakpoint`, `step`, `ram` (shared RAM from the thread of each hart), and `bus` (RAM while the harts run). Targets: `sim_compute_<n>h_openocd_<name>`, with 2 and 4 harts.

[sim/connectivity/tb_Bedlam_connectivity.vhd](sim/connectivity/tb_Bedlam_connectivity.vhd) tests `Bedlam_connectivity`, without a hart: the testbench reads and writes the registers itself. It checks the connections, each IP has its own tests. Targets: `sim_connectivity_<name>`.

| Scenario | Checks |
|----------|--------|
| `map` | Registers of each peripheral at their address, addresses without peripheral |
| `reset` | Reset values of these registers and of the pins |
| `gpio` | Pins of each bank, interrupt on both edges |
| `uart` | Bytes through a cable from TX to RX, baud rate, CTS# and RTS#, interrupt |
| `spi` | One byte exchanged with each of the 4 slaves, interrupt |
| `i2c` | Two bytes written then read in a slave (UVVM BFM), 100 kHz |
| `timer` | Period between two interrupts |
| `pwm` | Period and high time of the pin |
| `crc` | CRC-16 of Modbus of `"123456789"` |
| `spinlock` | Two locks taken and released |
| `link` | Each face goes through to the opposite one, and only to it |

[sim/mesh/tb_Bedlam_mesh.vhd](sim/mesh/tb_Bedlam_mesh.vhd) puts a compute cluster on each face of a connectivity cluster (`sim_mesh_link`). Their programs exchange 64 bytes in each direction through it, north with south and west with east at the same time. The faces without neighbor fill up and receive nothing.

Not simulated: a hart that uses a peripheral, `NB_GPIO` other than 3 (synthesis checked with 1, 2 and 4), dual, quad and octal SPI through the pins of the cluster, more than 4 harts, several clusters in a JTAG chain, `RAM_DEPTH` other than 1024, the order of the harts on the bus (tested by the [interconnect](https://github.com/deuskane/asylum-infrastructure_icn#design-verification)). How to run the targets, and the CI: [verification flow](https://github.com/deuskane/asylum-project/blob/main/doc/verification.md).

## Dependencies and Related IPs

| Core | Repository | Purpose |
|------|------------|---------|
| `asylum:processor:WardRV` (>= 1.8.16) | [asylum-processor-WardRV](https://github.com/deuskane/asylum-processor-WardRV) | Harts, debug unit |
| `asylum:debug:jtag` (>= 1.4.0) | [asylum-debug-jtag](https://github.com/deuskane/asylum-debug-jtag) | JTAG records |
| `asylum:infrastructure:icn` (>= 1.5.0) | [asylum-infrastructure_icn](https://github.com/deuskane/asylum-infrastructure_icn) | Interconnect, addresses of any width |
| `asylum:system:GIC` (>= 3.0.0) | [asylum-system-gic](https://github.com/deuskane/asylum-system-gic) | Interrupt controllers |
| `asylum:component:GPIO` (>= 2.2.0) | [asylum-component-gpio](https://github.com/deuskane/asylum-component-gpio) | Software interrupts, GPIO banks |
| `asylum:communication:uart` (>= 4.0.0) | [asylum-communication-uart](https://github.com/deuskane/asylum-communication-uart) | UART |
| `asylum:communication:SPI` (>= 4.0.0) | [asylum-communication-spi](https://github.com/deuskane/asylum-communication-spi) | SPI master: interrupt, 4 chip selects |
| `asylum:communication:I2C` (>= 2.0.0) | [asylum-communication-i2c](https://github.com/deuskane/asylum-communication-i2c) | I2C master and slave |
| `asylum:component:timer` (>= 4.1.0) | [asylum-component-timer](https://github.com/deuskane/asylum-component-timer) | Timer |
| `asylum:component:PWM` (>= 1.0.0) | [asylum-component-pwm](https://github.com/deuskane/asylum-component-pwm) | PWM |
| `asylum:component:crc` (>= 1.2.0) | [asylum-component-crc](https://github.com/deuskane/asylum-component-crc) | CRC |
| `asylum:system:spinlock` (>= 1.0.2) | [asylum-system-spinlock](https://github.com/deuskane/asylum-system-spinlock) | Locks between the harts |
| `asylum:component:ram` (>= 1.4.0) | [asylum-component-ram](https://github.com/deuskane/asylum-component-ram) | RAM |
| `asylum:system:mailbox` (>= 1.2.0) | [asylum-system-mailbox](https://github.com/deuskane/asylum-system-mailbox) | Links: `sbi_mailbox_axis` |
| `asylum:utils:pkg` (>= 1.14.0) | [asylum-utils-pkg](https://github.com/deuskane/asylum-utils-pkg) | `sbi_pkg`, `math_pkg` |
| `asylum:utils:generators` (>= 2.13.0) | [asylum-utils-generators](https://github.com/deuskane/asylum-utils-generators) | `rvcc_gen` (ROM from a C program), `ghdl_synth` for the lint targets |
| `asylum:verification:uvvm`, `asylum:verification:openocd` | [asylum-verification-uvvm](https://github.com/deuskane/asylum-verification-uvvm) | JTAG BFM, OpenOCD co-simulation |
| `bitvis:verification:uvvm` | [UVVM](https://github.com/UVVM/UVVM) | Verification library |

All the IPs: [asylum-project](https://github.com/deuskane/asylum-project).

## License

Apache License 2.0, see [LICENSE](LICENSE).
