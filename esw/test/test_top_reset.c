//-----------------------------------------------------------------------------
// Title      : Test of the resets of Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_reset.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Hart 0 takes a lock and keeps it : after a reset, the program is ready again
// only if the peripherals were reset too
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "pwm.h"
#include "spinlock.h"
#include "test_top.h"

void main(void)
{
  if (cpu_hart() == 0)
    {
      spinlock_take(SPINLOCK,0);
      pwm_setup(PWM,1,10,10);           // Pin always at 1
      gpio_wr(GPIO(1),0xA5);
      gpio_dir(GPIO(1),0xFF);
      test_verdict(TEST_READY);
    }

  while (1);
}
