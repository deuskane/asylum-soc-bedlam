//-----------------------------------------------------------------------------
// Title      : Hello
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : hello.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Every hart writes its line on the UART. The lock keeps the lines whole
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "spinlock.h"
#include "top.h"
#include "uart.h"

void main(void)
{
  uart_setup(UART);                    // Every hart writes the same values

  spinlock_take(SPINLOCK,0);
  uart_putc(UART,'H');                 // No string : the harts cannot read the ROM as data
  uart_putc(UART,'a');
  uart_putc(UART,'r');
  uart_putc(UART,'t');
  uart_putc(UART,' ');
  uart_putc(UART,'0'+cpu_hart());
  uart_putc(UART,'\r');
  uart_putc(UART,'\n');
  spinlock_release(SPINLOCK,0);

  while (1);
}
