//-----------------------------------------------------------------------------
// Title      : Test of the start code
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_boot.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// * mhartid of each hart (report)
// * .bss cleared before the main of every hart
// * software interrupt used for the release cleared
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "swirq.h"
#include "test.h"

volatile uint32_t zero[16];

void main(void)
{
  uint32_t hart = cpu_hart();
  uint8_t  i;

  test_report(cpu_mhartid());

  for (i=0; i<16; i++)
    test_check(1,zero[i] == 0);

  test_check(2,PORT_RD(SWIRQ(hart),GPIO_DATA) == 0);
  test_check(3,gic_isr(GIC(hart)) == 0);

  test_pass();
}
