//-----------------------------------------------------------------------------
// Title      : Spinlock
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : spinlock.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _spinlock_h_
#define _spinlock_h_

#include "cpu.h"
#include "spinlock_csr.h"

// Take the lock _N_ (0 or more), wait as long as another hart has it
#define spinlock_take(_BA_,_N_)        while (PORT_RD(_BA_,SPINLOCK_LOCK0+(_N_)) != 0)

// Release it
#define spinlock_release(_BA_,_N_)     PORT_WR(_BA_,SPINLOCK_LOCK0+(_N_),0)

#endif
