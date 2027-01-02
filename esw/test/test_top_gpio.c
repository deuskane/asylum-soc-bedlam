//-----------------------------------------------------------------------------
// Title      : Test of the GPIO in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_gpio.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Bank 1 = not bank 0, written by the interrupt of the bank 0
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "test_top.h"

ISR_FCT
{
  gpio_it_clr(GPIO(0),0xFF);
  gic_clr(GIC(HART_IT),GIC_GPIO_MSK);
  gpio_wr(GPIO(1),~gpio_rd(GPIO(0)));  // Last : an edge after the clear interrupts again
}

void main(void)
{
  if (cpu_hart() == HART_IT)
    {
      gpio_dir(GPIO(1),0xFF);
      gpio_it_setup(GPIO(0),0xFF);
      interrupt_setup(isr);
      gic_it_enable(GIC(HART_IT),GIC_GPIO_MSK);
      interrupt_enable();
      test_verdict(TEST_READY);
    }

  while (1);
}
