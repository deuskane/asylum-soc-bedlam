//-----------------------------------------------------------------------------
// Title      : Test of the interrupt controllers
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_gic.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Every hart receives the same lines. Hart h unmasks the lines h and 5, the
// testbench pulses the lines 0 to NB_HART-1, then 5.
// Report after each interrupt : lines served (bits 7:0), number of interrupts
// (bits 15:8)
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "test.h"

#define LAST_MSK 0x20

volatile uint8_t its_served[NB_HART];
volatile uint8_t its_nb    [NB_HART];

ISR_FCT
{
  uint32_t hart = cpu_hart();
  uint8_t  its  = gic_isr(GIC(hart)) & gic_imr(GIC(hart));

  gic_clr(GIC(hart),its);
  its_nb    [hart]++;
  its_served[hart] |= its;
  test_report((its_nb[hart]<<8) | its_served[hart]);
}

void main(void)
{
  uint32_t hart  = cpu_hart();
  uint8_t  lines = (1<<hart) | LAST_MSK;

  interrupt_setup(isr);
  gic_it_enable(GIC(hart),lines);
  interrupt_enable();
  test_verdict(TEST_READY);

  while (!(its_served[hart] & LAST_MSK));
  interrupt_disable();

  test_check(1,its_served[hart] == lines);
  test_check(2,its_nb    [hart] == 2);

  // The masked lines are in the status register, without interrupt
  test_check(3,gic_isr(GIC(hart)) == (((1<<NB_HART)-1) & ~(1<<hart)));

  test_pass();
}
