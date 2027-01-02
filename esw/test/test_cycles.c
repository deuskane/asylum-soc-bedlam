//-----------------------------------------------------------------------------
// Title      : Number of cycles of the instructions
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_cycles.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The testbench measures the time between two marks : nothing between the first
// ones, then 64 additions, then 64 shifts of 31 bits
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

static void __attribute__((noinline)) mark(uint8_t step)
{
  test_verdict(step);
}

void main(void)
{
  mark(0x02);
  mark(0x03);
  mark(0x04);
  __asm__ volatile (".rept 64\n add  t0, t0, t1\n .endr" ::: "t0");
  mark(0x05);
  __asm__ volatile (".rept 64\n slli t0, t0, 31\n .endr" ::: "t0");
  mark(0x06);

  test_pass();
}
