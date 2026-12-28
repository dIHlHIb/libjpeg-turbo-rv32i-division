/* The store to 0x200000 starts the clock, the store to 0x200004 stops it. */
    .section .text.start,"ax"
    .global _start
_start:
    li   sp, 0x1ffff0
    li   t0, 0x200000
    sw   zero, 0(t0)
    call entry
    li   t0, 0x200000
    sw   a0, 4(t0)
1:  j    1b
