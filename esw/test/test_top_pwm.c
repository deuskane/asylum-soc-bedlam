//-----------------------------------------------------------------------------
// Title      : Test of the PWM in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_pwm.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Ticks of 2 clock cycles, period of 10 ticks, pin at 1 during 3 ticks
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "pwm.h"
#include "test_top.h"

void main(void)
{
  if (cpu_hart() == 0)
    pwm_setup(PWM,1,10,3);

  while (1);
}
