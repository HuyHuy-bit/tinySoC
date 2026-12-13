# Fill all 256 words before reading to expose aliases between rows.
.section .text
.globl _start
_start:
    li a0, 0x10000000
    addi a1, a0, 1024
    li a2, 0x01010101
    li a3, 0
fill:
    sw a3, 0(a0)
    add a3, a3, a2
    addi a0, a0, 4
    bne a0, a1, fill

    li a0, 0x10000000
    li a3, 0
readback:
    lw t0, 0(a0)
    bne t0, a3, fail
    add a3, a3, a2
    addi a0, a0, 4
    bne a0, a1, readback

    # The first unmapped address must not select row zero.
    li t0, -1
    sw t0, 0(a1)
    lw t1, 0(a1)
    bnez t1, fail
    lw t1, -1024(a1)
    bnez t1, fail

    # Signal success through GPIO before halting.
    li a0, 0x20000000
    li t0, 0x2005
    sw t0, 64(a0)
    sw zero, 68(a0)
    li t0, 1
    sw t0, 0(a0)
    ebreak
fail:
    j fail
