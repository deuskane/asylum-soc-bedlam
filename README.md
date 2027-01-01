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
> Work in progress: only the compute cluster exists. There is no top level and no peripheral yet.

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

Bedlam is built from two kinds of clusters. A **compute cluster** has several [WardRV](https://github.com/deuskane/asylum-processor-WardRV) harts, their interrupt controllers and a RAM that they share. A **connectivity cluster** (to come) has the peripherals: UART, SPI, I2C, timer... Each cluster has its own interconnect, and a cluster reaches the others through one bus with 32-bit addresses. For a smaller SoC, complete and on a board, see [PicoSoC](https://github.com/deuskane/asylum-soc-picosoc).

## Features

- One or several WardRV harts (RV32I) per compute cluster
- One RAM shared by the harts, one stack per hart
- One interrupt controller per hart: each hart chooses its interrupts
- Software interrupts: a hart interrupts another one
- 32-bit addresses, 8-bit data: a 32-bit access takes four transfers
- Optional debug unit, one for all the harts of the cluster: GDB shows one thread per hart
- The debugger reads and writes the memory and the registers while the harts run
- The same program for every hart, which reads its number in `mhartid`

## Block Diagram

```mermaid
flowchart TB
  subgraph hart["Hart h, repeated NB_HART times"]
    ROM["ROM"] --> CPU["WardRV"]
    GIC["GIC"] -- interrupt --> CPU
    SWIRQ["Software interrupt"] -- line 7 --> GIC
  end
  ITS["its_i"] -- lines 6 to 0 --> GIC
  DEBUG["Debug unit (DEBUG_ENABLE)"] -- "halt, resume" --> CPU
  JTAG["JTAG pins"] --> DEBUG
  CPU --> ICN["Interconnect"]
  DEBUG -- "memory access" --> ICN
  ICN --> GIC
  ICN --> SWIRQ
  ICN --> RAM["RAM"]
  ICN --> EXT["sbi_ini_o: other clusters"]
```

## Getting Started

Setup of FuseSoC and of the tools: [using an Asylum IP](https://github.com/deuskane/asylum-project/blob/main/doc/using-an-ip.md). Then:

```bash
make help                   # the targets
make sim_compute_2h_boot    # compile esw/test/test_boot.c, simulate it on 2 harts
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
     ,its_i           => its              -- (6 downto 0)
     ,sbi_ini_o       => sbi_ini          -- 32 address bits, 8-bit data
     ,sbi_tgt_i       => sbi_tgt
     ,jtag_tgt_o      => open             -- with DEBUG_ENABLE: the JTAG pins
    );
```

## Hardware Interfaces

Compute cluster: **`Bedlam_compute`** ([hdl/Bedlam_compute.vhd](hdl/Bedlam_compute.vhd)).

| Group | Name | Direction | Type | Description |
|-------|------|-----------|------|-------------|
| Clock, reset | `clk_i` | in | std_logic | Clock |
| | `arst_b_i` | in | std_logic | Asynchronous reset, active low |
| Interrupt | `its_i` | in | std_logic_vector(6 downto 0) | Interrupts of the other clusters, active high, synchronous to `clk_i`. Every hart receives them |
| Bus | `sbi_ini_o` | out | sbi_ini_t | SBI requests outside the cluster: 32 address bits, 8-bit data |
| | `sbi_tgt_i` | in | sbi_tgt_t | SBI response. Every address must be answered, otherwise the cluster stops |
| JTAG | `jtag_ini_i` | in | jtag_ini_t | TCK, TMS, TDI. TRST* is not used. Can stay open without `DEBUG_ENABLE` |
| | `jtag_tgt_o` | out | jtag_tgt_t | TDO and its output enable. Without `DEBUG_ENABLE`, TDO = TDI: the cluster is a wire in the JTAG chain |

## Configuration

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `CLUSTER_ID` | natural | `0` | Number of the cluster, 0 to 255: bits 15:8 of `mhartid` |
| `NB_HART` | positive | `2` | Number of harts. Simulated with 1, 2 and 4 |
| `RAM_DEPTH` | positive | `1024` | Bytes of the RAM, a power of 2. Another size: also `_ram_size` of [link.ld](esw/system/link.ld) |
| `DEBUG_ENABLE` | boolean | `false` | Debug unit of the cluster. 32 harts at most |
| `NB_TRIGGERS` | natural | `2` | Hardware breakpoints of each hart, with `DEBUG_ENABLE` |
| `SIM_RANDOM_INIT` | boolean | `false` | Simulation only: random content of the RAM at the start, otherwise `'U'` |

## Resources

Not measured yet.

## Theory of Operation

| File | Unit | Role |
|------|------|------|
| [hdl/Bedlam_pkg.vhd](hdl/Bedlam_pkg.vhd) | `Bedlam_pkg` | Address map, interrupt lines, components |
| [hdl/Bedlam_compute.vhd](hdl/Bedlam_compute.vhd) | `Bedlam_compute` | Compute cluster |

### Memory map

Every compute cluster has the same map, and sees its own targets.

| Address | Size | Target |
|---------|------|--------|
| `0x0000_0000` | 4 KB | ROM of the hart, for its instructions only: a load or a store leaves the cluster |
| `0x0200_0000` + h * `0x10` | 2 B | [GIC](https://github.com/deuskane/asylum-system-gic) of hart h |
| `0x0200_0004` + h * `0x10` | 4 B | Software interrupt of hart h: a [GPIO](https://github.com/deuskane/asylum-component-gpio) of 1 bit |
| `0x8000_0000` | 1 KB | RAM |
| Others | | Outside the cluster (`sbi_ini_o`) |

Reserved outside the cluster: `0x1000_0000` for the connectivity cluster, `0x2000_0000` for what the clusters share.

### Shared bus

The interconnect serves one access at a time, each hart in its turn (round-robin), and the debug unit as one more hart. The bus has 8 data bits: a 16-bit or 32-bit access is a sequence of bytes, and another hart can come in between. **Only the accesses of 8 bits are atomic.**

### Start

After a power-up, the content of the RAM is unknown. Hart 0 clears `.bss`, and the other harts wait. They cannot wait for a flag in the RAM, so they read their software interrupt register, which is 0 after the reset: hart 0 writes 1 in it to release them. Then every hart calls `main` ([esw/system/start.S](esw/system/start.S)).

### Debug

With `DEBUG_ENABLE`, the cluster has one [debug unit](https://github.com/deuskane/asylum-processor-WardRV/blob/main/doc/debug-unit.md) for all its harts: one JTAG TAP, with the IDCODE `0x1B0cc001` where `cc` is `CLUSTER_ID`. The debugger halts, resumes and reads each hart separately.

The debug unit is also a master of the interconnect (System Bus Access): the debugger reads and writes the RAM, the registers of the cluster and the addresses outside it, while the harts run or not. It does not see the ROM, as the harts. An access of 16 or 32 bits is a sequence of bytes: a hart can change the variable in between.

A reset by the debugger restarts the whole cluster, except its debug unit: harts, interrupt controllers, software interrupts, interconnect. An access of the debugger during this reset waits for its end. The RAM keeps its content, and the other clusters are not reset.

## Registers

Bedlam has no register of its own: see the registers of the [GIC](https://github.com/deuskane/asylum-system-gic#registers) and of the [GPIO](https://github.com/deuskane/asylum-component-gpio#registers).

## Programmer's Guide

1. Write a `main`: every hart runs it. `cpu_hart()` gives the number of the hart in its cluster, 0 to `NB_HART - 1`.
2. Add a target to [Bedlam.core](Bedlam.core), with the file and `-DNB_HART=<n>` given to `gen_esw`.
3. Share data with global variables. Another hart sees them only if they are `volatile`.
4. To wait for another hart, use a flag of 8 bits that only one hart writes, as `test_barrier` in [esw/include/test.h](esw/include/test.h).

> [!WARNING]
> WardRV has no atomic instruction: two harts that do `n++` on the same variable can lose a count.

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
| `debug_halt` | Through the JTAG pins: each hart halted then resumed while the others run, its `mhartid` |
| `debug_reset` | Through the JTAG pins: the cluster restarts, the debug unit keeps its state |
| `debug_bus` | Through the JTAG pins, while the harts run: RAM with 8, 16 and 32 bits, registers of each hart, addresses outside the cluster |
| `debug_bus_reset` | Through the JTAG pins: an access during the reset ends after it, the RAM keeps its content |

[sim/openocd/tb_Bedlam_openocd.vhd](sim/openocd/tb_Bedlam_openocd.vhd) connects OpenOCD and GDB to the cluster. Each scenario is a function of [bedlam.py](sim/openocd/bedlam.py): `reset`, `breakpoint`, `step`, `ram` (shared RAM from the thread of each hart), and `bus` (RAM while the harts run). Targets: `sim_compute_<n>h_openocd_<name>`, with 2 and 4 harts.

Not simulated: more than 4 harts, several clusters in a JTAG chain, `RAM_DEPTH` other than 1024, the order of the harts on the bus (tested by the [interconnect](https://github.com/deuskane/asylum-infrastructure_icn#design-verification)). How to run the targets, and the CI: [verification flow](https://github.com/deuskane/asylum-project/blob/main/doc/verification.md).

## Dependencies and Related IPs

| Core | Repository | Purpose |
|------|------------|---------|
| `asylum:processor:WardRV` (>= 1.8.16) | [asylum-processor-WardRV](https://github.com/deuskane/asylum-processor-WardRV) | Harts, debug unit |
| `asylum:debug:jtag` (>= 1.4.0) | [asylum-debug-jtag](https://github.com/deuskane/asylum-debug-jtag) | JTAG records |
| `asylum:infrastructure:icn` (>= 1.5.0) | [asylum-infrastructure_icn](https://github.com/deuskane/asylum-infrastructure_icn) | Interconnect, addresses of any width |
| `asylum:system:GIC` (>= 3.0.0) | [asylum-system-gic](https://github.com/deuskane/asylum-system-gic) | Interrupt controllers |
| `asylum:component:GPIO` (>= 2.0.0) | [asylum-component-gpio](https://github.com/deuskane/asylum-component-gpio) | Software interrupts |
| `asylum:component:ram` (>= 1.4.0) | [asylum-component-ram](https://github.com/deuskane/asylum-component-ram) | RAM |
| `asylum:utils:pkg` (>= 1.14.0) | [asylum-utils-pkg](https://github.com/deuskane/asylum-utils-pkg) | `sbi_pkg`, `math_pkg` |
| `asylum:utils:generators` (>= 2.13.0) | [asylum-utils-generators](https://github.com/deuskane/asylum-utils-generators) | `rvcc_gen` (ROM from a C program), `ghdl_synth` for the lint targets |
| `asylum:verification:uvvm`, `asylum:verification:openocd` | [asylum-verification-uvvm](https://github.com/deuskane/asylum-verification-uvvm) | JTAG BFM, OpenOCD co-simulation |
| `bitvis:verification:uvvm` | [UVVM](https://github.com/UVVM/UVVM) | Verification library |

All the IPs: [asylum-project](https://github.com/deuskane/asylum-project).

## License

Apache License 2.0, see [LICENSE](LICENSE).
