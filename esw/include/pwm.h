//-----------------------------------------------------------------------------
// Title      : PWM
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : pwm.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _pwm_h_
#define _pwm_h_

#include "cpu.h"
#include "PWM_csr.h"

// Ticks of _PRESCALER_ + 1 clock cycles, period of _PERIOD_ ticks, pin at 1 during _DUTY_ ticks
#define pwm_setup(_BA_,_PRESCALER_,_PERIOD_,_DUTY_)  do {      \
    PORT_WR(_BA_,PWM_PRESCALER,_PRESCALER_);                   \
    PORT_WR(_BA_,PWM_PERIOD,(_PERIOD_)-1);                     \
    PORT_WR(_BA_,PWM_DUTY,_DUTY_);                             \
    PORT_WR(_BA_,PWM_CFG,1);                                   \
  } while (0)

#endif
