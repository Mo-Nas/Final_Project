#ifndef MOTOR_INTERFACE_H
#define MOTOR_INTERFACE_H

void MOTOR_init(void);
void MOTOR_CLK_W (uint8_t speed);
void MOTOR_CCLK_W (uint8_t speed);
void MOTOR_STOP (void);

#endif