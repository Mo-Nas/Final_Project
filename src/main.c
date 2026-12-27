#include "config.h" 
#include <avr/io.h>
#include <avr/interrupt.h>
#include <util/delay.h>
#include <stdio.h>

#include "BIT_MATH.h"
#include "LCD.h"
#include "motor.h"
#include "encoder.h"
#include "buttons.h"
#include "indicators.h"

static void SW_init(void)
{
    // Configure direction and stop switches as inputs with internal pull-ups
    CLR_BIT(BTN_DDR, SW_DIR_PIN);
    CLR_BIT(BTN_DDR, SW_STOP_PIN);
    SET_BIT(BTN_PORT, SW_DIR_PIN);
    SET_BIT(BTN_PORT, SW_STOP_PIN);
}

int main(void)
{
    // Initialize peripherals
    lcd_init();
    ENCODER_init();
    BTN_init();
    SW_init();
    MOTOR_init();
    IND_init();

    sei(); // Enable global interrupts

    uint8_t lcd_tick = 20; // Start at 20 so the LCD draws immediately on first loop

    while (1)
    {
        //Read speed buttons and control switches (active-LOW)
        BTN_updateSpeed();
        uint8_t speed = BTN_getSpeed();
        uint8_t pwm = (uint8_t)(((uint16_t)speed * 255) / 100);

        uint8_t stop_active = !GET_BIT(BTN_PIN, SW_STOP_PIN);
        uint8_t reverse_dir = !GET_BIT(BTN_PIN, SW_DIR_PIN);

        //Drive motor from switches + button speed
        const char *cmd_str;
        if (stop_active)
        {
            MOTOR_STOP();
            IND_setEmergencyStop();
            cmd_str = "Cmd:E-STOP";
        } 
        else if(speed == 0)
        {
            MOTOR_STOP();
            IND_setEmergencyStop();
            cmd_str = "Cmd:IDLE";
        }
        else if (reverse_dir)
        {
            MOTOR_CCLK_W(pwm);
            IND_setCCW();
            cmd_str = "Cmd:CCW";
        }
        else
        {
            MOTOR_CLK_W(pwm);
            IND_setCW();
            cmd_str = "Cmd:CW ";
        }

        //Refresh LCD every ~200 ms
        if (lcd_tick >= 20)
        {
            lcd_tick = 0;

            uint32_t rpm = ENCODER_get_rpm();
            uint8_t enc_dir = ENCODER_get_direction();
            const char *enc_str;

            if (enc_dir == ENCODER_DIR_CW)
            {
                enc_str = "CW  ";
            }
            else if (enc_dir == ENCODER_DIR_CCW)
            {
                enc_str = "CCW ";
            }
            else
            {
                enc_str = "STOP";
            }

            char lcd_buffer[17]; // 16 chars + null terminator

            // Row 1 (16 chars): Commanded speed (%) and switch state
            lcd_command(0x80);
            snprintf(lcd_buffer, sizeof(lcd_buffer), "Spd:%3u%% %s", speed, cmd_str);
            lcd_print(lcd_buffer);

            // Row 2 (16 chars): Measured encoder RPM and detected direction
            lcd_command(0xC0);
            //%-5lu for left-aligned 5-digit unsigned long
            snprintf(lcd_buffer, sizeof(lcd_buffer), "RPM:%-5lu E:%s", (unsigned long)rpm, enc_str);
            lcd_print(lcd_buffer);
        }

        lcd_tick++;
        _delay_ms(10);
    }

    return 0;
}