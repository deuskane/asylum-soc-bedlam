//-----------------------------------------------------------------------------
// Title      : Test of the bus between clusters
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_mesh_bus.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Four compute clusters around a connectivity cluster (tb_Bedlam_mesh), on one
// bus. They access each other at the same time, then share a peripheral
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "mesh.h"
#include "swirq.h"
#include "test.h"
#include "PWM_csr.h"
#include "spinlock_csr.h"

#define NB_ROUND  32
#define NB_COUNT  16

// What is here at the address _ADDR_, in the cluster of a side
#define THERE(_SIDE_,_ADDR_)  CLUSTER_ADDR(mesh_x(_SIDE_),mesh_y(_SIDE_),_ADDR_)

#define LOCK      (CLUSTER_BASE(MESH_MIDDLE,MESH_MIDDLE)+CONNECTIVITY_SPINLOCK)
#define COUNT     (CLUSTER_BASE(MESH_MIDDLE,MESH_MIDDLE)+CONNECTIVITY_PWM)

volatile uint8_t round_nb[LINK_NB];            // Written by the cluster of each side
volatile uint8_t it_nb;

ISR_FCT
{
  swirq_clr(0);
  it_nb++;
}

void main(void)
{
  uint8_t side = mesh_side();
  uint8_t wait;
  uint8_t s;
  uint8_t i;

  interrupt_setup(isr);
  gic_it_enable(GIC(0),GIC_SWIRQ_MSK);
  interrupt_enable();

  // RAM of each cluster : a round ends when every cluster has written it here.
  // Written again during the wait : the first ones are lost if the other
  // cluster has not cleared its .bss yet
  for (i=1; i<=NB_ROUND; i++)
    do
      {
        wait = 0;
        for (s=0; s<LINK_NB; s++)
          {
            PORT_WR(THERE(s,&round_nb[side]),0,i);
            if ((int8_t)(round_nb[s] - i) < 0)
              wait = 1;
          }
      }
    while (wait);

  for (s=0; s<LINK_NB; s++)
    test_check(1,PORT_RD(THERE(s,&round_nb[side]),0) == NB_ROUND);

  // Interrupt of the cluster of the other side
  PORT_WR(THERE(LINK_OPPOSITE(side),SWIRQ(0)),GPIO_DATA,1);
  while (it_nb == 0);
  test_check(2,it_nb == 1);

  // One count for all the clusters, in a register of the connectivity cluster
  for (i=0; i<NB_COUNT; i++)
    {
      while (PORT_RD(LOCK,SPINLOCK_LOCK0) != 0);
      PORT_WR(COUNT,PWM_DUTY,PORT_RD(COUNT,PWM_DUTY)+1);
      PORT_WR(LOCK,SPINLOCK_LOCK0,0);
    }
  while (PORT_RD(COUNT,PWM_DUTY) != LINK_NB*NB_COUNT);

  test_check(3,it_nb == 1);
  test_pass();
}
