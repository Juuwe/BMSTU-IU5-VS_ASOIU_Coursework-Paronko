; Pong: горизонтальный мяч, ракетки высотой в одну клетку.
.equ BUTTONS, 0xF000
.equ SCORE, 0xF001
.equ VIDEO, 0x1000
.equ BITS, 0x0100
.equ BALL_X, 0x0300
.equ DIRECTION, 0x0301
.equ LEFT_Y, 0x0302
.equ RIGHT_Y, 0x0303
.equ SCORE_VALUE, 0x0304
.equ FRAME_READY, 0x0305
.equ SERVE_WAIT, 0x0306
.text
    LI R1, 3
    STORE R1, BALL_X(R0)
    STORE R1, LEFT_Y(R0)
    STORE R1, RIGHT_Y(R0)
    STORE R0, DIRECTION(R0)
    STORE R0, SCORE_VALUE(R0)
    STORE R0, SERVE_WAIT(R0)
    STORE R0, SCORE(R0)
loop:
    LOAD R7, BUTTONS(R0)
    LOAD R3, LEFT_Y(R0)
    LOAD R4, RIGHT_Y(R0)
    ; Левый игрок: 01 вверх, 10 вниз, 00/11 без движения.
    ANDI R5, R7, 3
    CMPI R5, 1
    BNE left_down
    CMPI R3, 0
    BEQ left_done
    SUBI R3, R3, 1
    JUMP left_done
left_down:
    CMPI R5, 2
    BNE left_done
    CMPI R3, 7
    BEQ left_done
    ADDI R3, R3, 1
left_done:
    ; Правый игрок: 0100 вверх, 1000 вниз.
    ANDI R5, R7, 12
    CMPI R5, 4
    BNE right_down
    CMPI R4, 0
    BEQ right_done
    SUBI R4, R4, 1
    JUMP right_done
right_down:
    CMPI R5, 8
    BNE right_done
    CMPI R4, 7
    BEQ right_done
    ADDI R4, R4, 1
right_done:
    STORE R3, LEFT_Y(R0)
    STORE R4, RIGHT_Y(R0)
    ; Очистить восемь строк, затем добавить ракетки и мяч.
    LI R5, VIDEO
    LI R6, 8
clear:
    STORE R0, 0(R5)
    ADDI R5, R5, 1
    SUBI R6, R6, 1
    BNE clear
    LI R5, VIDEO
    ADD R5, R5, R3
    LI R6, 1
    STORE R6, 0(R5)
    LI R5, VIDEO
    ADD R5, R5, R4
    LOAD R6, 0(R5)
    ORI R6, R6, 0x80
    STORE R6, 0(R5)
    LOAD R1, BALL_X(R0)
    LI R5, BITS
    ADD R5, R5, R1
    LOAD R6, 0(R5)
    LOAD R5, VIDEO + 3(R0)
    OR R5, R5, R6
    STORE R5, VIDEO + 3(R0)
    ; Отметка после завершения всех записей видеопамяти.
    STORE R0, FRAME_READY(R0)
    ; Во время ожидания подачи продолжаем опрашивать кнопки и рисовать поле.
    LOAD R7, SERVE_WAIT(R0)
    CMPI R7, 0
    BEQ move_ball
    SUBI R7, R7, 1
    STORE R7, SERVE_WAIT(R0)
    JUMP normal_delay
move_ball:
    ; Движение: 0 вправо, 1 влево. Столкновение только на краю.
    LOAD R2, DIRECTION(R0)
    CMPI R2, 0
    BNE moving_left
    CMPI R1, 7
    BNE step_right
    LI R6, 3
    COLLISION_CHK R5, R6, R4
    BEQ right_missed
    LI R2, 1
    STORE R2, DIRECTION(R0)
    SUBI R1, R1, 1
    JUMP save_ball
step_right:
    ADDI R1, R1, 1
    JUMP save_ball
moving_left:
    CMPI R1, 0
    BNE step_left
    LI R6, 3
    COLLISION_CHK R5, R6, R3
    BEQ left_missed
    STORE R0, DIRECTION(R0)
    ADDI R1, R1, 1
    JUMP save_ball
step_left:
    SUBI R1, R1, 1
    JUMP save_ball
right_missed:
    ; Младший байт счёта — левый игрок; счёт по модулю 256.
    LOAD R5, SCORE_VALUE(R0)
    ANDI R6, R5, 0xff00
    ANDI R5, R5, 0x00ff
    ADDI R5, R5, 1
    ANDI R5, R5, 0x00ff
    OR R5, R5, R6
    STORE R5, SCORE_VALUE(R0)
    STORE R5, SCORE(R0)
    LI R1, 3
    LI R2, 1
    STORE R2, DIRECTION(R0)
    LI R2, 6
    STORE R2, SERVE_WAIT(R0)
    JUMP save_ball
left_missed:
    ; Старший байт — правый игрок; счёт по модулю 256.
    LOAD R5, SCORE_VALUE(R0)
    ADDI R5, R5, 0x100
    STORE R5, SCORE_VALUE(R0)
    STORE R5, SCORE(R0)
    LI R1, 3
    STORE R0, DIRECTION(R0)
    LI R2, 6
    STORE R2, SERVE_WAIT(R0)
save_ball:
    STORE R1, BALL_X(R0)
    ; После гола сразу перерисовываем центр, до задержки подачи.
    LOAD R7, SERVE_WAIT(R0)
    CMPI R7, 0
    BNE loop
    ; Задержка в тактах процессора; темп задаёт частота симуляции.
normal_delay:
    LI R7, 128
delay:
    SUBI R7, R7, 1
    BNE delay
    JUMP loop
.data
.org BITS
.word 1, 2, 4, 8, 16, 32, 64, 128
