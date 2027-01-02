//-----------------------------------------------------------------------------
// Title      : Test of the SPI in Bedlam_top
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : test_top_spi.c
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Description:
// Each slave answers the opposite of the byte sent : at the same time for the
// slaves 0 to 2, after it and on 8 data lines for the slave 3
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#include "gic.h"
#include "spi.h"
#include "test_top.h"

volatile uint8_t it_nb;

ISR_FCT
{
  spi_it_clr(SPI);
  gic_clr(GIC(HART_IT),GIC_SPI_MSK);
  it_nb++;
}

void main(void)
{
  uint8_t s;

  if (cpu_hart() == HART_IT)
    {
      spi_it_setup(SPI);
      interrupt_setup(isr);
      gic_it_enable(GIC(HART_IT),GIC_SPI_MSK);
      interrupt_enable();
    }
  test_barrier();

  if (cpu_hart() == 0)
    {
      for (s=0; s<3; s++)
        {
          spi_setup(SPI,s,3);
          spi_tx (SPI,0xA4+s);
          spi_cmd(SPI,SPI_SEND|SPI_RECEIVE|SPI_LAST);
          while (it_nb == s);
          test_check(1+s,spi_rx(SPI) == (uint8_t)~(0xA4+s));
        }

      spi_setup(SPI,3,3);
      spi_tx (SPI,0x5C);
      spi_cmd(SPI,SPI_SEND|SPI_OCTAL);
      spi_cmd(SPI,SPI_RECEIVE|SPI_OCTAL|SPI_LAST);
      while (it_nb == 3);
      test_check(4,spi_rx(SPI) == 0xA3);
      test_check(5,it_nb == 4 && !spi_is_busy(SPI));
    }

  test_pass();
}
