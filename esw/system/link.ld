/* Linker script of a compute cluster : same map as hdl/Bedlam_pkg.vhd */
OUTPUT_ARCH(riscv)
ENTRY(_start)

/* Sizes in bytes : --defsym=<name>=<bytes> in the cflags to change them */
_rom_size   = DEFINED(_rom_size)   ? _rom_size   : 4K;
_ram_size   = DEFINED(_ram_size)   ? _ram_size   : 1K;
_stack_size = DEFINED(_stack_size) ? _stack_size : 128; /* of each hart */

MEMORY
{
  ROM (rx)  : ORIGIN = 0x00000000, LENGTH = _rom_size
  RAM (rw)  : ORIGIN = 0x00C00000, LENGTH = _ram_size
}

SECTIONS
{
  .text :
  {
    *(.text.init)
    *(.text)
    *(.text.*)
  } > ROM

  /* The harts only fetch instructions from the ROM : no constant, no initial value */
  .rodata :
  {
    *(.rodata)
    *(.rodata.*)
    *(.srodata)
    *(.srodata.*)
    ASSERT(SIZEOF(.rodata) == 0 , "Error: .rodata section is not empty");
  } > ROM

  .data :
  {
    *(.data)
    *(.data.*)
    *(.sdata)
    *(.sdata.*)
    ASSERT(SIZEOF(.data) == 0 , "Error: .data section is not empty");
  } > RAM

  /* Shared by the harts, cleared by hart 0 (start.S) */
  .bss :
  {
    . = ALIGN(4);
    _bss_start = .;
    *(.bss)
    *(.bss.*)
    *(.sbss)
    *(.sbss.*)
    *(.scommon)
    *(COMMON)
    . = ALIGN(4);
    _ebss = .;
  } > RAM

  /* One stack per hart, from the top of the RAM (_nb_hart : start.S) */
  _estack = ORIGIN(RAM) + LENGTH(RAM);
  ASSERT(_stack_size % 16 == 0, "Error: the stack size is not a multiple of 16")
  ASSERT(_estack - _ebss >= _nb_hart * _stack_size, "Error: not enough space left in the RAM for the stacks")
}
