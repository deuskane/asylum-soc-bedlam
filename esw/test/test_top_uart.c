//-----------------------------------------------------------------------------
// Title      : Test of the UART in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_uart.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Echo of each byte + 1, by the interrupt of the UART. Nobody reads the bytes
// before the pin 0 of the GPIO is at 1
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "test_top.h"
#include "uart.h"

ISR_FCT
{
  uint8_t data;

  while (uart_receive(UART,&data))
    uart_putc(UART,data+1);
  gic_clr(GIC(HART_IT),GIC_UART_MSK);
}

void main(void)
{
  if (cpu_hart() == HART_IT)
    {
      uart_setup(UART);
      uart_it_setup(UART);
      interrupt_setup(isr);
      gic_it_enable(GIC(HART_IT),GIC_UART_MSK);
      test_verdict(TEST_READY);
      while (!(gpio_rd(GPIO(0)) & 1));
      interrupt_enable();
    }

  while (1);
}
