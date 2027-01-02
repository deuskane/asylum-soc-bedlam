//-----------------------------------------------------------------------------
// Title      : Macro for the software interrupts
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : swirq.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// A hart interrupts another hart of its cluster (line GIC_SWIRQ_MSK of its GIC)
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _swirq_h_
#define _swirq_h_

#include "addrmap.h"
#include "cpu.h"
#include "gic.h"
#include "GPIO_csr.h"

#define SWIRQ(_H_)        (HART_BASE+(_H_)*HART_SIZE+HART_SWIRQ)

// swirq_set : interrupt hart _H_
// swirq_clr : end of the software interrupt of hart _H_. The register first :
//             the GIC sets its status again as long as its line is at 1
#define swirq_set(_H_)    PORT_WR(SWIRQ(_H_),GPIO_DATA,1)
#define swirq_clr(_H_)    do { PORT_WR(SWIRQ(_H_),GPIO_DATA,0); gic_clr(GIC(_H_),GIC_SWIRQ_MSK); } while (0)

#endif
