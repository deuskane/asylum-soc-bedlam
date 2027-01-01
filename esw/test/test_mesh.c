//-----------------------------------------------------------------------------
// Title      : Test of the links between clusters
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_mesh.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Four compute clusters around a connectivity cluster (tb_Bedlam_mesh), that is
// at MIDDLE, MIDDLE on the grid. Each one finds its side from its place, and
// exchanges bytes with the cluster of the other side, through the connectivity
// cluster. Its other faces have no neighbor
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "link.h"
#include "test.h"

#define MIDDLE    1
#define NB_BYTE   64
#define DEPTH     4                            // TX FIFO

#define DATA(_SIDE_,_I_) (((_SIDE_)<<6)+(_I_))

void main(void)
{
  uint8_t side = (cluster_y() > MIDDLE) ? LINK_NORTH :
                 (cluster_y() < MIDDLE) ? LINK_SOUTH :
                 (cluster_x() < MIDDLE) ? LINK_WEST  : LINK_EAST;
  uint8_t face = LINK_OPPOSITE(side);          // Towards the connectivity cluster
  uint8_t nb_tx = 0;
  uint8_t nb_rx = 0;
  uint8_t data;
  uint8_t f;
  uint8_t i;

  // Send when there is room, receive when there is a byte : to send everything
  // first would block both sides
  while ((nb_tx < NB_BYTE) || (nb_rx < NB_BYTE))
    {
      if ((nb_tx < NB_BYTE) && link_send(face,DATA(side,nb_tx)))
        nb_tx++;
      if (link_receive(face,&data))
        {
          test_check(1,data == DATA(LINK_OPPOSITE(side),nb_rx));
          nb_rx++;
        }
    }

  // Faces without neighbor : the TX FIFO fills, nothing comes
  for (f=0; f<LINK_NB; f++)
    if (f != face)
      {
        for (i=0; i<DEPTH; i++)
          test_check(2,link_send(f,i));
        test_check(3,!link_send(f,i));
        test_check(4, link_is_empty(f));
      }
  test_check(5,link_is_empty(face));

  test_pass();
}
