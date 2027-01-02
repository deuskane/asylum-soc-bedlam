//-----------------------------------------------------------------------------
// Title      : Test of the stacks
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_stack.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Each hart fills an array in its stack, waits for the others, then reads it
// back. Report : address of the array
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "test.h"

#define SIZE 48

void main(void)
{
  volatile uint8_t local[SIZE];
  uint8_t          pattern = cpu_hart()<<6;
  uint8_t          i;

  for (i=0; i<SIZE; i++)
    local[i] = pattern+i;

  test_barrier();

  for (i=0; i<SIZE; i++)
    test_check(1,local[i] == (uint8_t)(pattern+i));

  test_report((uint32_t)local);
  test_pass();
}
