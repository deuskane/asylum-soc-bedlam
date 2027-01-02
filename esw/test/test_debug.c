//-----------------------------------------------------------------------------
// Title      : Test of the debug unit
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_debug.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Every hart counts for ever and reports its count : the testbench and the
// debugger see which harts run. Hart 0 counts in its own function, for the
// breakpoints on one hart.
// First, the registers of the hart must have their reset value, then they
// change : a reset by the debugger must reset them too
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "swirq.h"
#include "test.h"

volatile uint32_t count[NB_HART];

__attribute__((noinline)) void count_first(void)
{
  count[0]++;
}

__attribute__((noinline)) void count_other(uint32_t hart)
{
  count[hart]++;
}

void main(void)
{
  uint32_t hart = cpu_hart();

  test_check(1,PORT_RD(SWIRQ(hart),GPIO_DATA) == 0);
  test_check(2,gic_isr(GIC(hart)) == 0);
  test_check(3,gic_imr(GIC(hart)) == 0);
  gic_it_enable(GIC(hart),GIC_SWIRQ_MSK);
  swirq_set(hart);                      // Not served : interrupts disabled in the hart
  test_verdict(TEST_READY);

  while (1)
    {
      if (hart == 0)
        count_first();
      else
        count_other(hart);
      test_report(count[hart]);
    }
}
