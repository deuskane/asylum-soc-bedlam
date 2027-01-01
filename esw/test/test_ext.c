//-----------------------------------------------------------------------------
// Title      : Test of the accesses outside the cluster
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_ext.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The testbench knows the address of each step (C_EXT_ADDR) : it checks the 32
// bits of the address of a write, and answers 0x80 + step to a read
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "test.h"

#define ext_check(_STEP_,_ADDR_)                            \
  do {                                                      \
    PORT_WR(_ADDR_,0,_STEP_);                               \
    test_check(_STEP_,PORT_RD(_ADDR_,0) == 0x80+(_STEP_));  \
  } while (0)

void main(void)
{
  ext_check(1,0x00000000); // The ROM : only for the instructions
  ext_check(2,0x01FFFFFF); // Before the block of hart 0
  ext_check(3,0x02000002); // Between the GIC and the software interrupt of hart 0
  ext_check(4,0x02000100); // After the block of the last hart
  ext_check(5,0x20000000);
  ext_check(6,0x7FFFFFFF); // Before the RAM
  ext_check(7,0x80000400); // After  the RAM
  ext_check(8,0xA5A5A5A5);
  ext_check(9,0xFFFFFFFF);

  test_pass();
}
