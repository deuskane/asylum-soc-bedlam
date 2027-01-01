//-----------------------------------------------------------------------------
// Title      : Test of the instruction set of the harts
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_isa.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The harts have the instructions that the compiler uses (-march), and not the
// other ones : misa, and an illegal instruction exception for a missing
// multiplication or division
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-02  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifdef TEST_TOP
#include "test_top.h"                   // Verdict on the pins of Bedlam_top
#else
#include "test.h"
#endif

#define ILLEGAL 2                       // mcause

// What the compiler uses
#ifdef __riscv_32e
#define HAS_E 1
#else
#define HAS_E 0
#endif
#if defined(__riscv_mul) || defined(__riscv_zmmul)
#define HAS_MUL 1
#else
#define HAS_MUL 0
#endif
#ifdef __riscv_div
#define HAS_DIV 1
#else
#define HAS_DIV 0
#endif
#ifdef __riscv_compressed
#define HAS_C 1
#else
#define HAS_C 0
#endif

#define MISA(_BIT_,_HAS_) ((uint32_t)(_HAS_)<<((_BIT_)-'A'))

volatile uint8_t cause[NB_HART];

// Exception : skip the instruction, of 4 bytes
ISR_FCT
{
  uint32_t mcause;
  uint32_t mepc;

  __asm__ volatile ("csrr %0, mcause" : "=r" (mcause));
  __asm__ volatile ("csrr %0, mepc"   : "=r" (mepc));
  __asm__ volatile ("csrw mepc, %0"   :: "r" (mepc+4));
  cause[cpu_hart()] = mcause;
}

void main(void)
{
  uint32_t hart = cpu_hart();
  uint32_t misa;
  uint32_t res;

  interrupt_setup(isr);

  __asm__ volatile ("csrr %0, misa" : "=r" (misa));
  test_check(1,misa == (0x40000000 | MISA('E',HAS_E) | MISA('I',!HAS_E) | MISA('M',HAS_DIV) | MISA('C',HAS_C)));

  // mul, mulhu
  cause[hart] = 0;
  __asm__ volatile (".insn r 0x33, 0, 1, %0, %1, %2" : "=r" (res) : "r" (0x12345678), "r" (0x9ABCDEF0+hart));
  test_check(2,cause[hart] == (HAS_MUL ? 0 : ILLEGAL));
  test_check(3,!HAS_MUL || res == 0x242D2080 + hart*0x12345678);

  // divu
  cause[hart] = 0;
  __asm__ volatile (".insn r 0x33, 5, 1, %0, %1, %2" : "=r" (res) : "r" (0x9ABCDEF0), "r" (1000+hart));
  test_check(4,cause[hart] == (HAS_DIV ? 0 : ILLEGAL));
  test_check(5,!HAS_DIV || (res*(1000+hart) <= 0x9ABCDEF0 && 0x9ABCDEF0-res*(1000+hart) < 1000+hart));

  test_pass();
}
