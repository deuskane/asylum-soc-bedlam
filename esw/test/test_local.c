//-----------------------------------------------------------------------------
// Title      : Test of the addresses of the cluster
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_local.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// A target of the cluster has two addresses : local (bit 23), and the place of
// the cluster on the grid. Each hart writes with one and reads with the other.
// An offset without target reads 0, and the access does not leave the cluster :
// the testbench stops on an address that it does not know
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

static volatile uint32_t word[NB_HART];

#define local_check(_STEP_,_OFFSET_)                             \
  do {                                                           \
    PORT_WR(LOCAL_BASE,_OFFSET_,0xFF);                           \
    PORT_WR(CLUSTER_BASE(x,y),_OFFSET_,0xFF);                    \
    test_check(_STEP_,PORT_RD(LOCAL_BASE,_OFFSET_)        == 0); \
    test_check(_STEP_,PORT_RD(CLUSTER_BASE(x,y),_OFFSET_) == 0); \
  } while (0)

void main(void)
{
  uint32_t           h    = cpu_hart();
  uint32_t           x    = cluster_x();
  uint32_t           y    = cluster_y();
  volatile uint32_t *grid = (volatile uint32_t*)CLUSTER_ADDR(x,y,&word[h]);

  // Place of the cluster
  test_check(1,x == 5);
  test_check(2,y == 10);
  test_check(3,PORT_RD(CLUSTER_ADDR(x,y,CLUSTER_ID_BASE),CLUSTER_ID_Y) == 10);

  // RAM
  word[h] = 0x12345678 + h;
  test_check(4,*grid == 0x12345678 + h);
  *grid = 0xFEDCBA98 - h;
  test_check(5,word[h] == 0xFEDCBA98 - h);

  // Local : whatever X and Y
  test_check(6,*(volatile uint32_t*)(CLUSTER_BASE(15,3) + (uint32_t)&word[h]) == 0xFEDCBA98 - h);

  // Registers of the hart
  PORT_WR(CLUSTER_ADDR(x,y,GIC(h)),GIC_IMR,0x2A);
  test_check(7,gic_imr(GIC(h)) == 0x2A);
  PORT_WR(SWIRQ(h),GPIO_DATA,1);
  test_check(8,PORT_RD(CLUSTER_ADDR(x,y,SWIRQ(h)),GPIO_DATA) == 1);

  // Offsets without target
  local_check( 9,0x000000); // The ROM : only for the instructions
  local_check(10,0x1FFFFF); // Before the block of hart 0
  local_check(11,0x200002); // Between the GIC and the software interrupt of hart 0
  local_check(12,0x200100); // After the block of the last hart
  local_check(13,0x210040); // After the mailbox of the last face
  local_check(14,0x220002); // After the place of the cluster
  local_check(15,0x3FFFFF); // Before the RAM
  local_check(16,0x400400); // After  the RAM

  test_pass();
}
