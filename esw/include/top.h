//-----------------------------------------------------------------------------
// Title      : Addresses of the peripherals in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : top.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
// 2027-01-02  1.1      mrosiere Peripherals in the cluster (0,0)
//-----------------------------------------------------------------------------

#ifndef _top_h_
#define _top_h_

#include "cluster.h"

//--------------------------------------
// Bedlam_top : the peripherals are in the cluster (0,0), the harts in (1,0)
//--------------------------------------
#define PERIPHERALS       CLUSTER_BASE(0,0)

#define GPIO(_B_)         (PERIPHERALS+CONNECTIVITY_GPIO+4*(_B_))  // Bank _B_
#define UART              (PERIPHERALS+CONNECTIVITY_UART)
#define SPI               (PERIPHERALS+CONNECTIVITY_SPI)
#define I2C               (PERIPHERALS+CONNECTIVITY_I2C)
#define TIMER             (PERIPHERALS+CONNECTIVITY_TIMER)
#define PWM               (PERIPHERALS+CONNECTIVITY_PWM)
#define CRC               (PERIPHERALS+CONNECTIVITY_CRC)
#define SPINLOCK          (PERIPHERALS+CONNECTIVITY_SPINLOCK)

// Lines of the GIC of each hart
#define GIC_GPIO_MSK      0x01
#define GIC_UART_MSK      0x02
#define GIC_SPI_MSK       0x04
#define GIC_TIMER_MSK     0x08
#define GIC_I2C_MSK       0x10

#endif
