;===============================================================================
; ATmega32 DC Motor Speed Controller (AVRASM2 Assembly Version)
;===============================================================================
; Converted from the C project in src/:
;   main.c, config.h, LCD.c, motor.c, indicators.c, buttons.c, encoder.c
;
; Target MCU : ATmega32 @ F_CPU = 1 MHz
; Assembler  : Atmel AVR Assembler 2 (avrasm2.exe)
;
; Key design choices to keep the assembly simple:
;   - All variables live in SRAM (.dseg) with clear names.
;   - Subroutines only use temporary registers (r16..r25, X, Z).
;   - Open-loop PWM scaling: pwm = (speed * 255) / 130.
;   - Encoder RPM uses simplified exact integer math:
;       (pps * 600 + 2574) / 5148  ==  (pps * 50 + 214) / 429
;===============================================================================

.include "m32def.inc"

;-------------------------------------------------------------------------------
; Pin & Constant Definitions (matches src/config.h, buttons.c, encoder.h)
;-------------------------------------------------------------------------------

; LCD pins (8-bit data on PORTC, control on PORTA)
.equ LCD_DATA_DDR    = DDRC
.equ LCD_DATA_PORT   = PORTC
.equ LCD_CTRL_DDR    = DDRA
.equ LCD_CTRL_PORT   = PORTA
.equ LCD_EN          = PA5
.equ LCD_RW          = PA6
.equ LCD_RS          = PA7

; Motor driver pins (L298N on PORTB, OC0 PWM on PB3)
.equ MOTOR_DDR       = DDRB
.equ MOTOR_PORT      = PORTB
.equ MOTOR_IN1       = PB0
.equ MOTOR_IN2       = PB1
.equ MOTOR_ENA       = PB3

; Pushbuttons (active-LOW with internal pull-ups on PORTA)
.equ BTN_DDR         = DDRA
.equ BTN_PORT        = PORTA
.equ BTN_PIN         = PINA
.equ BTN_INC         = PA0
.equ BTN_DEC         = PA1
.equ BTN_DEBOUNCE_MS = 20
.equ BTN_SPEED_MIN   = 0
.equ BTN_SPEED_MAX   = 130
.equ BTN_SPEED_STEP  = 5

; Switches (active-LOW with internal pull-ups on PORTD)
.equ SW_DDR          = DDRD
.equ SW_PORT         = PORTD
.equ SW_PIN          = PIND
.equ SW_DIR          = PD5
.equ SW_STOP         = PD6

; Quadrature Hall encoder (PORTD)
.equ ENC_DDR         = DDRD
.equ ENC_PORT        = PORTD
.equ ENC_PIN         = PIND
.equ ENC_PHASE_A     = PD2          ; INT0
.equ ENC_PHASE_B     = PD3
.equ ENC_BUCKETS     = 5
.equ ENC_OCR1A_VAL   = 3124         ; (1000000 / (64 * 5)) - 1  (200 ms period)
.equ ENC_DIR_STOP    = 0
.equ ENC_DIR_CW      = 1
.equ ENC_DIR_CCW     = 2

; Indicator LEDs & buzzer (PORTB)
.equ IND_DDR         = DDRB
.equ IND_PORT        = PORTB
.equ LED_GREEN       = PB4          ; CW
.equ LED_YELLOW      = PB5          ; CCW
.equ LED_RED         = PB6          ; Stop / E-Stop
.equ BUZZER          = PB7          ; E-Stop buzzer

; Control loop timing (10 ms main loop tick)
.equ LCD_UPDATE_TICKS = 20          ; 20 * 10 ms = 200 ms
.equ MAIN_LOOP_MS     = 10

;-------------------------------------------------------------------------------
; SRAM Variables (.dseg)
;-------------------------------------------------------------------------------
.dseg
.org SRAM_START

; Button state (buttons.c)
btn_speed:             .byte 1
inc_was_pressed:       .byte 1
dec_was_pressed:       .byte 1

; Encoder state (encoder.c)
current_bucket_pulses: .byte 2      ; uint16_t (low byte first)
pulses_per_second:     .byte 2      ; uint16_t
encoder_dir:           .byte 1      ; 0=STOP, 1=CW, 2=CCW
pulse_buckets:         .byte 10     ; 5 x uint16_t sliding window
bucket_idx:            .byte 1      ; 0..4
bucket_sum:            .byte 2      ; uint16_t

; Main loop state (main.c)
lcd_tick:              .byte 1
cur_speed:             .byte 1
cmd_str_addr:          .byte 2      ; Flash byte address of row-1 status string

;-------------------------------------------------------------------------------
; Code Segment & Interrupt Vectors (.cseg)
;-------------------------------------------------------------------------------
.cseg

.org 0x0000
    jmp RESET                       ; Reset vector

.org INT0addr
    jmp ISR_INT0                    ; External Interrupt 0 (Encoder Phase A)

.org OC1Aaddr
    jmp ISR_TIMER1_COMPA            ; Timer1 Compare Match A (200 ms window)

.org 0x002A

;===============================================================================
; RESET & MAIN LOOP (main.c)
;===============================================================================
RESET:
    ; Initialize stack pointer to top of SRAM (RAMEND = 0x085F)
    ldi r16, high(RAMEND)
    out SPH, r16
    ldi r16, low(RAMEND)
    out SPL, r16

    ; Initialize peripherals
    rcall LCD_init
    rcall ENCODER_init
    rcall BTN_init
    rcall SW_init
    rcall MOTOR_init
    rcall IND_init

    ; Enable global interrupts
    sei

    ; Start at 20 so the LCD draws immediately on first loop
    ldi r16, LCD_UPDATE_TICKS
    sts lcd_tick, r16

MAIN_LOOP:
    ; 1. Read buttons and save commanded target speed (RPM)
    rcall BTN_updateSpeed
    rcall BTN_getSpeed
    sts cur_speed, r16

    ; 2. Read active-LOW control switches
    ;    r22 = stop_active, r23 = reverse_dir
    ldi r22, 1
    sbic SW_PIN, SW_STOP
    clr r22

    ldi r23, 1
    sbic SW_PIN, SW_DIR
    clr r23

    ; 3. Drive motor based on switches and target speed
    tst r22
    brne main_state_estop           ; If stop_active != 0 -> E-STOP

    lds r16, cur_speed
    tst r16
    breq main_state_idle            ; If speed == 0 -> IDLE

    ; --- Running state (open-loop PWM from target speed) ---
    rcall SPEED_to_PWM              ; Converts r16 (0..130) -> PWM (0..255)
    tst r23
    brne main_state_ccw

    ; --- CW ---
    rcall MOTOR_CLK_W
    rcall IND_setCW
    ldi r16, low(STR_CW << 1)
    ldi r17, high(STR_CW << 1)
    rjmp main_save_cmd_str

main_state_ccw:
    ; --- CCW ---
    rcall MOTOR_CCLK_W
    rcall IND_setCCW
    ldi r16, low(STR_CCW << 1)
    ldi r17, high(STR_CCW << 1)
    rjmp main_save_cmd_str

main_state_estop:
    rcall MOTOR_STOP
    rcall IND_setEmergencyStop
    ldi r16, low(STR_ESTOP << 1)
    ldi r17, high(STR_ESTOP << 1)
    rjmp main_save_cmd_str

main_state_idle:
    rcall MOTOR_STOP
    rcall IND_setStop
    ldi r16, low(STR_IDL << 1)
    ldi r17, high(STR_IDL << 1)

main_save_cmd_str:
    sts cmd_str_addr, r16
    sts cmd_str_addr + 1, r17

    ; 4. Refresh LCD every ~200 ms (lcd_tick >= 20)
    lds r16, lcd_tick
    cpi r16, LCD_UPDATE_TICKS
    brlo main_skip_lcd

    clr r16
    sts lcd_tick, r16

    ; Row 1: "C-RPM:<speed left-aligned 3> <cmd_str 6>"
    ldi r16, 0x80
    rcall LCD_Command

    ldi ZL, low(STR_CRPM << 1)
    ldi ZH, high(STR_CRPM << 1)
    rcall LCD_PrintFlashStr

    lds r24, cur_speed
    clr r25
    rcall LCD_PrintUintLeft3

    ldi r16, ' '
    rcall LCD_Data

    lds ZL, cmd_str_addr
    lds ZH, cmd_str_addr + 1
    rcall LCD_PrintFlashStr

    ; Row 2: "E-RPM:<rpm left-aligned 3> <enc_str 6>"
    ldi r16, 0xC0
    rcall LCD_Command

    ldi ZL, low(STR_ERPM << 1)
    ldi ZH, high(STR_ERPM << 1)
    rcall LCD_PrintFlashStr

    rcall ENCODER_get_rpm           ; Returns measured RPM in r25:r24
    rcall LCD_PrintUintLeft3

    ldi r16, ' '
    rcall LCD_Data

    rcall ENCODER_get_direction     ; Returns dir in r16
    cpi r16, ENC_DIR_CW
    breq main_enc_cw
    cpi r16, ENC_DIR_CCW
    breq main_enc_ccw

    ldi ZL, low(STR_STOP << 1)
    ldi ZH, high(STR_STOP << 1)
    rjmp main_enc_print

main_enc_cw:
    ldi ZL, low(STR_CW << 1)
    ldi ZH, high(STR_CW << 1)
    rjmp main_enc_print

main_enc_ccw:
    ldi ZL, low(STR_CCW << 1)
    ldi ZH, high(STR_CCW << 1)

main_enc_print:
    rcall LCD_PrintFlashStr

main_skip_lcd:
    lds r16, lcd_tick
    inc r16
    sts lcd_tick, r16

    ldi r16, MAIN_LOOP_MS
    rcall DELAY_MS

    rjmp MAIN_LOOP

;===============================================================================
; SWITCHES (main.c: SW_init)
;===============================================================================
SW_init:
    cbi SW_DDR, SW_DIR              ; PD5 as input
    cbi SW_DDR, SW_STOP             ; PD6 as input
    sbi SW_PORT, SW_DIR             ; Enable pull-up on PD5
    sbi SW_PORT, SW_STOP            ; Enable pull-up on PD6
    ret

;===============================================================================
; BUTTONS (buttons.c)
;===============================================================================
BTN_init:
    clr r16
    sts btn_speed, r16
    sts inc_was_pressed, r16
    sts dec_was_pressed, r16

    cbi BTN_DDR, BTN_INC            ; PA0 as input
    cbi BTN_DDR, BTN_DEC            ; PA1 as input
    sbi BTN_PORT, BTN_INC           ; Enable pull-up on PA0
    sbi BTN_PORT, BTN_DEC           ; Enable pull-up on PA1
    ret

BTN_updateSpeed:
    ; --- Increase speed button (PA0, active-LOW) ---
    sbic BTN_PIN, BTN_INC
    rjmp btn_inc_not_low

    lds r16, inc_was_pressed
    tst r16
    brne btn_check_dec              ; Already handled this press

    ldi r16, BTN_DEBOUNCE_MS
    rcall DELAY_MS
    sbic BTN_PIN, BTN_INC
    rjmp btn_check_dec              ; Bounce / released

    lds r16, btn_speed
    cpi r16, (BTN_SPEED_MAX - BTN_SPEED_STEP + 1)
    brsh btn_inc_clamp
    subi r16, -BTN_SPEED_STEP       ; btn_speed += 5
    rjmp btn_inc_store
btn_inc_clamp:
    ldi r16, BTN_SPEED_MAX
btn_inc_store:
    sts btn_speed, r16
    ldi r16, 1
    sts inc_was_pressed, r16
    rjmp btn_check_dec

btn_inc_not_low:
    lds r16, inc_was_pressed
    tst r16
    breq btn_check_dec

    ldi r16, BTN_DEBOUNCE_MS
    rcall DELAY_MS
    sbis BTN_PIN, BTN_INC
    rjmp btn_check_dec              ; Still low (bounce)
    clr r16
    sts inc_was_pressed, r16

    ; --- Decrease speed button (PA1, active-LOW) ---
btn_check_dec:
    sbic BTN_PIN, BTN_DEC
    rjmp btn_dec_not_low

    lds r16, dec_was_pressed
    tst r16
    brne btn_done                   ; Already handled this press

    ldi r16, BTN_DEBOUNCE_MS
    rcall DELAY_MS
    sbic BTN_PIN, BTN_DEC
    rjmp btn_done                   ; Bounce / released

    lds r16, btn_speed
    cpi r16, (BTN_SPEED_MIN + BTN_SPEED_STEP)
    brlo btn_dec_clamp
    subi r16, BTN_SPEED_STEP        ; btn_speed -= 5
    rjmp btn_dec_store
btn_dec_clamp:
    ldi r16, BTN_SPEED_MIN
btn_dec_store:
    sts btn_speed, r16
    ldi r16, 1
    sts dec_was_pressed, r16
    ret

btn_dec_not_low:
    lds r16, dec_was_pressed
    tst r16
    breq btn_done

    ldi r16, BTN_DEBOUNCE_MS
    rcall DELAY_MS
    sbis BTN_PIN, BTN_DEC
    rjmp btn_done                   ; Still low (bounce)
    clr r16
    sts dec_was_pressed, r16

btn_done:
    ret

; Returns btn_speed in r16
BTN_getSpeed:
    lds r16, btn_speed
    ret

;===============================================================================
; MOTOR DRIVER (motor.c)
;===============================================================================
MOTOR_init:
    sbi MOTOR_DDR, MOTOR_IN1
    sbi MOTOR_DDR, MOTOR_IN2
    sbi MOTOR_DDR, MOTOR_ENA

    ; Timer0: Phase Correct PWM, non-inverting OC0, prescaler = 1
    in r16, TCCR0
    ori r16, (1 << WGM00) | (1 << COM01) | (1 << CS00)
    out TCCR0, r16

    clr r16
    out OCR0, r16
    ret

; Input: r16 = PWM duty cycle (0..255)
MOTOR_CCLK_W:
    sbi MOTOR_PORT, MOTOR_IN1
    cbi MOTOR_PORT, MOTOR_IN2
    out OCR0, r16
    ret

; Input: r16 = PWM duty cycle (0..255)
MOTOR_CLK_W:
    cbi MOTOR_PORT, MOTOR_IN1
    sbi MOTOR_PORT, MOTOR_IN2
    out OCR0, r16
    ret

MOTOR_STOP:
    clr r16
    out OCR0, r16
    cbi MOTOR_PORT, MOTOR_IN1
    cbi MOTOR_PORT, MOTOR_IN2
    ret

;===============================================================================
; INDICATORS (indicators.c)
;===============================================================================
IND_init:
    sbi IND_DDR, LED_GREEN
    sbi IND_DDR, LED_YELLOW
    sbi IND_DDR, LED_RED
    sbi IND_DDR, BUZZER
    rjmp IND_setIdle

IND_setIdle:
    cbi IND_PORT, LED_GREEN
    cbi IND_PORT, LED_YELLOW
    cbi IND_PORT, LED_RED
    cbi IND_PORT, BUZZER
    ret

IND_setCW:
    rcall IND_setIdle
    sbi IND_PORT, LED_GREEN
    ret

IND_setCCW:
    rcall IND_setIdle
    sbi IND_PORT, LED_YELLOW
    ret

IND_setEmergencyStop:
    rcall IND_setIdle
    sbi IND_PORT, LED_RED
    sbi IND_PORT, BUZZER
    ret

IND_setStop:
    rcall IND_setIdle
    sbi IND_PORT, LED_RED
    ret

;===============================================================================
; ENCODER (encoder.c)
;===============================================================================
ENCODER_init:
    ; Zero all 5 pulse buckets (10 bytes)
    ldi XL, low(pulse_buckets)
    ldi XH, high(pulse_buckets)
    ldi r17, ENC_BUCKETS * 2
    clr r16
enc_zero_loop:
    st X+, r16
    dec r17
    brne enc_zero_loop

    sts bucket_idx, r16
    sts bucket_sum, r16
    sts bucket_sum + 1, r16
    sts current_bucket_pulses, r16
    sts current_bucket_pulses + 1, r16
    sts pulses_per_second, r16
    sts pulses_per_second + 1, r16
    sts encoder_dir, r16

    ; Phase A (PD2/INT0) and Phase B (PD3) as inputs with pull-ups
    cbi ENC_DDR, ENC_PHASE_A
    cbi ENC_DDR, ENC_PHASE_B
    sbi ENC_PORT, ENC_PHASE_A
    sbi ENC_PORT, ENC_PHASE_B

    ; INT0 on falling edge: ISC01 = 1, ISC00 = 0
    in r16, MCUCR
    andi r16, ~(1 << ISC00)
    ori r16, (1 << ISC01)
    out MCUCR, r16

    ; Clear pending INT0 flag (write 1 ONLY to INTF0)
    ldi r16, (1 << INTF0)
    out GIFR, r16

    ; Enable INT0 interrupt
    in r16, GICR
    ori r16, (1 << INT0)
    out GICR, r16

    ; Timer1: CTC mode, prescaler = 64, OCR1A = 3124 (200 ms / 5 Hz)
    clr r16
    out TCCR1A, r16
    out TCCR1B, r16
    ; Write high byte before low byte for 16-bit Timer1 registers
    out TCNT1H, r16
    out TCNT1L, r16

    ldi r16, high(ENC_OCR1A_VAL)
    out OCR1AH, r16
    ldi r16, low(ENC_OCR1A_VAL)
    out OCR1AL, r16

    ; Clear pending compare match A flag (write 1 ONLY to OCF1A)
    ldi r16, (1 << OCF1A)
    out TIFR, r16

    ; Enable Timer1 Compare Match A interrupt
    in r16, TIMSK
    ori r16, (1 << OCIE1A)
    out TIMSK, r16

    ; Start Timer1 (CTC + prescaler 64)
    ldi r16, (1 << WGM12) | (1 << CS11) | (1 << CS10)
    out TCCR1B, r16
    ret

;-------------------------------------------------------------------------------
; ISR_INT0: Triggered on falling edge of Encoder Phase A (PD2)
;-------------------------------------------------------------------------------
ISR_INT0:
    push r16
    in r16, SREG
    push r16
    push r24
    push r25

    ; current_bucket_pulses++
    lds r24, current_bucket_pulses
    lds r25, current_bucket_pulses + 1
    adiw r24, 1
    sts current_bucket_pulses, r24
    sts current_bucket_pulses + 1, r25

    ; If Phase B (PD3) is HIGH -> CW, else CCW
    ldi r16, ENC_DIR_CW
    sbis ENC_PIN, ENC_PHASE_B
    ldi r16, ENC_DIR_CCW
    sts encoder_dir, r16

    pop r25
    pop r24
    pop r16
    out SREG, r16
    pop r16
    reti

;-------------------------------------------------------------------------------
; ISR_TIMER1_COMPA: 5-bucket sliding 1-second window (called every 200 ms)
;-------------------------------------------------------------------------------
ISR_TIMER1_COMPA:
    push r16
    in r16, SREG
    push r16
    push r17
    push r18
    push r19
    push r20
    push r21
    push r24
    push r25
    push XL
    push XH

    ; newest = current_bucket_pulses; current_bucket_pulses = 0;
    lds r18, current_bucket_pulses
    lds r19, current_bucket_pulses + 1
    clr r16
    sts current_bucket_pulses, r16
    sts current_bucket_pulses + 1, r16

    ; Point X to pulse_buckets[bucket_idx] (each element is 2 bytes)
    lds r20, bucket_idx
    ldi XL, low(pulse_buckets)
    ldi XH, high(pulse_buckets)
    mov r21, r20
    lsl r21
    add XL, r21
    clr r21
    adc XH, r21

    ; Load old bucket value into r25:r24
    ld r24, X+
    ld r25, X
    sbiw XL, 1

    ; bucket_sum = bucket_sum - old + newest
    lds r16, bucket_sum
    lds r17, bucket_sum + 1
    sub r16, r24
    sbc r17, r25

    st X+, r18                      ; pulse_buckets[bucket_idx] = newest
    st X, r19

    add r16, r18
    adc r17, r19
    sts bucket_sum, r16
    sts bucket_sum + 1, r17

    ; pulses_per_second = bucket_sum
    sts pulses_per_second, r16
    sts pulses_per_second + 1, r17

    ; bucket_idx = (bucket_idx + 1) % 5
    inc r20
    cpi r20, ENC_BUCKETS
    brlo isr_t1_idx_ok
    clr r20
isr_t1_idx_ok:
    sts bucket_idx, r20

    ; If bucket_sum == 0, encoder_dir = STOP
    mov r21, r16
    or r21, r17
    brne isr_t1_done
    clr r21
    sts encoder_dir, r21

isr_t1_done:
    pop XH
    pop XL
    pop r25
    pop r24
    pop r21
    pop r20
    pop r19
    pop r18
    pop r17
    pop r16
    out SREG, r16
    pop r16
    reti

;-------------------------------------------------------------------------------
; ENCODER_get_rpm: Returns measured RPM (16-bit unsigned) in r25:r24
;   Exact simplified formula: (pps * 50 + 214) / 429
;-------------------------------------------------------------------------------
ENCODER_get_rpm:
    ; Atomic 16-bit read of pulses_per_second
    in r19, SREG
    cli
    lds r24, pulses_per_second
    lds r25, pulses_per_second + 1
    out SREG, r19

    ; 24-bit product r18:r17:r16 = pps * 50
    ldi r19, 50
    mul r24, r19
    mov r16, r0
    mov r17, r1
    clr r18
    mul r25, r19
    add r17, r0
    adc r18, r1

    ; Add rounding offset (+214)
    ldi r19, 214
    add r16, r19
    clr r19
    adc r17, r19
    adc r18, r19

    ; Divide r18:r17:r16 by 429 using repeated subtraction
    clr r24
    clr r25
    ldi r19, low(429)
    ldi r20, high(429)
    clr r21

enc_rpm_div_loop:
    cp r16, r19
    cpc r17, r20
    cpc r18, r21
    brlo enc_rpm_done
    sub r16, r19
    sbc r17, r20
    sbc r18, r21
    adiw r24, 1
    rjmp enc_rpm_div_loop

enc_rpm_done:
    ret

; Returns encoder_dir in r16
ENCODER_get_direction:
    lds r16, encoder_dir
    ret

;===============================================================================
; OPEN-LOOP SPEED TO PWM CONVERSION
;   pwm = (speed * 255) / 130   (speed in 0..130 -> pwm in 0..255)
;===============================================================================
; Input  : r16 = speed (0..130)
; Output : r16 = pwm (0..255)
; Uses   : r0, r1, r16..r19 (preserves r23 = reverse_dir)
SPEED_to_PWM:
    ldi r17, 255
    mul r16, r17                    ; r1:r0 = speed * 255 (max 33150)
    movw r18, r0                    ; r19:r18 = numerator
    clr r16                         ; r16 = quotient (PWM)
    clr r17                         ; r17 = 0 (for 16-bit carry compare)
s2p_div_loop:
    cpi r18, BTN_SPEED_MAX          ; Compare r19:r18 with 130
    cpc r19, r17
    brlo s2p_done
    subi r18, BTN_SPEED_MAX         ; r19:r18 -= 130
    sbci r19, 0
    inc r16
    rjmp s2p_div_loop
s2p_done:
    ret

;===============================================================================
; LCD DRIVER (LCD.c)
;===============================================================================
LCD_init:
    ldi r16, 0xFF
    out LCD_DATA_DDR, r16           ; PORTC as output (8-bit data)
    sbi LCD_CTRL_DDR, LCD_RS
    sbi LCD_CTRL_DDR, LCD_RW
    sbi LCD_CTRL_DDR, LCD_EN

    ; Disable JTAG so PC2..PC5 are usable as GPIO (write JTD twice within 4 cycles)
    in r16, MCUCSR
    ori r16, (1 << JTD)
    out MCUCSR, r16
    out MCUCSR, r16

    sbi LCD_CTRL_PORT, LCD_EN
    ldi r16, 2
    rcall DELAY_MS

    ldi r16, 0x38                   ; 8-bit mode, 2 lines, 5x7 font
    rcall LCD_Command
    ldi r16, 0x0E                   ; Display ON, cursor ON
    rcall LCD_Command
    ldi r16, 0x01                   ; Clear display
    rcall LCD_Command
    ldi r16, 2
    rcall DELAY_MS
    ldi r16, 0x06                   ; Auto-increment cursor
    rcall LCD_Command
    ret

; Input: r16 = command byte
LCD_Command:
    out LCD_DATA_PORT, r16
    cbi LCD_CTRL_PORT, LCD_RS       ; RS = 0 (command)
    cbi LCD_CTRL_PORT, LCD_RW       ; RW = 0 (write)
    sbi LCD_CTRL_PORT, LCD_EN
    nop
    nop                             ; >= 2 us enable pulse @ 1 MHz
    cbi LCD_CTRL_PORT, LCD_EN
    rcall DELAY_100US
    ret

; Input: r16 = character byte
LCD_Data:
    out LCD_DATA_PORT, r16
    sbi LCD_CTRL_PORT, LCD_RS       ; RS = 1 (data)
    cbi LCD_CTRL_PORT, LCD_RW       ; RW = 0 (write)
    sbi LCD_CTRL_PORT, LCD_EN
    nop
    nop                             ; >= 2 us enable pulse @ 1 MHz
    cbi LCD_CTRL_PORT, LCD_EN
    rcall DELAY_100US
    ret

; Input: Z (ZH:ZL) = byte address of null-terminated string in Flash
LCD_PrintFlashStr:
lcd_str_loop:
    lpm r16, Z+
    tst r16
    breq lcd_str_done
    rcall LCD_Data
    rjmp lcd_str_loop
lcd_str_done:
    ret

;-------------------------------------------------------------------------------
; LCD_PrintUintLeft3: Prints unsigned 16-bit r25:r24 left-aligned, padded
;                     with trailing spaces to at least 3 chars ("%-3lu")
;-------------------------------------------------------------------------------
LCD_PrintUintLeft3:
    clr r21                         ; started = 0 (suppress leading zeros)
    clr r22                         ; chars_printed = 0

    ldi r18, low(10000)
    ldi r19, high(10000)
    rcall PRINT_DIGIT_PLACE

    ldi r18, low(1000)
    ldi r19, high(1000)
    rcall PRINT_DIGIT_PLACE

    ldi r18, low(100)
    ldi r19, high(100)
    rcall PRINT_DIGIT_PLACE

    ldi r18, low(10)
    ldi r19, high(10)
    rcall PRINT_DIGIT_PLACE

    ; Always print the ones digit
    mov r16, r24
    subi r16, -'0'
    push r22
    rcall LCD_Data
    pop r22
    inc r22

    ; Pad with spaces until at least 3 characters have been printed
lcd_pad_loop:
    cpi r22, 3
    brsh lcd_pad_done
    ldi r16, ' '
    push r22
    rcall LCD_Data
    pop r22
    inc r22
    rjmp lcd_pad_loop
lcd_pad_done:
    ret

; Helper for LCD_PrintUintLeft3:
;   Divides r25:r24 by r19:r18 (leaving remainder in r25:r24)
;   and prints the digit if non-zero or if printing has already started.
PRINT_DIGIT_PLACE:
    clr r16
pdp_loop:
    cp r24, r18
    cpc r25, r19
    brlo pdp_sub_done
    sub r24, r18
    sbc r25, r19
    inc r16
    rjmp pdp_loop
pdp_sub_done:
    tst r16
    brne pdp_print
    tst r21
    breq pdp_ret
pdp_print:
    ldi r21, 1
    subi r16, -'0'
    push r21
    push r22
    push r24
    push r25
    rcall LCD_Data
    pop r25
    pop r24
    pop r22
    pop r21
    inc r22
pdp_ret:
    ret

;===============================================================================
; DELAY ROUTINES (calibrated for F_CPU = 1 MHz: 1 clock cycle = 1 us)
;===============================================================================
DELAY_100US:
    push r16
    ldi r16, 30
d100_loop:
    dec r16
    brne d100_loop
    nop
    pop r16
    ret

DELAY_1MS:
    push r16
    push r17
    ldi r17, 4
d1ms_outer:
    ldi r16, 82
d1ms_inner:
    dec r16
    brne d1ms_inner
    dec r17
    brne d1ms_outer
    pop r17
    pop r16
    ret

; Input: r16 = number of milliseconds to delay
DELAY_MS:
    tst r16
    breq dms_done
    push r16
dms_loop:
    rcall DELAY_1MS
    dec r16
    brne dms_loop
    pop r16
dms_done:
    ret

;===============================================================================
; FLASH STRINGS (padded to even byte count to avoid alignment warnings)
;===============================================================================
STR_CRPM:  .db "C-RPM:", 0, 0
STR_ERPM:  .db "E-RPM:", 0, 0
STR_ESTOP: .db "E-STOP", 0, 0
STR_IDL:   .db "IDL   ", 0, 0
STR_CCW:   .db "CCW   ", 0, 0
STR_CW:    .db "CW    ", 0, 0
STR_STOP:  .db "STOP  ", 0, 0
