//-----------------------------------------------------------------------------
// Title      : Test of the shared RAM
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_ram.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Each hart writes its block, and reads or changes the block of the next hart :
// accesses of 8, 16 and 32 bits of all the harts at the same time
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "test.h"

#define NB_WORD 8

typedef union
{
  uint32_t w;
  uint16_t h[2];
  uint8_t  b[4];
} word_t;

volatile word_t ram[NB_HART][NB_WORD];

// 4 different bytes, different for each word of each hart
static uint32_t pattern(uint32_t hart,uint32_t i)
{
  uint32_t b = (hart<<5) | (i<<2);

  return ((b+3)<<24) | ((b+2)<<16) | ((b+1)<<8) | b;
}

void main(void)
{
  uint32_t hart = cpu_hart();
  uint32_t next = (hart==NB_HART-1) ? 0 : hart+1;
  uint32_t i;
  uint32_t data;

  // 1. Words written by a hart, read by another one
  for (i=0; i<NB_WORD; i++)
    ram[hart][i].w = pattern(hart,i);
  test_barrier();
  for (i=0; i<NB_WORD; i++)
    {
      data = pattern(next,i);
      test_check(1,ram[next][i].w    == data);
      test_check(2,ram[next][i].h[1] == data>>16);
      test_check(3,ram[next][i].b[1] == ((data>>8)&0xFF));
    }
  test_barrier();

  // 2. A byte and a half word changed by another hart, the other bytes kept
  for (i=0; i<NB_WORD; i++)
    {
      ram[next][i].b[0] = ~i;
      ram[next][i].h[1] = ~(i<<8);
    }
  test_barrier();
  for (i=0; i<NB_WORD; i++)
    {
      data = pattern(hart,i);
      test_check(4,ram[hart][i].b[0] == (uint8_t )~i);
      test_check(5,ram[hart][i].b[1] == ((data>>8)&0xFF));
      test_check(6,ram[hart][i].h[1] == (uint16_t)~(i<<8));
    }

  test_pass();
}
