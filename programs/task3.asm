; Удаление подряд идущих дубликатов, длина 0..255.
.equ LENGTH, 0x00ff
.text
    ADDI R1, R0, 0
    LOAD R2, LENGTH(R0)
    CMPI R2, 0
    BEQ done
    LOAD R3, 0(R1)
    ADDI R4, R0, 1
loop:
    CMP R4, R2
    BEQ done
    ADD R5, R1, R4
    LOAD R6, 0(R5)
    CMP R6, R3
    BEQ duplicate
    ADD R3, R6, R0
    JUMP next
duplicate:
    STORE R0, 0(R5)
next:
    ADDI R4, R4, 1
    JUMP loop
done:
    HALT
