//-----------------------------------------------------------------------------
// Title      : Test of the links
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_link.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// The testbench returns on each face the bytes sent on it, changed with a value
// of this face (KEY). Hart h tests the faces h, h+NB_HART...
// Then hart 0 tests the interrupt of each face
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "link.h"
#include "test.h"

#define CAPACITY  8                            // TX FIFO + RX FIFO
#define KEY(_F_)  (0x11<<(_F_))
#define DATA(_F_,_I_) (((_F_)<<5)+(_I_))

volatile uint8_t it_nb;
volatile uint8_t it_data[LINK_NB];

ISR_FCT
{
  uint8_t data;
  uint8_t f;

  for (f=0; f<LINK_NB; f++)
    while (link_receive(f,&data))
      it_data[f] = data;
  gic_clr(GIC(cpu_hart()),GIC_LINK_MSK);       // Last : the line is at 1 while a byte waits
  it_nb++;
}

void main(void)
{
  uint8_t data;
  uint8_t f;
  uint8_t i;

  for (f=cpu_hart(); f<LINK_NB; f+=NB_HART)
    {
      test_check(1,link_is_empty(f));
      for (i=0; i<CAPACITY; i++)
        while (!link_send(f,DATA(f,i)));

      // The bytes are back in the RX FIFO, then in the TX FIFO
      test_check(2,!link_is_empty(f));
      test_check(3, link_is_full (f));
      test_check(4,!link_send(f,0xFF));
      PORT_WR(LINK(f),MAILBOX_AXIS_FIFO,0xFF); // Dropped, without wait

      for (i=0; i<CAPACITY; i++)
        {
          while (!link_receive(f,&data));
          test_check(5,data == (DATA(f,i)^KEY(f)));
        }
      test_check(6, link_is_empty(f));
      test_check(7,!link_is_full (f));
      PORT_RD(LINK(f),MAILBOX_AXIS_FIFO);      // Without wait
    }
  test_barrier();

  if (cpu_hart() == 0)
    {
      interrupt_setup(isr);
      gic_clr(GIC(0),GIC_LINK_MSK);            // Bytes of the first part
      gic_it_enable(GIC(0),GIC_LINK_MSK);
      interrupt_enable();
      for (f=0; f<LINK_NB; f++)
        {
          link_send(f,0xA0+f);
          while (it_nb == f);
          test_check(8,it_nb      == f+1);
          test_check(9,it_data[f] == ((0xA0+f)^KEY(f)));
        }
      interrupt_disable();
    }

  test_pass();
}
