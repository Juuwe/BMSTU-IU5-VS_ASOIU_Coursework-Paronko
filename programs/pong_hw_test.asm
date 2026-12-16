; Интеграционная проверка игровой команды и периферии.
.text
    LI R1, 7
    LI R2, 7
    COLLISION_CHK R3, R1, R2
    STORE R3, 0x0200(R0)
    BEQ bad
    LI R2, 8
    COLLISION_CHK R3, R1, R2
    STORE R3, 0x0201(R0)
    BNE bad
    LOAD R4, 0xF000(R0)
    STORE R4, 0x0202(R0)
    LI R4, 0x1234
    STORE R4, 0xF001(R0)
    LOAD R5, 0xF001(R0)
    STORE R5, 0x0203(R0)
    LI R4, 0x55
    STORE R4, 0x1000(R0)
    LOAD R4, 0xF010(R0)
    STORE R4, 0x0204(R0)
    LI R4, 0xAB42
    STORE R4, 0xF011(R0)
    LOAD R4, 0xF011(R0)
    STORE R4, 0x0205(R0)
    HALT
bad:
    LI R7, 0xBAD
    STORE R7, 0x0206(R0)
    HALT
