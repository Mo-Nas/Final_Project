#include <avr/io.h>

#include "config.h"
#include "BIT_MATH.h"
#include "indicators.h"

void IND_init(void)
{
    // Configure LEDs and buzzer pins as outputs
    SET_BIT(IND_DDR, LED_GREEN_PIN);
    SET_BIT(IND_DDR, LED_YELLOW_PIN);
    SET_BIT(IND_DDR, LED_RED_PIN);
    SET_BIT(IND_DDR, BUZZER_PIN);

    // Start with all indicators OFF
    IND_setIdle();
}

void IND_setIdle(void)
{
    CLR_BIT(IND_PORT, LED_GREEN_PIN);
    CLR_BIT(IND_PORT, LED_YELLOW_PIN);
    CLR_BIT(IND_PORT, LED_RED_PIN);
    CLR_BIT(IND_PORT, BUZZER_PIN);
}

void IND_setCW(void)
{
    IND_setIdle();
    SET_BIT(IND_PORT, LED_GREEN_PIN);
}

void IND_setCCW(void)
{
    IND_setIdle();
    SET_BIT(IND_PORT, LED_YELLOW_PIN);
}

void IND_setEmergencyStop(void)
{
    IND_setIdle();
    SET_BIT(IND_PORT, LED_RED_PIN);
    SET_BIT(IND_PORT, BUZZER_PIN);
}

void IND_setStop(void)
{
    IND_setIdle();
    SET_BIT(IND_PORT, LED_RED_PIN);
}