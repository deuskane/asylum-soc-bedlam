//-----------------------------------------------------------------------------
// Title      : Test of the addresses in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_address.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Place of the clusters, places without cluster, and the two peripherals without
// pin : CRC and spinlock
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
// 2027-01-02  1.1      mrosiere Peripherals in the cluster (0,0)
//-----------------------------------------------------------------------------

#include "spinlock.h"
#include "test_top.h"
#include "crc_csr.h"
#include "PWM_csr.h"

#define NB_COUNT 16

volatile uint32_t count;

// Period of the PWM in the connectivity cluster : 0xFF after the reset
#define PERIOD(_X_,_Y_) (CLUSTER_BASE(_X_,_Y_)+CONNECTIVITY_PWM)

void main(void)
{
  uint8_t i;

  test_check(1,cluster_x() == 1 && cluster_y() == 0);

  // No cluster at (1,1), (2,0), (4,0), (8,0), (0,1)
  PORT_WR(PERIOD(1,1),PWM_PERIOD,0x11);
  PORT_WR(PERIOD(2,0),PWM_PERIOD,0x20);
  PORT_WR(PERIOD(4,0),PWM_PERIOD,0x40);
  PORT_WR(PERIOD(8,0),PWM_PERIOD,0x80);
  PORT_WR(PERIOD(0,1),PWM_PERIOD,0x01);
  test_check(2,PORT_RD(PERIOD(0,0),PWM_PERIOD) == 0xFF);
  test_check(3,PORT_RD(PERIOD(1,1),PWM_PERIOD) == 0);
  test_check(4,PORT_RD(PERIOD(2,0),PWM_PERIOD) == 0);
  test_check(5,PORT_RD(PERIOD(0,1),PWM_PERIOD) == 0);

  // CRC-16 of Modbus of "123456789", by one hart
  if (cpu_hart() == 0)
    {
      PORT_WR(CRC,CRC_CRC0,0xFF);
      PORT_WR(CRC,CRC_CRC1,0xFF);
      for (i='1'; i<='9'; i++)
        PORT_WR(CRC,CRC_DATA0,i);
      test_check(6,PORT_RD(CRC,CRC_CRC0) == 0x37);
      test_check(7,PORT_RD(CRC,CRC_CRC1) == 0x4B);
    }

  // One count for all the harts, protected by a lock
  for (i=0; i<NB_COUNT; i++)
    {
      spinlock_take(SPINLOCK,1);
      count++;
      spinlock_release(SPINLOCK,1);
    }
  test_barrier();
  test_check(8,count == NB_HART*NB_COUNT);

  test_pass();
}
