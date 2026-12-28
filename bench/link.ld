ENTRY(_start)
SECTIONS {
  . = 0;
  .text   : { *(.text.start) *(.text .text.*) }
  .rodata : { *(.rodata .rodata.* .srodata*) }
  .data   : { *(.data .data.* .sdata*) }
  .bss    : { *(.bss .bss.* .sbss*) *(COMMON) }
  ASSERT(. < 0x80000, "program too large")
}
