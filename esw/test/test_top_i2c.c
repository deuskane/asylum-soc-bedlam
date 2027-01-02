//-----------------------------------------------------------------------------
// Title      : Test of the I2C in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_i2c.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Two bytes written in the slave 0x50, then two bytes read
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
// 2027-01-02  1.1      mrosiere Interrupt
//-----------------------------------------------------------------------------

#include "gic.h"
#include "i2c.h"
#include "test_top.h"

#define SLAVE 0x50

volatile uint8_t it_nb;

ISR_FCT
{
  i2c_it_clr(I2C);
  gic_clr(GIC(HART_IT),GIC_I2C_MSK);
  it_nb++;
}

void main(void)
{
  if (cpu_hart() == HART_IT)
    {
      i2c_it_setup(I2C);
      interrupt_setup(isr);
      gic_it_enable(GIC(HART_IT),GIC_I2C_MSK);
      interrupt_enable();
    }
  test_barrier();

  if (cpu_hart() == 0)
    {
      i2c_setup(I2C);

      // The bytes before the commands : the START waits for the first command
      i2c_tx (I2C,2*SLAVE);
      i2c_tx (I2C,0xA5);
      i2c_tx (I2C,0x5A);
      i2c_cmd(I2C,I2C_START|I2C_WRITE);
      i2c_cmd(I2C,I2C_WRITE);
      i2c_cmd(I2C,I2C_WRITE|I2C_STOP);
      while (it_nb == 0);
      test_check(1,i2c_end(I2C));

      i2c_tx (I2C,2*SLAVE+1);
      i2c_cmd(I2C,I2C_START|I2C_WRITE);
      i2c_cmd(I2C,I2C_READ);
      i2c_cmd(I2C,I2C_READ_LAST|I2C_STOP);
      while (it_nb == 1);
      test_check(2,i2c_end(I2C));
      test_check(3,i2c_rx(I2C) == 0x3C);
      test_check(4,i2c_rx(I2C) == 0xC3);
      test_check(5,it_nb == 2);
    }

  test_pass();
}
