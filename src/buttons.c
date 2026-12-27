#include "config.h" // Must come before <util/delay.h> so F_CPU is defined
#include <avr/io.h>
#include <util/delay.h>

#include "BIT_MATH.h"
#include "buttons.h"

#define BTN_DEBOUNCE_MS 20
#define BTN_SPEED_MIN   0
#define BTN_SPEED_MAX   100
#define BTN_SPEED_STEP  5

static uint8_t BTN_speed = 0;
static uint8_t inc_was_pressed = 0;
static uint8_t dec_was_pressed = 0;

void BTN_init(void)
{
    // Set button pins as input
    CLR_BIT(BTN_DDR, BTN_INC_PIN);
    CLR_BIT(BTN_DDR, BTN_DEC_PIN);

    // Enable pull-up resistors for button pins
    SET_BIT(BTN_PORT, BTN_INC_PIN);
    SET_BIT(BTN_PORT, BTN_DEC_PIN);
}

void BTN_updateSpeed(void)
{
    // Increase speed
    if (!GET_BIT(BTN_PIN, BTN_INC_PIN))
    {
        if (!inc_was_pressed)
        {
            _delay_ms(BTN_DEBOUNCE_MS);
            if (!GET_BIT(BTN_PIN, BTN_INC_PIN))
            {
                if (BTN_speed <= (BTN_SPEED_MAX - BTN_SPEED_STEP))
                {
                    BTN_speed += BTN_SPEED_STEP;
                }
                else
                {
                    BTN_speed = BTN_SPEED_MAX;
                }
                inc_was_pressed = 1;
            }
        }
    }
    else if (inc_was_pressed)
    {
        _delay_ms(BTN_DEBOUNCE_MS);
        if (GET_BIT(BTN_PIN, BTN_INC_PIN))
        {
            inc_was_pressed = 0;
        }
    }

    // Decrease speed
    if (!GET_BIT(BTN_PIN, BTN_DEC_PIN))
    {
        if (!dec_was_pressed)
        {
            _delay_ms(BTN_DEBOUNCE_MS);
            if (!GET_BIT(BTN_PIN, BTN_DEC_PIN))
            {
                if (BTN_speed >= (BTN_SPEED_MIN + BTN_SPEED_STEP))
                {
                    BTN_speed -= BTN_SPEED_STEP;
                }
                else
                {
                    BTN_speed = BTN_SPEED_MIN;
                }
                dec_was_pressed = 1;
            }
        }
    }
    else if (dec_was_pressed)
    {
        _delay_ms(BTN_DEBOUNCE_MS);
        if (GET_BIT(BTN_PIN, BTN_DEC_PIN))
        {
            dec_was_pressed = 0;
        }
    }
}

uint8_t BTN_getSpeed(void)
{
    return BTN_speed;
}