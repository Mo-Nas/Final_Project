#ifndef CONFIG_H
#define CONFIG_H

#define F_CPU 1000000UL

//LCD Pins 
#define LCD_DDR DDRC
#define LCD_PORT PORTC
#define LCD_EN_DDR DDRA
#define LCD_EN_PORT PORTA
#define LCD_EN PA5
#define LCD_RW PA6
#define LCD_RS PA7

//Motor Driver Pins
#define MOTOR_DDR       DDRB
#define MOTOR_PORT      PORTB
#define MOTOR_IN1_PIN   PB0
#define MOTOR_IN2_PIN   PB1
#define MOTOR_ENA_PIN   PB3 /* Timer0 OC0 PWM output */

//Buttons Pins
#define BTN_DDR         DDRA
#define BTN_PORT        PORTA
#define BTN_PIN         PINA
#define BTN_INC_PIN     PA0 //increase speed
#define BTN_DEC_PIN     PA1 //decrease speed

//switches
#define SW_DDR         DDRD
#define SW_PORT        PORTD
#define SW_PIN         PIND
#define SW_DIR_PIN     PD5 //reverse direction
#define SW_STOP_PIN    PD6 //Stop

// GA25-370 Quadrature Hall Encoder (Port D)
#define ENC_DDR         DDRD
#define ENC_PORT        PORTD
#define ENC_PIN         PIND    
#define ENC_PHASE_A_PIN PD2 // INT0 - Yellow wire (Phase A)
#define ENC_PHASE_B_PIN PD3 // INT1 - Green wire (Phase B)

// State LEDs & Buzzer 
#define IND_DDR         DDRB
#define IND_PORT        PORTB
#define LED_GREEN_PIN   PB4 // CW
#define LED_YELLOW_PIN  PB5 // CCW
#define LED_RED_PIN     PB6 // Emergency Stop
#define BUZZER_PIN      PB7 // Emergency Stop Buzzer

#endif
