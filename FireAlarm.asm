LIST      P=16F877
        INCLUDE   <P16F877.INC>
        __CONFIG  0x3F32

;========================================================
; VARIABLE DEFINITIONS (Shared RAM 0x70 - 0x7F)
;========================================================
        CBLOCK  0x70
LOW_TH
HIGH_TH
ADC_VAL
TMP0
TMP1
TMP2
KEY_VAL
HUND
TENS
UNITS
TIME_SETL
TIME_SETH
MS_L
MS_H
FLAGS
D0
D1
D2
        ENDC

        CBLOCK  0x20
W_TEMP
STATUS_TEMP
VOLT_INT
VOLT_DEC
        ENDC

TIMER_UP    EQU     0       ; FLAGS bit0
TIMER_UP    EQU     0       ; FLAGS bit0
ADC_RDY     EQU     1       ; FLAGS bit1  (ADC result ready)
IN_SETUP   EQU     2

;========================================================
; RESET & INTERRUPT VECTORS
;========================================================
        ORG     0x0000
        GOTO    START

        ORG     0x0004
        GOTO    ISR

;========================================================
; ISR - 5ms Heartbeat
; שגרת הטיפול בפסיקות
;========================================================
ISR:
		; save the values of registers W and STATUS on "the side".
        MOVWF   W_TEMP
        SWAPF   STATUS,W
        MOVWF   STATUS_TEMP

		; check Timer1 interrupt:
        BANKSEL PIR1
        BTFSS   PIR1, TMR1IF ; check if the flag is on.
        GOTO    CHECK_ADC	 ; if not, it's ADC interrupt.
        BCF     PIR1, TMR1IF ; else, it's Timer1 overflow interrupt.

        ; Reload Timer1 os the next overflow happens in 5ms:
        BANKSEL TMR1H ; Select the RAM bank that contains the register TMR1H
        MOVLW   0xFD
        MOVWF   TMR1H ; high byte of Timer1
        MOVLW   0x8F
        MOVWF   TMR1L ; low byte of Timer1

        ; Increment running counter until it reached the target so we can accept a new value for ADC now.
        BANKSEL MS_L ; Select the RAM bank that contains the variable MS_L
        INCF    MS_L, F ; if overflowed -> increment MS_H
        BTFSC   STATUS, Z
        INCF    MS_H, F

        ; Compare counter to target TIME_SETH:TIME_SETL
		; if equals, time's up, enter a new ADC value. 
		; Else, exit + continue the program.
        MOVF    MS_H, W
        XORWF   TIME_SETH, W  
        BTFSS   STATUS, Z 
        GOTO    CHECK_ADC 
        MOVF    MS_L, W
        XORWF   TIME_SETL, W
        BTFSS   STATUS, Z
        GOTO    CHECK_ADC

        BANKSEL FLAGS ; Select the correct RAM bank that contains the variable FLAGS
        BSF     FLAGS, TIMER_UP ; = 1, it’s time to sample ADC now.

		; Resets the tick counter back to 0 to start timing the next period.
        BANKSEL MS_L
        CLRF    MS_L
        CLRF    MS_H

        ; ---------------- ADC interrupt ----------------
CHECK_ADC:
        BANKSEL PIR1
        BTFSS   PIR1, ADIF ; if ADIF=1: conversion not finished yet - exit. 
        GOTO    ISR_EXIT
        BCF     PIR1, ADIF ; else, ADC conversion interrupt.

        ; Read ADC result:
        BANKSEL ADRESH ; ADC result high bits
        MOVF    ADRESH, W
        BANKSEL ADC_VAL
        MOVWF   ADC_VAL

        BANKSEL FLAGS
        BSF     FLAGS, ADC_RDY ; ADC_RDY = 1  ?  “A new ADC value is available”.

ISR_EXIT:
        SWAPF   STATUS_TEMP, W
        MOVWF   STATUS
        SWAPF   W_TEMP, F
        SWAPF   W_TEMP, W
        RETFIE

;========================================================
; INITIALIZATION
;========================================================
START:
        BANKSEL ADCON1			; שמגדיר איך ה-ADC עובד ברמת הפינים והפלט.
        MOVLW   0x0E            ; AN0 Analog, others Digital, ADFM=0 (Left)
        MOVWF   ADCON1

        BANKSEL TRISA
        BSF     TRISA, 0        ; RA0 Input (AN0)
        CLRF    TRISD           ; LCD Data
        CLRF    TRISE           ; LCD Ctrl
        MOVLW   0x0F
        MOVWF   TRISB           ; Keypad Cols=In, Rows=Out
	
        BANKSEL OPTION_REG
	BCF OPTION_REG, 7     ; bit 7 = RBPU


        BANKSEL TRISC
        BCF     TRISC, 0        ; Alarm LED RC0 Output

        BANKSEL PORTC
        BCF     PORTC, 0

        BANKSEL FLAGS
        CLRF    FLAGS
        CLRF    MS_L
        CLRF    MS_H

        CALL    LCD_INIT

        ; 1. Setup Thresholds
        MOVLW   'L'
        CALL    GET_V
        MOVWF   LOW_TH

        MOVLW   'H'
        CALL    GET_V
        MOVWF   HIGH_TH

        ; 2. Setup Timer (3 Digits)
        CALL    SET_TIME_MENU

        ; 3. Setup Timer1 (1:8 Prescaler) : 8 הטיימר יתקדם בפעם כל פעימת שעון
        BANKSEL T1CON
        MOVLW   b'00110001'
        MOVWF   T1CON

        BANKSEL PIE1
        BSF     PIE1, TMR1IE

        BANKSEL ADCON0
	

        MOVLW   0x81            ; ADC ON, Channel 0
        MOVWF   ADCON0
        ; Enable ADC interrupt
        BANKSEL PIR1
        BCF     PIR1, ADIF

        BANKSEL PIE1
        BSF     PIE1, ADIE


        BANKSEL INTCON
        BSF     INTCON, PEIE
        BSF     INTCON, GIE

;========================================================
; MAIN MONITORING LOOP  (AFTER FIX)
;========================================================
MAIN:
        ;------------------------------------------------
        ; Check 'A' key ONLY during runtime (not setup)
        ;------------------------------------------------
        BANKSEL FLAGS
        BTFSC   FLAGS, IN_SETUP
        GOTO    MAIN_NO_A

        CALL    SCAN_KEY
        XORLW   0x0A            ; 'A'
        BTFSC   STATUS, Z
        CALL    RUNTIME_TM_SET

MAIN_NO_A:
        ;------------------------------------------------
        ; Wait for Timer event (sampling time reached)
        ;------------------------------------------------
        BANKSEL FLAGS
        BTFSS   FLAGS, TIMER_UP
        GOTO    CHECK_ADC_READY
        BCF     FLAGS, TIMER_UP

        ; Start ADC conversion (NO polling)
        BANKSEL PIR1
        BCF     PIR1, ADIF
        BANKSEL ADCON0
        BSF     ADCON0, GO_DONE

CHECK_ADC_READY:
        ;------------------------------------------------
        ; Wait for ADC result (set by ISR)
        ;------------------------------------------------
        BANKSEL FLAGS
        BTFSS   FLAGS, ADC_RDY
        GOTO    MAIN
        BCF     FLAGS, ADC_RDY

        ;------------------------------------------------
        ; Display ADC value
        ;------------------------------------------------
        CALL    B2D
        CALL    LCD_HOME

        MOVLW   'A'
        CALL    LCD_PUTC
        MOVLW   'D'
        CALL    LCD_PUTC
        MOVLW   ':'
        CALL    LCD_PUTC

        MOVF    UNITS, W
        ADDLW   0x30
        CALL    LCD_PUTC

        MOVLW   '.'
        CALL    LCD_PUTC

        MOVF    TENS, W
        ADDLW   0x30
        CALL    LCD_PUTC

        ;------------------------------------------------
        ; Alarm logic
        ;------------------------------------------------
        BANKSEL PORTC
        BCF     PORTC, 0

        BANKSEL ADC_VAL
        MOVF    ADC_VAL, W
        SUBWF   LOW_TH, W
        BTFSC   STATUS, C
        BSF     PORTC, 0

        MOVF    HIGH_TH, W
        SUBWF   ADC_VAL, W
        BTFSC   STATUS, C
        BSF     PORTC, 0

        GOTO    MAIN


;========================================================
; RUNTIME TIMER UPDATE
;========================================================
RUNTIME_TM_SET:
        CALL    WAIT_RELEASE
        CALL    SET_TIME_MENU
        RETURN

;========================================================
; SET TIME MENU (3 digits)
;========================================================
SET_TIME_MENU:
        BANKSEL INTCON
        BCF     INTCON, GIE     ; Pause ISR

        CALL    LCD_CLEAR
        MOVLW   'T'
        CALL    LCD_PUTC
        MOVLW   'M'
        CALL    LCD_PUTC
        MOVLW   '?'
        CALL    LCD_PUTC

        CALL    GK_STB
        MOVWF   D0              ; Hundreds
        ADDLW   0x30
        CALL    LCD_PUTC

        CALL    GK_STB
        MOVWF   D1              ; Tens
        ADDLW   0x30
        CALL    LCD_PUTC

        CALL    GK_STB
        MOVWF   D2              ; Ones
        ADDLW   0x30
        CALL    LCD_PUTC

        ; Convert Digits to 16-bit TIME_SET (units of 5ms)
        BANKSEL TIME_SETL
        CLRF    TIME_SETL
        CLRF    TIME_SETH

H_LP:
        MOVF    D0, W
        BTFSC   STATUS, Z
        GOTO    T_LP
        MOVLW   .100
        ADDWF   TIME_SETL, F
        BTFSC   STATUS, C
        INCF    TIME_SETH, F
        DECFSZ  D0, F
        GOTO    H_LP

T_LP:
        MOVF    D1, W
        BTFSC   STATUS, Z
        GOTO    O_LP
        MOVLW   .10
        ADDWF   TIME_SETL, F
        BTFSC   STATUS, C
        INCF    TIME_SETH, F
        DECFSZ  D1, F
        GOTO    T_LP

O_LP:
        MOVF    D2, W
        ADDWF   TIME_SETL, F
        BTFSC   STATUS, C
        INCF    TIME_SETH, F

        ; Safety: If result is 0, make it 1
        MOVF    TIME_SETL, W
        IORWF   TIME_SETH, W
        BTFSS   STATUS, Z
        GOTO    TM_DONE
        MOVLW   0x01
        MOVWF   TIME_SETL
        CLRF    TIME_SETH

TM_DONE:
        BANKSEL MS_L
        CLRF    MS_L
        CLRF    MS_H

        CALL    LCD_CLEAR

        BANKSEL INTCON
        BSF     INTCON, GIE     ; Resume
        RETURN

;========================================================
; INPUT & PERIPHERAL SUBROUTINES
;========================================================
GET_V:
        MOVWF   TMP2
        CALL    LCD_CLEAR
        MOVLW   'V'
        CALL    LCD_PUTC
        MOVF    TMP2, W
        CALL    LCD_PUTC
        MOVLW   '='
        CALL    LCD_PUTC

        CALL    GK_STB
        MOVWF   VOLT_INT
        ADDLW   0x30
        CALL    LCD_PUTC

        MOVLW   '.'
        CALL    LCD_PUTC

        CALL    GK_STB
        MOVWF   VOLT_DEC
        ADDLW   0x30
        CALL    LCD_PUTC

        ; Conversion logic (unchanged)
        CLRF    TMP1
        MOVF    VOLT_INT, W
        MOVWF   TMP0
        BTFSC   STATUS, Z
        GOTO    V_DEC
V_INT_L:
        MOVLW   .51
        ADDWF   TMP1, F
        DECFSZ  TMP0, F
        GOTO    V_INT_L
V_DEC:
        MOVF    VOLT_DEC, W
        MOVWF   TMP0
        BTFSC   STATUS, Z
        GOTO    V_DONE
V_DEC_L:
        MOVLW   .5
        ADDWF   TMP1, F
        DECFSZ  TMP0, F
        GOTO    V_DEC_L
V_DONE:
        MOVF    TMP1, W
        RETURN

GK_STB:
        BANKSEL PORTB
W_UP:
        MOVF    PORTB, W
        ANDLW   0x0F
        XORLW   0x0F
        BTFSS   STATUS, Z
        GOTO    W_UP
        CALL    DELAY
W_DOWN:
        CALL    SCAN_KEY
        MOVWF   KEY_VAL
        XORLW   0xFF
        BTFSC   STATUS, Z
        GOTO    W_DOWN
        CALL    DELAY
        MOVF    KEY_VAL, W
        RETURN

WAIT_RELEASE:
        BANKSEL PORTB
WR_L:
        MOVF    PORTB, W
        ANDLW   0x0F
        XORLW   0x0F
        BTFSS   STATUS, Z
        GOTO    WR_L
        CALL    DELAY
        RETURN

SCAN_KEY:
        MOVLW   b'11101111'
        MOVWF   PORTB
        BTFSS   PORTB, 0
        RETLW   1
        BTFSS   PORTB, 1
        RETLW   2
        BTFSS   PORTB, 2
        RETLW   3
        BTFSS   PORTB, 3
        RETLW   0x0A        ; 'A'
        MOVLW   b'11011111'
        MOVWF   PORTB
        BTFSS   PORTB, 0
        RETLW   4
        BTFSS   PORTB, 1
        RETLW   5
        BTFSS   PORTB, 2
        RETLW   6
        MOVLW   b'10111111'
        MOVWF   PORTB
        BTFSS   PORTB, 0
        RETLW   7
        BTFSS   PORTB, 1
        RETLW   8
        BTFSS   PORTB, 2
        RETLW   9
        MOVLW   b'01111111'
        MOVWF   PORTB
        BTFSS   PORTB, 1
        RETLW   0
        RETLW   0xFF

;========================================================
; B2D: Convert ADC_VAL (0..255) -> display 0.0..5.0
; Output:
;   UNITS = integer part (0..5)
;   TENS  = decimal digit (0..9)
;========================================================
B2D:
        ; We compute: value10 = round(ADC_VAL * 50 / 255)
        ; TMP0 = P_L, TMP1 = P_H (16-bit product)
        ; HUND will hold value10 (0..50)

        ; P = 0
        CLRF    TMP0
        CLRF    TMP1

        ; -------- add (ADC_VAL << 5)  (x32) --------
        MOVF    ADC_VAL, W
        MOVWF   TMP2
        CLRF    D0
        BCF     STATUS, C
        RLF     TMP2, F
        RLF     D0, F
        RLF     TMP2, F
        RLF     D0, F
        RLF     TMP2, F
        RLF     D0, F
        RLF     TMP2, F
        RLF     D0, F
        RLF     TMP2, F
        RLF     D0, F

        MOVF    TMP2, W
        ADDWF   TMP0, F
        BTFSC   STATUS, C
        INCF    TMP1, F
        MOVF    D0, W
        ADDWF   TMP1, F

        ; -------- add (ADC_VAL << 4) (x16) --------
        MOVF    ADC_VAL, W
        MOVWF   TMP2
        CLRF    D0
        BCF     STATUS, C
        RLF     TMP2, F
        RLF     D0, F
        RLF     TMP2, F
        RLF     D0, F
        RLF     TMP2, F
        RLF     D0, F
        RLF     TMP2, F
        RLF     D0, F

        MOVF    TMP2, W
        ADDWF   TMP0, F
        BTFSC   STATUS, C
        INCF    TMP1, F
        MOVF    D0, W
        ADDWF   TMP1, F

        ; -------- add (ADC_VAL << 1) (x2) --------
        MOVF    ADC_VAL, W
        MOVWF   TMP2
        CLRF    D0
        BCF     STATUS, C
        RLF     TMP2, F
        RLF     D0, F

        MOVF    TMP2, W
        ADDWF   TMP0, F
        BTFSC   STATUS, C
        INCF    TMP1, F
        MOVF    D0, W
        ADDWF   TMP1, F

        ; -------- rounding: add 127 (255/2) --------
        MOVLW   .127
        ADDWF   TMP0, F
        BTFSC   STATUS, C
        INCF    TMP1, F

        ; -------- divide by 255 (floor/rounded) -> value10 (0..50) --------
        CLRF    HUND           ; value10 counter
DIV255_LOOP:
        MOVF    TMP1, W
        BTFSC   STATUS, Z
        GOTO    DIV255_DONE    ; if P_H==0 => P<256 stop
        MOVLW   0xFF
        SUBWF   TMP0, F
        BTFSS   STATUS, C
        DECF    TMP1, F
        INCF    HUND, F
        GOTO    DIV255_LOOP
DIV255_DONE:

        ; Now HUND = value10 in range 0..50
        ; UNITS = HUND/10 , TENS = HUND%10
        CLRF    UNITS
INT10_LOOP:
        MOVLW   .10
        SUBWF   HUND, W
        BTFSS   STATUS, C
        GOTO    INT10_DONE
        MOVLW   .10
        SUBWF   HUND, F
        INCF    UNITS, F
        GOTO    INT10_LOOP
INT10_DONE:
        MOVF    HUND, W
        MOVWF   TENS
        RETURN

;========================================================
; LCD ROUTINES
;========================================================
LCD_INIT:
        CALL    DELAY
        MOVLW   0x38
        CALL    LCD_CMD
        MOVLW   0x0C
        CALL    LCD_CMD
        MOVLW   0x01
        CALL    LCD_CMD
        RETURN

LCD_CMD:
        BANKSEL PORTE
        BCF     PORTE, 1
        BANKSEL PORTD
        MOVWF   PORTD
        BANKSEL PORTE
        BSF     PORTE, 0
        NOP
        BCF     PORTE, 0
        CALL    DELAY
        RETURN

LCD_PUTC:
        BANKSEL PORTE
        BSF     PORTE, 1
        BANKSEL PORTD
        MOVWF   PORTD
        BANKSEL PORTE
        BSF     PORTE, 0
        NOP
        BCF     PORTE, 0
        CALL    DELAY
        RETURN

LCD_CLEAR:
        MOVLW   0x01
        CALL    LCD_CMD
        CALL    DELAY
        RETURN

LCD_HOME:
        MOVLW   0x02
        CALL    LCD_CMD
        RETURN

DELAY:
        MOVLW   d'50'
        MOVWF   TMP2
L1:
        MOVLW   d'100'
        MOVWF   TMP1
L2:
        DECFSZ  TMP1, F
        GOTO    L2
        DECFSZ  TMP2, F
        GOTO    L1
        RETURN

        END
