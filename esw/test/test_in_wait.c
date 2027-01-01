//-----------------------------------------------------------------------------
// Title      : Test of two clusters that access each other
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_in_wait.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The testbench is another cluster. Every hart waits for its answer, and it
// writes the box of each hart before it answers
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "test.h"

volatile uint8_t box[NB_HART];

void main(void)
{
  uint32_t hart = cpu_hart();

  test_report((uint32_t)&box[hart]);
  test_verdict(TEST_READY);

  while (box[hart] == 0)
    PORT_RD(TEST_BASE,0);
  test_check(1,box[hart] == 0xA0+hart);
  test_pass();
}
