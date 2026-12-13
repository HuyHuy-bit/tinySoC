# Dedicated firmware exercising all 10 PIO opcodes, divider=0 and >0,
# delay=0 and >0, count=0 and >0, loop taken/fallthrough, wait 0/1,
# masked SET vs mask=0 SET, PC wrap 15->0, and ignored writes while running.
.section .text
.globl _start
_start:
    li a0, 0x20000000

    .macro emit slot, value
        li t0, \value
        sw t0, 64+4*\slot(a0)
    .endm

    # --- Phase 1: DIV=1 (divider > 0), all opcodes 0..9 + WAIT 1/0 + masked SET ---
    li t0, 0x2         # TX data = 0b10 (shifted LSB first across 2 iterations)
    sw t0, 8(a0)
    li t0, 1           # DIV = 1 (2 clocks per tick)
    sw t0, 4(a0)

    emit  0, 0x2003    # DIR: pins 0,1 output; 2,3 input
    emit  1, 0x1002    # SET mask=0 (all), val=2 (pin1=1, pin0=0)
    emit  2, 0x1011    # SET mask=1 (pin0 only), val=1 -> gpio_out=3
    emit  3, 0x8000    # COUNT 0
    emit  4, 0x9000    # LOOP 0 (count==0 -> fallthrough)
    emit  5, 0x7000    # DELAY 0 (0 extra ticks)
    emit  6, 0x7002    # DELAY 2 (2 extra ticks)
    emit  7, 0x5006    # WAIT pin 2 == 1
    emit  8, 0x5002    # WAIT pin 2 == 0
    emit  9, 0x8001    # COUNT 1 (2 iterations)
    emit 10, 0x3000    # OUT pin 0 from TX[0]
    emit 11, 0x4002    # IN pin 2 into RX[0]
    emit 12, 0x900a    # LOOP 10 (taken once, then fallthrough)
    emit 13, 0x600f    # JMP slot 15
    emit 14, 0x0000    # unreachable
    emit 15, 0x0000    # STOP

    li t0, 1
    sw t0, 0(a0)       # CTRL = 1 (start)

    # Attempt writes to DIV, TX, and slot 14 while PIO is running (PIO-01 must ignore!)
    li t1, 0x99
    sw t1, 4(a0)
    sw t1, 8(a0)
    sw t1, 64+4*14(a0)

poll1:
    lw t0, 0(a0)
    andi t0, t0, 1
    bnez t0, poll1

    # Verify DIV remained 1 and RX sampled 0 (pin 2 was 0 when IN ran)
    lw t0, 4(a0)
    li t1, 1
    bne t0, t1, fail
    lw t0, 12(a0)
    bnez t0, fail

    # --- Phase 2: DIV=0 (divider == 0) + PC wrap from slot 15 -> slot 0 ---
    sw zero, 4(a0)     # DIV = 0
    emit  0, 0x1005    # SET val=5
    emit  1, 0x9003    # LOOP 3 (count==0 initially -> fallthrough; count==1 after wrap -> STOP)
    emit  2, 0x600e    # JMP 14
    emit  3, 0x0000    # STOP
    emit 14, 0x8001    # COUNT 1
    emit 15, 0x100a    # SET val=0xa, wraps PC 15 -> 0

    li t0, 1
    sw t0, 0(a0)
poll2:
    lw t0, 0(a0)
    andi t0, t0, 1
    bnez t0, poll2

    # Check PINS: gpio_out should be 5 (from slot 0 after wrap), gpio_oe should be 3
    lw t0, 16(a0)
    srli t0, t0, 4
    andi t0, t0, 0xff
    li t1, 0x35        # oe=3, out=5
    bne t0, t1, fail
    ebreak

fail:
    j fail
