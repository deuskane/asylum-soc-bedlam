//-----------------------------------------------------------------------------
// Title      : Macro for the grid of clusters
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : cluster.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Place of this cluster on the grid, addresses in the other clusters
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _cluster_h_
#define _cluster_h_

#include "addrmap.h"
#include "cpu.h"
#include "cluster_id_csr.h"

// Place of this cluster
#define cluster_x()                    PORT_RD(CLUSTER_ID_BASE,CLUSTER_ID_X)
#define cluster_y()                    PORT_RD(CLUSTER_ID_BASE,CLUSTER_ID_Y)

// Global address of the cluster at _X_, _Y_
#define CLUSTER_BASE(_X_,_Y_)          (((uint32_t)(_X_)<<28)+((uint32_t)(_Y_)<<24)+0x00800000)

// Address, in the cluster at _X_, _Y_, of what is here at the local address
// _ADDR_ : a register, or a variable if both clusters run the same program
#define CLUSTER_ADDR(_X_,_Y_,_ADDR_)   (CLUSTER_BASE(_X_,_Y_)+(uint32_t)(_ADDR_))

#endif
