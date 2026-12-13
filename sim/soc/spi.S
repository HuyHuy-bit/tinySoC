# Mode 0 SPI on GPIO 0 MOSI, 1 SCK, 2 MISO, 3 active-low CS.
.section .text
.globl _start
_start:
    li a0, 0x20000000
    li t0, 0x69       # Bit-reversed 0x96 for the LSB-first shifter
    sw t0, 8(a0)
    li t0, 3
    sw t0, 4(a0)

    .macro emit slot, value
        li t0, \value
        sw t0, 64+4*\slot(a0)
    .endm
    emit  0, 0x1008   # Idle
    emit  1, 0x200b   # MISO is an input
    emit  2, 0x8007
    emit  3, 0x1000   # Select device
    emit  4, 0x3000   # Drive MOSI
    emit  5, 0x1022   # Raise SCK without changing MOSI
    emit  6, 0x4002   # Read MISO
    emit  7, 0x7000
    emit  8, 0x1020   # Lower SCK
    emit  9, 0x9004
    emit 10, 0x1008   # Release device
    emit 11, 0x0000

    li t0, 1
    sw t0, 0(a0)
poll:
    lw t0, 0(a0)
    andi t0, t0, 1
    bnez t0, poll
    lw t0, 12(a0)
    li t1, 0x3d
    bne t0, t1, fail
    ebreak
fail:
    j fail
