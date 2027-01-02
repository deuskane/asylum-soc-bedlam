//-----------------------------------------------------------------------------
// Title      : Start code of a compute cluster
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : start.S
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Every hart starts here. NB_HART (cflags) : number of harts started
// * the stacks are at the top of the RAM, hart 0 has the highest one
// * the content of the RAM is unknown after power-up : hart 0 clears .bss, the
//   others wait. They cannot wait for a flag in the RAM : hart 0 releases them
//   with their software interrupt register, 0 after reset
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "addrmap.h"

    // For the check of the stacks in link.ld
    .global _nb_hart
    .set    _nb_hart, NB_HART

    .section .text.init
    .global _start
_start:
    // Clear the registers x1..x31, x1..x15 for RV32E
    .irp reg, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
    li   x\reg, 0
    .endr
#ifndef __riscv_32e
    .irp reg, 16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    li   x\reg, 0
    .endr
#endif

    // s0 = index of the hart in its cluster
    csrr s0, mhartid
    andi s0, s0, 0xFF

    // sp = _estack - s0 * _stack_size
    la   sp, _estack
    la   t0, _stack_size
    mv   t1, s0
_stack_loop:
    beqz t1, _stack_done
    sub  sp, sp, t0
    addi t1, t1, -1
    j    _stack_loop
_stack_done:

    li   t0, HART_BASE              // t0 = block of hart 0
    bnez s0, _wait

    // Hart 0 : clear .bss (4-byte aligned by link.ld)
    la   t1, _bss_start
    la   t2, _ebss
_bss_loop:
    bgeu t1, t2, _bss_done
    sw   zero, 0(t1)
    addi t1, t1, 4
    j    _bss_loop
_bss_done:

    // Hart 0 : release the harts NB_HART-1 to 1
    li   t1, NB_HART-1
    li   t2, 1
_release_loop:
    beqz t1, _main
    addi t0, t0, HART_SIZE
    sb   t2, HART_SWIRQ(t0)
    addi t1, t1, -1
    j    _release_loop

    // Other harts : wait for the release, then clear the software interrupt
_wait:
    addi t0, t0, HART_SIZE
    addi s0, s0, -1
    bnez s0, _wait                  // t0 = block of this hart
_wait_loop:
    lbu  t1, HART_SWIRQ(t0)
    beqz t1, _wait_loop
    sb   zero, HART_SWIRQ(t0)
    li   t1, GIC_SWIRQ_MSK
    sb   t1, HART_GIC(t0)           // Register isr of the GIC : offset 0

_main:
    call main

    // Loop indefinitely if main returns
_exit:
    j    _exit
