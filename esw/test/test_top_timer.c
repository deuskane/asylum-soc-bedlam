//-----------------------------------------------------------------------------
// Title      : Test of the timer in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_timer.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The interrupt of the timer changes the pin 0 of the GPIO bank 1
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "test_top.h"
#include "timer.h"

#define PERIOD 1000                     // Clock cycles

volatile uint8_t pin;

ISR_FCT
{
  timer_it_clr(TIMER);
  gic_clr(GIC(HART_IT),GIC_TIMER_MSK);
  pin ^= 1;
  gpio_wr(GPIO(1),pin);
}

void main(void)
{
  if (cpu_hart() == HART_IT)
    {
      gpio_dir(GPIO(1),0x01);
      timer_setup(TIMER,PERIOD);
      interrupt_setup(isr);
      gic_it_enable(GIC(HART_IT),GIC_TIMER_MSK);
      interrupt_enable();
    }

  while (1);
}
