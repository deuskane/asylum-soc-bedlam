//-----------------------------------------------------------------------------
// Title      : Test of the accesses from other clusters
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_in.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The testbench is another cluster. It writes the box of each hart, reads the
// answer, then interrupts the hart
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

volatile uint8_t box  [NB_HART];
volatile uint8_t it_nb[NB_HART];

ISR_FCT
{
  swirq_clr(cpu_hart());
  it_nb[cpu_hart()]++;
}

void main(void)
{
  uint32_t hart = cpu_hart();

  interrupt_setup(isr);
  gic_it_enable(GIC(hart),GIC_SWIRQ_MSK);
  interrupt_enable();
  test_report((uint32_t)&box[hart]);
  test_verdict(TEST_READY);

  while (box[hart] == 0);
  test_check(1,box[hart] == 0xA0+hart);
  box[hart] = 0x50+hart;

  while (it_nb[hart] == 0);
  test_check(2,it_nb[hart] == 1);
  test_pass();
}
