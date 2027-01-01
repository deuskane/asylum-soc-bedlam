//-----------------------------------------------------------------------------
// Title      : Links with the neighbor clusters
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : link.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// One mailbox per face. A byte sent on a face is received by the cluster on
// this side, on its opposite face. The accesses never wait.
// One hart per face and per direction, or a lock : two harts that send on the
// same face can lose a byte
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _link_h_
#define _link_h_

#include "addrmap.h"
#include "cpu.h"
#include "mailbox_axis_csr.h"

// Faces
#define LINK_NORTH           0
#define LINK_SOUTH           1
#define LINK_WEST            2
#define LINK_EAST            3
#define LINK_NB              4

#define LINK_OPPOSITE(_F_)   ((_F_)^1)

#define LINK(_F_)            (LINK_BASE+(_F_)*LINK_SIZE)

#define link_is_empty(_F_)   (PORT_RD(LINK(_F_),MAILBOX_AXIS_STATUS) & (1<<MAILBOX_AXIS_STATUS_EMPTY)) // Nothing to receive
#define link_is_full(_F_)    (PORT_RD(LINK(_F_),MAILBOX_AXIS_STATUS) & (1<<MAILBOX_AXIS_STATUS_FULL))  // No room to send

// Send a byte. Returns 0 if there is no room
static inline uint8_t link_send(uint32_t face, uint8_t data)
{
  if (link_is_full(face))
    return 0;
  PORT_WR(LINK(face),MAILBOX_AXIS_FIFO,data);
  return 1;
}

// Receive a byte. Returns 0 if there is none
static inline uint8_t link_receive(uint32_t face, uint8_t *data)
{
  if (link_is_empty(face))
    return 0;
  *data = PORT_RD(LINK(face),MAILBOX_AXIS_FIFO);
  return 1;
}

#endif
