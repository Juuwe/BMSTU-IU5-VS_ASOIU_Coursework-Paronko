; Два BCD-разряда: R1 = 0x00..0x99. Одно действие до полного отпускания.
.equ BUTTONS, 0xF010
.equ DISPLAY, 0xF011
.text
    LI R1, 0
    STORE R1, DISPLAY(R0)
read_buttons:
    LOAD R2, BUTTONS(R0)
    CMPI R2, 0
    BEQ read_buttons
    CMPI R2, 1
    BEQ increment
    CMPI R2, 2
    BEQ decrement
    JUMP wait_release
increment:
    CMPI R1, 0x99
    BNE inc_digit
    LI R1, 0
    JUMP render
inc_digit:
    ANDI R3, R1, 0x0F
    CMPI R3, 9
    BNE inc_one
    ADDI R1, R1, 6
inc_one:
    ADDI R1, R1, 1
    JUMP render
decrement:
    CMPI R1, 0
    BNE dec_digit
    LI R1, 0x99
    JUMP render
dec_digit:
    ANDI R3, R1, 0x0F
    CMPI R3, 0
    BNE dec_one
    SUBI R1, R1, 6
dec_one:
    SUBI R1, R1, 1
render:
    STORE R1, DISPLAY(R0)
wait_release:
    LOAD R2, BUTTONS(R0)
    CMPI R2, 0
    BNE wait_release
    JUMP read_buttons
