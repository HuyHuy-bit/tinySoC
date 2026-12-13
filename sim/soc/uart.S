# Send 0xa5 on GPIO 0 when GPIO 2 goes high.
.section .text
.globl _start
_start:
    li a0, 0x20000000
    li a1, 0x10000000

    # Exercise the last RAM word and both subword write sizes.
    li t0, 0x12345678
    sw t0, 1020(a1)
    li t0, 0xa5
    sb t0, 1021(a1)
    sh zero, 1022(a1)
    lw t0, 1020(a1)
    li t1, 0xa578
    bne t0, t1, fail
    lbu t0, 1021(a1)
    sw t0, 8(a0)
    li t0, 1
    sw t0, 4(a0)

    # PIO program, eight ticks per UART bit
    .macro emit slot, value
        li t0, \value
        sw t0, 64+4*\slot(a0)
    .endm
    emit  0, 0x1001  # Idle high
    emit  1, 0x2001  # Drive pin 0
    emit  2, 0x5006  # Wait for pin 2 high
    emit  3, 0x4002  # Sample pin 2
    emit  4, 0x8007  # Seven repeats after the first bit
    emit  5, 0x1000  # Start bit
    emit  6, 0x7006
    emit  7, 0x3000  # Shift out LSB
    emit  8, 0x7005
    emit  9, 0x9007  # Loop back to slot 7
    emit 10, 0x1001  # Stop bit
    emit 11, 0x7006
    emit 12, 0x0000

    li t0, 1
    sw t0, 0(a0)
poll:
    lw t1, 0(a0)
    andi t1, t1, 1
    bnez t1, poll
    lw t1, 12(a0)
    bne t1, t0, fail
    ebreak
fail:
    j fail
