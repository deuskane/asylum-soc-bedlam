//-----------------------------------------------------------------------------
// Title      : Macro for gic
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : gic.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Interrupt controller of hart _H_ : GIC(_H_) is its base address
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _gic_h_
#define _gic_h_

#include "addrmap.h"
#include "cpu.h"
#include "GIC_csr.h"

#define GIC(_H_)                       (HART_BASE+(_H_)*HART_SIZE+HART_GIC)

#define gic_it_enable(_BA_,_VALUE_)    PORT_WR(_BA_,GIC_IMR,( (_VALUE_)|PORT_RD(_BA_,GIC_IMR)))
#define gic_it_disable(_BA_,_VALUE_)   PORT_WR(_BA_,GIC_IMR,(~(_VALUE_)&PORT_RD(_BA_,GIC_IMR)))
#define gic_imr(_BA_)                  PORT_RD(_BA_,GIC_IMR)
#define gic_isr(_BA_)                  PORT_RD(_BA_,GIC_ISR)
#define gic_clr(_BA_,_DATA_)           PORT_WR(_BA_,GIC_ISR,_DATA_)

#endif
