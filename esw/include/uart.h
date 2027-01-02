//-----------------------------------------------------------------------------
// Title      : UART
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : uart.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _uart_h_
#define _uart_h_

#include "cpu.h"
#include "UART_csr.h"

// State of the FIFOs, and interrupt (bits of isr and imr)
#define UART_TX_FULL_MSK     0x02
#define UART_RX_MSK          0x04                // A byte to read

// 8 bits, no parity, CTS# and RTS# used, speed BAUD_RATE of Bedlam_top
static inline void uart_setup(uint32_t ba)
{
  PORT_WR(ba,UART_CTRL_TX,(1<<UART_CTRL_TX_TX_ENABLE)|(1<<UART_CTRL_TX_CTS_ENABLE));
  PORT_WR(ba,UART_CTRL_RX,(1<<UART_CTRL_RX_RX_ENABLE)|(1<<UART_CTRL_RX_RTS_ENABLE));
}

// A bit of isr stays at 1 after the end of its state : clear them, then read
static inline uint8_t uart_state(uint32_t ba)
{
  PORT_WR(ba,UART_ISR,UART_TX_FULL_MSK|UART_RX_MSK);
  return PORT_RD(ba,UART_ISR);
}

// Send a byte, wait for room in the FIFO
static inline void uart_putc(uint32_t ba, uint8_t data)
{
  while (uart_state(ba) & UART_TX_FULL_MSK);
  PORT_WR(ba,UART_DATA,data);
}

// Receive a byte. Returns 0 if there is none
static inline uint8_t uart_receive(uint32_t ba, uint8_t *data)
{
  if (!(uart_state(ba) & UART_RX_MSK))
    return 0;
  *data = PORT_RD(ba,UART_DATA);
  return 1;
}

// Interrupt when a byte is received
#define uart_it_setup(_BA_)            PORT_WR(_BA_,UART_IMR,UART_RX_MSK)

#endif
