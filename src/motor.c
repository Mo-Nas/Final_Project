#include <avr/io.h>
#include "config.h"

#include "BIT_MATH.h"

#include "motor.h"

void MOTOR_init(void)
{
    //Pin Config
    SET_BIT(MOTOR_DDR, MOTOR_IN1_PIN);
    SET_BIT(MOTOR_DDR, MOTOR_IN2_PIN);
    SET_BIT(MOTOR_DDR, MOTOR_ENA_PIN);

    //Timer0 Config for PWM
    TCCR0 |= (1 << WGM01) | (1 << WGM00); //Fast PWM 
    TCCR0 |= (1 << COM01); //Noninverting
    TCCR0 |= (1 << CS01) | (1 << CS00); //prescaler 64 (PWM = 488 Hz)

    //making sure we start with 0% duty cycle
    OCR0 = 0; 
}

void MOTOR_CLK_W (uint8_t speed)
{
    SET_BIT(MOTOR_PORT, MOTOR_IN1_PIN);
    CLR_BIT(MOTOR_PORT, MOTOR_IN2_PIN);
    OCR0 = speed; // Set the PWM duty cycle
}

void MOTOR_CCLK_W (uint8_t speed)
{
    CLR_BIT(MOTOR_PORT, MOTOR_IN1_PIN);
    SET_BIT(MOTOR_PORT, MOTOR_IN2_PIN);
    OCR0 = speed; // Set the PWM duty cycle
}

void MOTOR_STOP(void)
{
    CLR_BIT(MOTOR_PORT, MOTOR_IN1_PIN);
    CLR_BIT(MOTOR_PORT, MOTOR_IN2_PIN);
    OCR0 = 0;
}
