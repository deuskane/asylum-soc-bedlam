//-----------------------------------------------------------------------------
// Title      : I2C master
// Project    : Bedlam
//-----------------------------------------------------------------------------
// File       : i2c.h
// Author     : mrosiere
//-----------------------------------------------------------------------------
// Copyright (c) 2027
//-----------------------------------------------------------------------------
// Revisions  :
// Date        Version  Author   Description
// 2027-01-01  1.0      mrosiere Created
//-----------------------------------------------------------------------------

#ifndef _i2c_h_
#define _i2c_h_

#include "cpu.h"
#include "I2C_csr.h"

// isr, imr : end of the commands
#define I2C_DONE_MSK         0x10

// Commands of one byte, without ACK for the last one read
#define I2C_START            I2C_CMD_START_ENABLE_RAW
#define I2C_STOP             I2C_CMD_STOP_ENABLE_RAW
#define I2C_WRITE            I2C_CMD_OP_WRITE_RAW
#define I2C_READ             I2C_CMD_OP_READ_ACK_RAW
#define I2C_READ_LAST        I2C_CMD_OP_READ_NACK_RAW

// Master only, 100 kHz
#define i2c_setup(_BA_)                PORT_WR(_BA_,I2C_CFG,1<<I2C_CFG_ENABLE)

#define i2c_cmd(_BA_,_CMD_)            PORT_WR(_BA_,I2C_CMD,_CMD_)
#define i2c_tx(_BA_,_DATA_)            PORT_WR(_BA_,I2C_DATA,_DATA_)
#define i2c_rx(_BA_)                   PORT_RD(_BA_,I2C_DATA)
#define i2c_status(_BA_)               PORT_RD(_BA_,I2C_STATUS)

// End of the commands. Returns 1 if the slave has answered
static inline uint8_t i2c_end(uint32_t ba)
{
  while (i2c_status(ba) & (1<<I2C_STATUS_BUSY));
  return !(i2c_status(ba) & (1<<I2C_STATUS_NACK));
}

// Interrupt at the end of the commands
#define i2c_it_setup(_BA_)             do { PORT_WR(_BA_,I2C_ISR,I2C_DONE_MSK); PORT_WR(_BA_,I2C_IMR,I2C_DONE_MSK); } while (0)
#define i2c_it_clr(_BA_)               PORT_WR(_BA_,I2C_ISR,I2C_DONE_MSK)

#endif
