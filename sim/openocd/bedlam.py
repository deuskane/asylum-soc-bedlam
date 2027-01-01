#-----------------------------------------------------------------------------
# Title      : GDB scenario of a compute cluster
# Project    : Bedlam
#-----------------------------------------------------------------------------
# File       : bedlam.py
# Author     : mrosiere
#-----------------------------------------------------------------------------
# Description: gdb-multiarch -batch -x bedlam.py, on the GDB server of OpenOCD
#              (bedlam.cfg) connected to tb_Bedlam_openocd. Hart 0 runs
#              count_first, the other ones count_other (esw/test/test_debug.c).
#              Environment : TEST (function test_<TEST> : one scenario, from
#              the reset), NB_HART.
#              Prints ok / ERROR for each check, then SCENARIO PASS / FAIL.
#              Generic helpers in gdb_lib.py of asylum:processor:WardRV
#-----------------------------------------------------------------------------
# Copyright (c) 2027
#-----------------------------------------------------------------------------
# Revisions  :
# Date        Version  Author   Description
# 2027-01-01  1.0      mrosiere Created
#-----------------------------------------------------------------------------

import glob
import os
import re
import sys
import gdb

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from   gdb_lib import check, run, u32, flush, monitor_value, mdw, cause
from   gdb_lib import connect, halt, resume, openocd_log, main
from   gdb_lib import TRIGGER, HALTREQ

NB_HART       = int(os.environ["NB_HART"])
MHARTID       = 0x5A00                             # X = 5, Y = 10 (tb_Bedlam_openocd), + hart
HALTSUM0      = 0x40                               # DMI address
ALL_HALTED    = 2**NB_HART - 1
RAM_FREE      = 0x00C00100                         # Between .bss and the stacks

#--------------------------------------------
#--------------------------------------------
def elf():
    """
    :return: the program of the ROM, in build/ next to the VHDL file of rvcc_gen
    """
    eda = open(glob.glob("*.eda.yml")[0]).read()
    return re.search(r"(\S*/)test_debug\.vhd", eda).group(1) + "build/test_debug.elf"

#--------------------------------------------
#--------------------------------------------
def select(hart):
    """Select the thread of a hart (thread 1 : hart 0)"""
    run(f"thread {hart + 1}")

#--------------------------------------------
#--------------------------------------------
def reset_halt():
    """Reset of the cluster, every hart halts on its first instruction"""
    run("monitor reset halt")
    flush()

#--------------------------------------------
#--------------------------------------------
def stop_at(function):
    """
    Continue to a breakpoint. A hart can reach it before OpenOCD halts the others
    :return: the harts that reached it, the address of the breakpoint
    """
    run(f"tbreak {function}")
    addr = int(gdb.breakpoints()[-1].locations[0].address)
    run("continue")
    harts = []
    for hart in range(NB_HART):
        select(hart)
        if cause() == TRIGGER and u32("$pc") == addr:
            harts.append(hart)
        else:
            check(cause() == HALTREQ, f"hart {hart} halted with the others")
    return harts, addr

#--------------------------------------------
# Start of every scenario
#--------------------------------------------
def step_connect():
    run("set trust-readonly-sections on")          # The harts cannot read the ROM
    connect(elf())
    check(openocd_log().count("Examined RISC-V core") == NB_HART, f"{NB_HART} harts found behind one TAP")
    check(len(gdb.selected_inferior().threads()) == NB_HART, f"{NB_HART} threads")
    check(monitor_value(f"riscv dmi_read {HALTSUM0:#x}") == ALL_HALTED, "every hart halted")

#--------------------------------------------
# Scenarios
#--------------------------------------------
def test_reset():
    reset_halt()
    for hart in range(NB_HART):
        select(hart)
        check(u32("$pc") == 0, f"hart {hart} : pc = 0 after reset halt")
        check(u32("$mhartid") == MHARTID + hart, f"hart {hart} : mhartid = 0x{MHARTID + hart:04X}")

#--------------------------------------------
#--------------------------------------------
def test_breakpoint():
    reset_halt()
    harts, _ = stop_at("count_first")
    check(harts == [0], "breakpoint in count_first : hart 0")
    reset_halt()
    harts, _ = stop_at("count_other")
    check(len(harts) > 0 and 0 not in harts, f"breakpoint in count_other : harts {harts}, not hart 0")

#--------------------------------------------
#--------------------------------------------
def test_step():
    reset_halt()
    _, addr = stop_at("count_first")
    select(0)
    run("stepi")
    check(u32("$pc") == addr + 4, "stepi : next instruction")
    run("finish")
    check(gdb.selected_frame().name() == "main", "finish : back in main")

#--------------------------------------------
#--------------------------------------------
def test_ram():
    reset_halt()
    stop_at("count_first")
    for hart in range(NB_HART):
        select(hart)
        run(f"set var *(unsigned int *){RAM_FREE + 4*hart:#x} = {0xCAFE0000 + hart:#x}")
    flush()
    for hart in range(NB_HART):
        select(NB_HART - 1 - hart)
        check(u32(f"*(unsigned int *){RAM_FREE + 4*hart:#x}") == 0xCAFE0000 + hart, f"word written by hart {hart}, read by hart {NB_HART - 1 - hart}")
    # Only hart 0 is at the start of its function : another one can be between
    # the read and the write of its count, and would overwrite a new value
    select(0)
    run(f"set var count[0] = {0x01000000}")
    before = [u32(f"count[{hart}]") for hart in range(NB_HART)]
    resume()
    check(monitor_value(f"riscv dmi_read {HALTSUM0:#x}") == 0, "every hart runs")
    halt()
    check(monitor_value(f"riscv dmi_read {HALTSUM0:#x}") == ALL_HALTED, "every hart halted")
    for hart in range(NB_HART):
        count = u32(f"count[{hart}]") - before[hart]
        check(0 < count < 0x01000000, f"hart {hart} has counted {count} times" + " from the value written" * (hart == 0))

#--------------------------------------------
#--------------------------------------------
def test_bus():
    reset_halt()
    stop_at("count_first")
    count = u32("&count")
    resume()
    for hart in range(NB_HART):
        run(f"monitor targets compute.hart{hart}")
        first = mdw(count + 4*hart)
        check(first is not None and mdw(count + 4*hart) not in (None, first), f"count[{hart}] read while the harts run")
        run(f"monitor mww {RAM_FREE:#x} {0xCAFE0000 + hart:#x}")
        check(mdw(RAM_FREE) == 0xCAFE0000 + hart, f"RAM written while the harts run, target compute.hart{hart}")
    check(monitor_value(f"riscv dmi_read {HALTSUM0:#x}") == 0, "every hart runs")

#--------------------------------------------
# Main
#--------------------------------------------
main([step_connect, globals()["test_" + os.environ["TEST"]]])
