# A second personality for the same PIO engine.
.section .text
.globl _start
_start:
    li a0, 0x20000000
    li t0, 0x2008
    sw t0, 64(a0)     # Drive GPIO 3
    li t0, 0x1008
    sw t0, 68(a0)     # High for one tick
    li t0, 0x1000
    sw t0, 72(a0)     # Low for two ticks
    li t0, 0x6001
    sw t0, 76(a0)     # Jump to slot 1
    li t0, 1
    sw t0, 0(a0)
    ebreak
