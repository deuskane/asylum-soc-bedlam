//-----------------------------------------------------------------------------
// Title      : Verdict of the tests of Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _test_top_h_
#define _test_top_h_

#include "gpio.h"
#include "test.h"
#include "top.h"

// Hart that serves the interrupts : not hart 0, if there is another one
#define HART_IT         (NB_HART-1)

// The testbench sees only the pins : one verdict for all the harts, on the bank 2
#undef  test_verdict
#define test_verdict(_DATA_)  do { gpio_wr(GPIO(2),_DATA_); gpio_dir(GPIO(2),0xFF); } while (0)

// End of a test : a hart that fails never comes to the barrier
#undef  test_pass
#define test_pass()           do { test_barrier(); test_verdict(TEST_PASS); while (1); } while (0)

#endif
