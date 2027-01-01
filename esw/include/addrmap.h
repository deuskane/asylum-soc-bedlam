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
// Compute cluster
//--------------------------------------
// Block of hart h of the cluster : HART_BASE + h * HART_SIZE
#define HART_BASE           0x02000000
#define HART_SIZE           0x10
#define HART_GIC            0x0         // Interrupt controller
#define HART_SWIRQ          0x4         // Software interrupt

// Mailbox of face f of the cluster : LINK_BASE + f * LINK_SIZE (link.h)
#define LINK_BASE           0x02010000
#define LINK_SIZE           0x10

// RAM shared by the harts of the cluster : 0x80000000, placed by link.ld

//--------------------------------------
// Outside the compute cluster
//--------------------------------------
#define CONNECTIVITY        0x10000000

//--------------------------------------
// Lines of the GIC of each hart
//--------------------------------------
#define GIC_ITS_MSK         0x3F        // Inputs of the cluster
#define GIC_LINK_MSK        0x40        // A byte waits in the mailbox of a face
#define GIC_SWIRQ_MSK       0x80        // Software interrupt

#endif
