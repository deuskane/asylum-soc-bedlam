//-----------------------------------------------------------------------------
// Title      : Test of the software interrupts
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_swirq.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Ring : hart 0 interrupts hart 1, whose handler interrupts hart 2, ... the last
// one interrupts hart 0, NB_ROUND times. Report : number of interrupts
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

#define NB_ROUND 3

volatile uint8_t its_nb[NB_HART];

static inline void swirq_next(uint32_t hart)
{
  swirq_set((hart==NB_HART-1) ? 0 : hart+1);
}

ISR_FCT
{
  uint32_t hart = cpu_hart();
  uint8_t  nb   = its_nb[hart] + 1;

  swirq_clr(hart);
  its_nb[hart] = nb;
  if (hart != 0 || nb != NB_ROUND)
    swirq_next(hart);
}

void main(void)
{
  uint32_t hart = cpu_hart();

  interrupt_setup(isr);
  gic_it_enable(GIC(hart),GIC_SWIRQ_MSK);
  interrupt_enable();
  test_barrier();

  if (hart == 0)
    swirq_next(hart);

  while (its_nb[hart] != NB_ROUND);

  // The ring is over for every hart : no other interrupt
  test_barrier();
  test_check(1,its_nb[hart] == NB_ROUND);
  test_check(2,PORT_RD(SWIRQ(hart),GPIO_DATA) == 0);
  test_check(3,gic_isr(GIC(hart)) == 0);

  test_report(its_nb[hart]);
  test_pass();
}
