//-----------------------------------------------------------------------------
// Title      : Result of the test programs
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The results are bytes written outside the cluster, read by tb_Bedlam_compute :
// * verdict of hart h : TEST_BASE + h
// * report  of hart h : TEST_BASE + 0x20 + 4*h, one word, checked by the
//   testbench
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _test_h_
#define _test_h_

#include <stdint.h>
#include "cluster.h"
#include "cpu.h"

// No cluster is there : the testbench
#define TEST_BASE   CLUSTER_BASE(15,15)

// Verdicts
#define TEST_PASS   0x01
#define TEST_READY  0x02        // Ready for the stimuli of the testbench
#define TEST_FAIL   0x80        // + number of the failed check

#define test_verdict(_DATA_)        PORT_WR(TEST_BASE,cpu_hart(),_DATA_)
#define test_report(_WORD_)         ((volatile uint32_t*)(TEST_BASE+0x20))[cpu_hart()] = (_WORD_)

// test_check : the check _STEP_ fails when _COND_ is false, the hart stops
// test_pass  : every check passed, the hart stops
#define test_check(_STEP_,_COND_)   do { if (!(_COND_)) { test_verdict(TEST_FAIL+(_STEP_)); while (1); } } while (0)
#define test_pass()                 do { test_verdict(TEST_PASS); while (1); } while (0)

// test_barrier : wait until every hart of the cluster is here. Each hart
//                writes only its own counter : no atomic access needed
static volatile uint8_t test_barrier_nb[NB_HART];

static inline void test_barrier(void)
{
  uint8_t nb = test_barrier_nb[cpu_hart()] + 1;
  uint8_t h;

  test_barrier_nb[cpu_hart()] = nb;
  for (h=0; h<NB_HART; h++)
    while ((int8_t)(test_barrier_nb[h] - nb) < 0);
}

#endif
