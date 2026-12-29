#include "pd.h"

static int32_t prev_error = 0;
static uint8_t first_sample = 1U;

void PD_init(void)
{
    PD_reset();
}

void PD_reset(void)
{
    prev_error = 0;
    first_sample = 1U;
}

uint8_t PD_compute(uint16_t target_rpm, uint32_t measured_rpm)
{
    if (target_rpm == 0U)
    {
        PD_reset();
        return 0U;
    }

    // 1. Error: difference between desired RPM and encoder-measured RPM
    int32_t error = (int32_t)target_rpm - (int32_t)measured_rpm;

    // 2. Derivative: change in error since previous 200 ms sample
    //    Skip derivative on the very first sample after stop/reversal to avoid a startup spike
    int32_t derivative = 0;
    if (first_sample != 0U)
    {
        first_sample = 0U;
    }
    else
    {
        derivative = error - prev_error;
    }
    prev_error = error;

    // 3. Base (feedforward) PWM for target RPM + closed-loop P and D corrections
    float base_pwm = ((float)target_rpm * 255.0f) / (float)MOTOR_MAX_RPM;
    float p_term   = PD_KP * (float)error;
    float d_term   = PD_KD * (float)derivative;
    float output   = base_pwm + p_term + d_term;

    // 4. Clamp PWM output to valid 8-bit Timer0 range [0, 255]
    if (output <= 0.0f)
    {
        return 0U;
    }
    if (output >= 255.0f)
    {
        return 255U;
    }

    return (uint8_t)(output + 0.5f);
}
