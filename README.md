# PIC16F877 ADC Monitoring & Alarm System
Real-time ADC monitoring system with interrupt-driven sampling, threshold alerts, and LCD using PIC16F877.

This project implements a real-time voltage monitoring system using PIC16F877 in Assembly.  
It samples analog input via ADC, compares it to user-defined thresholds, and triggers an alarm when limits are exceeded.

## Features
- Real-time ADC sampling (interrupt-driven)
- User-defined low/high voltage thresholds
- Configurable sampling interval (via keypad)
- LCD display of voltage values
- Alarm output (LED) when thresholds are exceeded
- Runtime configuration using keypad input

## Hardware Components
- PIC16F877 microcontroller
- Analog input (RA0 / AN0)
- 4x4 keypad (PORTB)
- LCD display (PORTD + PORTE)
- LED (PORTC.0) for alarm indication

## How It Works
1. User sets:
   - Low threshold (L)
   - High threshold (H)
   - Sampling time (3-digit input)
2. Timer1 generates periodic interrupts (~5ms base)
3. When sampling time is reached:
   - ADC conversion is triggered
4. ADC result is processed and converted to display format
5. Voltage is shown on the LCD
6. If value is outside thresholds:
   - Alarm LED is activated

## Key Concepts Used
- Interrupt handling (Timer1 + ADC)
- ADC configuration and sampling
- Fixed-point arithmetic (manual scaling)
- Keypad input handling
- LCD interfacing
- Timing using hardware timers
- State-based control using flags

## Notes
- ADC uses left-justified result (ADRESH)
- Sampling interval is based on Timer1 interrupts
- Voltage is displayed in decimal format (0.0 – 5.0)

## Author
Tahleel Ashkar
