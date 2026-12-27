#ifndef ENCODER_H
#define ENCODER_H

#define ENCODER_MOTOR_SHAFT_PPR  11   
#define ENCODER_GEAR_RATIO_X10   468

#define ENCODER_WINDOW_BUCKETS  5U
#define ENCODER_TIMER_PRESCALER 64UL
#define ENCODER_OCR1A_VALUE     ((F_CPU / (ENCODER_TIMER_PRESCALER * ENCODER_WINDOW_BUCKETS)) - 1UL)

#if (ENCODER_OCR1A_VALUE > 65535UL)
#error "ENCODER_OCR1A_VALUE overflows 16-bit OCR1A; increase Timer1 prescaler or ENCODER_WINDOW_BUCKETS."
#endif

#define ENCODER_DIR_STOP 0
#define ENCODER_DIR_CW   1
#define ENCODER_DIR_CCW  2

void ENCODER_init(void);
uint32_t ENCODER_get_rpm(void);
uint8_t ENCODER_get_direction(void);

#endif // ENCODER_H