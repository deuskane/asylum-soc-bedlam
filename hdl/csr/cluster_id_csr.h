#ifndef CLUSTER_ID_REGISTERS_H
#define CLUSTER_ID_REGISTERS_H

#include <stdint.h>

// Module      : cluster_id
// Description : Place of the cluster on the grid
// Width       : 8

//==================================
// Register    : x
// Description : X of the cluster, bits 31:28 of its addresses
// Address     : 0x0
//==================================
#define CLUSTER_ID_X 0x0

// Field       : x.value
// Description : 0 (west) to 15 (east)
// Range       : [3:0]
#define CLUSTER_ID_X_VALUE      0
#define CLUSTER_ID_X_VALUE_MASK 15

//==================================
// Register    : y
// Description : Y of the cluster, bits 27:24 of its addresses
// Address     : 0x1
//==================================
#define CLUSTER_ID_Y 0x1

// Field       : y.value
// Description : 0 (south) to 15 (north)
// Range       : [3:0]
#define CLUSTER_ID_Y_VALUE      0
#define CLUSTER_ID_Y_VALUE_MASK 15

//----------------------------------
// Structure cluster_id_t
//----------------------------------
typedef struct {
  uint8_t x; // 0x0
  uint8_t y; // 0x1
} cluster_id_t;

#endif // CLUSTER_ID_REGISTERS_H
