//-----------------------------------------------------------------------------
// Title      : Address map of Bedlam
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : addrmap.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Same map as hdl/Bedlam_pkg.vhd. Constants only : also read by start.S
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _addrmap_h_
#define _addrmap_h_

//--------------------------------------
// Address
//--------------------------------------
//   31:28 X of the cluster
//   27:24 Y of the cluster
//   23    1 : local, the cluster of the hart, whatever X and Y
//   22:0  offset in the cluster
// The addresses below are local. In another cluster : CLUSTER_ADDR (cluster.h)
#define LOCAL_BASE          0x00800000
#define OFFSET_MSK          0x007FFFFF

//--------------------------------------
// Compute cluster
//--------------------------------------
// Block of hart h : HART_BASE + h * HART_SIZE
#define HART_BASE           (LOCAL_BASE+0x200000)
#define HART_SIZE           0x10
#define HART_GIC            0x0         // Interrupt controller
#define HART_SWIRQ          0x4         // Software interrupt

// Mailbox of face f : LINK_BASE + f * LINK_SIZE (link.h)
#define LINK_BASE           (LOCAL_BASE+0x210000)
#define LINK_SIZE           0x10

// Place of the cluster on the grid (cluster.h)
#define CLUSTER_ID_BASE     (LOCAL_BASE+0x220000)

// RAM shared by the harts : LOCAL_BASE+0x400000, placed by link.ld

//--------------------------------------
// Connectivity cluster : offset of each peripheral, after CLUSTER_BASE(x,y)
//--------------------------------------
#define CONNECTIVITY_GPIO       0x00    // + 4 * bank
#define CONNECTIVITY_UART       0x10
#define CONNECTIVITY_SPI        0x20
#define CONNECTIVITY_I2C        0x30
#define CONNECTIVITY_TIMER      0x40
#define CONNECTIVITY_PWM        0x50
#define CONNECTIVITY_CRC        0x60
#define CONNECTIVITY_SPINLOCK   0x70

//--------------------------------------
// Lines of the GIC of each hart
//--------------------------------------
#define GIC_ITS_MSK         0x3F        // Inputs of the cluster
#define GIC_LINK_MSK        0x40        // A byte waits in the mailbox of a face
#define GIC_SWIRQ_MSK       0x80        // Software interrupt

#endif
