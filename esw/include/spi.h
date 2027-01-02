//-----------------------------------------------------------------------------
// Title      : SPI master
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : spi.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _spi_h_
#define _spi_h_

#include "cpu.h"
#include "SPI_csr.h"

// Interrupt (bit of isr and imr) : end of the transaction
#define SPI_DONE_MSK         0x10

// Commands of one byte. SPI_LAST : release CS# after it, SPI_OCTAL : 8 data lines
#define SPI_SEND             SPI_CMD_ENABLE_TX_ENABLE_RAW
#define SPI_RECEIVE          SPI_CMD_ENABLE_RX_ENABLE_RAW
#define SPI_LAST             SPI_CMD_LAST_ENABLE_RAW
#define SPI_OCTAL            SPI_CMD_SIZE_OCTAL_RAW

// Slave _CS_ (0 to 3), mode 0, SCLK = clock / (2 * (_RATIO_ + 1))
#define spi_setup(_BA_,_CS_,_RATIO_)   do { PORT_WR(_BA_,SPI_PRESCALER,_RATIO_); PORT_WR(_BA_,SPI_CFG,((_CS_)<<SPI_CFG_CS)|(1<<SPI_CFG_SPI_ENABLE)); } while (0)

#define spi_cmd(_BA_,_CMD_)            PORT_WR(_BA_,SPI_CMD,_CMD_)
#define spi_tx(_BA_,_DATA_)            PORT_WR(_BA_,SPI_DATA,_DATA_)
#define spi_rx(_BA_)                   PORT_RD(_BA_,SPI_DATA)
#define spi_is_busy(_BA_)              (PORT_RD(_BA_,SPI_STATUS) & (1<<SPI_STATUS_BUSY))

#define spi_it_setup(_BA_)             do { PORT_WR(_BA_,SPI_ISR,SPI_DONE_MSK); PORT_WR(_BA_,SPI_IMR,SPI_DONE_MSK); } while (0)
#define spi_it_clr(_BA_)               PORT_WR(_BA_,SPI_ISR,SPI_DONE_MSK)

#endif
