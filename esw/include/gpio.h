//-----------------------------------------------------------------------------
// Title      : GPIO
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : gpio.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _gpio_h_
#define _gpio_h_

#include "cpu.h"
#include "GPIO_irq_csr.h"

// _BA_ : one bank of 8 pins
#define gpio_dir(_BA_,_OUTPUTS_)       PORT_WR(_BA_,GPIO_IRQ_DATA_OE,_OUTPUTS_)  // 1 : output
#define gpio_wr(_BA_,_DATA_)           PORT_WR(_BA_,GPIO_IRQ_DATA,_DATA_)
#define gpio_rd(_BA_)                  PORT_RD(_BA_,GPIO_IRQ_DATA)

// Interrupt on both edges of the pins _MSK_
#define gpio_it_setup(_BA_,_MSK_)      do { PORT_WR(_BA_,GPIO_IRQ_ISR,0xFF); PORT_WR(_BA_,GPIO_IRQ_IMR,_MSK_); } while (0)
#define gpio_it_clr(_BA_,_MSK_)        PORT_WR(_BA_,GPIO_IRQ_ISR,_MSK_)

#endif
