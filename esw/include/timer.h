//-----------------------------------------------------------------------------
// Title      : Timer
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : timer.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _timer_h_
#define _timer_h_

#include "cpu.h"
#include "timer_csr.h"

#define TIMER_DONE_MSK       0x01                // Interrupt : end of a period

// Interrupt every _PERIOD_ clock cycles, without end. The last byte loads the 4
#define timer_setup(_BA_,_PERIOD_)     do {                                                      \
    PORT_WR(_BA_,TIMER_TIMER_BYTE0,((_PERIOD_)-1)    );                                          \
    PORT_WR(_BA_,TIMER_TIMER_BYTE1,((_PERIOD_)-1)>> 8);                                          \
    PORT_WR(_BA_,TIMER_TIMER_BYTE2,((_PERIOD_)-1)>>16);                                          \
    PORT_WR(_BA_,TIMER_TIMER_BYTE3,((_PERIOD_)-1)>>24);                                          \
    PORT_WR(_BA_,TIMER_IMR,TIMER_DONE_MSK);                                                      \
    PORT_WR(_BA_,TIMER_CONTROL,(1<<TIMER_CONTROL_ENABLE)|(1<<TIMER_CONTROL_AUTOSTART));          \
  } while (0)

#define timer_it_clr(_BA_)             PORT_WR(_BA_,TIMER_ISR,TIMER_DONE_MSK)

#endif
