#ifndef PD_H
#define PD_H

#include <stdint.h>

// Maximum motor output-shaft RPM at 100% PWM (GA25-370 46.8:1 gearbox ~ 130 RPM)
// Adjust this value to match your motor's actual top RPM at your supply voltage.
#define MOTOR_MAX_RPM    130U

// PD controller gains (tuned for 200 ms encoder update period)
#define PD_KP            0.9f   // Proportional gain: reacts to current RPM error
#define PD_KD            0.4f   // Derivative gain: damps rapid error changes / overshoot

// PD sample period in 10 ms main-loop ticks: 20 * 10 ms = 200 ms
// Matches Timer1's 200 ms encoder update rate in encoder.c
#define PD_UPDATE_TICKS  20U

void PD_init(void);
void PD_reset(void);
uint8_t PD_compute(uint16_t target_rpm, uint32_t measured_rpm);

#endif // PD_H
