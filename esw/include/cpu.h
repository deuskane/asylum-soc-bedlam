//-----------------------------------------------------------------------------
// Title      : Macro for cpu (WardRV)
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : cpu.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Access to the bus, index of the hart, interrupts
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _cpu_h_
#define _cpu_h_

#include <stdint.h>

//--------------------------------------
// Port Macro
//--------------------------------------
#define DMEM ((volatile uint8_t*)0)

#define PORT_WR(_BA_,_OFFSET_,_DATA_) DMEM[(_BA_)+(_OFFSET_)] = (_DATA_)
#define PORT_RD(_BA_,_OFFSET_)        DMEM[(_BA_)+(_OFFSET_)]

//--------------------------------------
// Hart
//--------------------------------------
// mhartid, unique in the SoC : X (bits 15:12) and Y (bits 11:8) of the cluster,
// index of the hart in its cluster (bits 7:0)
static inline uint32_t cpu_mhartid(void)
{
  uint32_t id;
  __asm__ volatile ("csrr %0, mhartid" : "=r" (id));
  return id;
}

// Index of the hart in its cluster : 0 to NB_HART-1
static inline uint32_t cpu_hart(void)
{
  return cpu_mhartid() & 0xFF;
}

//--------------------------------------
// Interruption
//--------------------------------------
// Aligned : mtvec has no bits 1:0, and compressed functions are on 2 bytes
#define ISR_FCT void __attribute__((interrupt,aligned(4))) isr (void)

// Handler of this hart (mtvec), external interrupt (MEIE, the GIC) enabled in mie
static inline void interrupt_setup(void (*handler)(void))
{
  __asm__ volatile ("csrw mtvec, %0" :: "r"(handler));
  __asm__ volatile ("csrs mie, %0"   :: "r"(0x800));
}

// MIE of mstatus
static inline void interrupt_enable(void)
{
  __asm__ volatile ("csrsi mstatus, 0x8");
}

static inline void interrupt_disable(void)
{
  __asm__ volatile ("csrci mstatus, 0x8");
}

#endif
