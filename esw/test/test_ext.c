//-----------------------------------------------------------------------------
// Title      : Test of the accesses to other clusters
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

static volatile uint32_t word;                 // At the offset 0x400000, cleared by start.S

void main(void)
{
  // Offsets of targets, in other clusters : this one is at X = 5, Y = 10
  ext_check(1,0x00400000); // Cluster 0, 0
  ext_check(2,0x50400000); // Same X
  ext_check(3,0x0A400000); // Same Y
  ext_check(4,0xA5400000); // X and Y swapped
  ext_check(5,0xFF200000);

  // Other offsets
  ext_check(6,0x00000000);
  ext_check(7,0xFF7FFFFF);
  ext_check(8,0xA52AAAAA);
  ext_check(9,0x5B555555);

  // Nothing was written here
  test_check(10,word == 0);

  test_pass();
}
