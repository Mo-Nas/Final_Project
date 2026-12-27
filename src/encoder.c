#include <avr/io.h>
#include <avr/interrupt.h>

#include "config.h"
#include "BIT_MATH.h"
#include "encoder.h"

#define ENCODER_WINDOW_BUCKETS 5

static volatile uint16_t current_bucket_pulses = 0;
static volatile uint16_t pulses_per_second = 0;
static volatile uint8_t encoder_dir = ENCODER_DIR_STOP;

static uint16_t pulse_buckets[ENCODER_WINDOW_BUCKETS];
static uint8_t bucket_idx = 0;
static uint16_t bucket_sum = 0;

ISR(INT0_vect)
{
    current_bucket_pulses++;

    if(GET_BIT(ENC_PIN, ENC_PHASE_B_PIN))
    {
        encoder_dir = ENCODER_DIR_CW;
    }
    else
    {
        encoder_dir = ENCODER_DIR_CCW;
    }
}

ISR(TIMER1_COMPA_vect)
{
    uint16_t newest = current_bucket_pulses;
    current_bucket_pulses = 0;

    // 5-bucket sliding 1-second window (200 ms per bucket)
    bucket_sum -= pulse_buckets[bucket_idx];
    pulse_buckets[bucket_idx] = newest;
    bucket_sum += newest;

    bucket_idx++;
    if (bucket_idx >= ENCODER_WINDOW_BUCKETS)
    {
        bucket_idx = 0;
    }

    pulses_per_second = bucket_sum;

    if (bucket_sum == 0)
    {
        encoder_dir = ENCODER_DIR_STOP;
    }
}

void ENCODER_init(void)
{
    // Reset sliding window variables
    for (uint8_t i = 0; i < ENCODER_WINDOW_BUCKETS; i++)
    {
        pulse_buckets[i] = 0;
    }
    bucket_idx = 0;
    bucket_sum = 0;
    current_bucket_pulses = 0;
    pulses_per_second = 0;
    encoder_dir = ENCODER_DIR_STOP;

    // Pin Config (Phase A on INT0/PD2, Phase B on PD3 as inputs with pull-ups)
    CLR_BIT(ENC_DDR, ENC_PHASE_A_PIN);
    CLR_BIT(ENC_DDR, ENC_PHASE_B_PIN);
    SET_BIT(ENC_PORT, ENC_PHASE_A_PIN);
    SET_BIT(ENC_PORT, ENC_PHASE_B_PIN);

    // INT0 Config (trigger on falling edge)
    CLR_BIT(MCUCR, ISC00);
    SET_BIT(MCUCR, ISC01);
    SET_BIT(GIFR, INTF0); // Clear pending INT0 flag
    SET_BIT(GICR, INT0); // Enable INT0 interrupt

    // Timer1 Config (CTC mode, prescaler 64, 5 Hz / 200 ms period)
    TCCR1A = 0;
    TCNT1 = 0;
    OCR1A = (uint16_t)((F_CPU / (64UL * 5UL)) - 1UL);
    SET_BIT(TIFR, OCF1A);   // Clear pending compare match flag
    SET_BIT(TIMSK, OCIE1A); // Enable Timer1 Compare A interrupt
    TCCR1B |= (1 << WGM12) | (1 << CS11) | (1 << CS10); 
}

uint32_t ENCODER_get_rpm(void)
{
    uint32_t denom = (uint32_t) ENCODER_MOTOR_SHAFT_PPR * (uint32_t)ENCODER_GEAR_RATIO_X10;
    if (denom == 0)
    {
        return 0; // Avoid division by zero
    }

    uint8_t sreg = SREG;
    // Atomic 16-bit read on 8-bit AVR
    cli();
    uint16_t pps = pulses_per_second;
    SREG = sreg;

    return (((uint32_t)pps * 600UL) + (denom / 2UL)) / denom;
}

uint8_t ENCODER_get_direction(void)
{
    return encoder_dir;
}
