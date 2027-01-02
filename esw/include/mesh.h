//-----------------------------------------------------------------------------
// Title      : Place of the clusters of tb_Bedlam_mesh
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : mesh.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// A connectivity cluster at MESH_MIDDLE, MESH_MIDDLE, and a compute cluster on
// each of its sides. The name of a side is the one of a face (link.h)
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _mesh_h_
#define _mesh_h_

#include "cluster.h"
#include "link.h"

#define MESH_MIDDLE 1

// Side of this cluster
static inline uint8_t mesh_side(void)
{
  return (cluster_y() > MESH_MIDDLE) ? LINK_NORTH :
         (cluster_y() < MESH_MIDDLE) ? LINK_SOUTH :
         (cluster_x() < MESH_MIDDLE) ? LINK_WEST  : LINK_EAST;
}

// Place of the cluster of a side
static inline uint8_t mesh_x(uint8_t side)
{
  return (side == LINK_WEST ) ? MESH_MIDDLE-1 : (side == LINK_EAST ) ? MESH_MIDDLE+1 : MESH_MIDDLE;
}

static inline uint8_t mesh_y(uint8_t side)
{
  return (side == LINK_SOUTH) ? MESH_MIDDLE-1 : (side == LINK_NORTH) ? MESH_MIDDLE+1 : MESH_MIDDLE;
}

#endif
