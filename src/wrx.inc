; ---------------------------------------------------------------------------
; WRX true hi-res display driver (256 x 176) with optional Chroma81 colour.
;
; Each scan line runs exactly 207 T-states. Every 8-line band has its own
; line buffer (LBUF) so that, when a Chroma81 is fitted in attribute mode,
; each band gets its own 32 colour attributes (taken from LBUF+$8000).
; The line buffer address for each line is fetched with RET from a table
; (SP is pointed at the table for the duration of the picture).
; ---------------------------------------------------------------------------
SCRH    EQU 176                 ; picture lines
NBANDS  EQU SCRH/8              ; 8-line colour bands / line buffers
LSTRIDE EQU 36
; memory is laid out down from the top of 16K: stack, work areas (BSS,
; defined in zempest.asm), line table, line buffers, bitmap
BSSTOP  EQU $7FB4               ; stack gets $7FB4-$7FFE (measured use: 44 bytes)
LTAB    EQU BSSTOP-BSSSIZE-SCRH*2       ; one return address per line
LBUFS   EQU LTAB-NBANDS*LSTRIDE         ; line buffers
HSCR    EQU (LBUFS-SCRH*32)&$FFE0       ; bitmap, rows 32-byte aligned
ATTR    EQU LBUFS+$8000+2       ; Chroma81 attributes for band 0, column 0


; ---- display routine: entered from the ROM NMI handler via JP (IX) ----
HR:     LD (SAVESP),SP
        LD SP,LTAB
        LD HL,HSCR
        LD DE,32
        LD IX,HRRET
        LD B,2
HRD:    DJNZ HRD
HRJP:   JP HRSLE-6              ; picture position: jump into the NOP run
        NOP                     ; (settings move the target; 4 T = 8 pixels)
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
HRSLE:  LD B,SCRH
HR1:    LD A,H                  ; 4
        LD I,A                  ; 9   I = bitmap high byte
        LD A,L                  ; 4
        RET                     ; 10  -> LBUFn+$8000: LD R,A / 32 x NOP / JP (IX)
HRRET:  ADD HL,DE               ; 11
        JP HRPAD                ; 10
HRPAD:  DEC B                   ; 4
        JP NZ,HR1               ; 10  (+9+128+8 in LBUF = 207)
        LD SP,(SAVESP)
        CALL $0292              ; bottom margin, IX := HRNEXT, back to program
HRNEXT: CALL $0220              ; VSYNC, FRAMES, keyboard, top margin
        LD IX,HR
        JP $02A4                ; back to program

SAVESP: DW 0
CHROMA: DB 0                    ; 1 if a Chroma81 was detected

; ---- build line buffers and the line table, detect Chroma81 ----
WRXINIT:
        XOR A
        LD (CHROMA),A
        LD BC,$7FEF
        IN A,(C)
        AND $20
        JR NZ,WI0
        LD A,1
        LD (CHROMA),A
        LD A,$30                ; colour enabled, attribute mode, black border
        OUT (C),A
WI0:    LD A,(CHROMA)
        OR A
        LD A,$80                ; inverse NOPs: white on black without colour
        JR Z,WI1
        XOR A                   ; plain NOPs: ink/paper from Chroma81 attributes
WI1:    LD (NOPB),A
        LD HL,LBUFS
        LD C,NBANDS
WI2:    LD (HL),$ED
        INC HL
        LD (HL),$4F
        INC HL
        LD B,32
        LD A,(NOPB)
WI3:    LD (HL),A
        INC HL
        DJNZ WI3
        LD (HL),$DD
        INC HL
        LD (HL),$E9
        INC HL
        LD DE,LSTRIDE-36
        ADD HL,DE
        DEC C
        JR NZ,WI2
        ; line table
        LD HL,LTAB
        LD DE,LBUFS+$8000
        LD C,NBANDS
WI4:    LD B,8
WI5:    LD (HL),E
        INC HL
        LD (HL),D
        INC HL
        DJNZ WI5
        PUSH HL
        LD HL,LSTRIDE
        ADD HL,DE
        EX DE,HL
        POP HL
        DEC C
        JR NZ,WI4
        LD A,7
        JP SETALL

NOPB:   DB 0

; ---- set every band to ink colour A (paper black) ----
SETALL: LD B,0
        LD C,NBANDS
        JP SETBANDS

; ---- set bands B..B+C-1 to ink colour A ----
SETBANDS:
        PUSH AF
        LD A,(CHROMA)
        OR A
        JR Z,SB9
        POP AF
SB0:    PUSH BC
        PUSH AF
        LD A,B
        CALL BANDADDR
        POP AF
        LD B,32
SB1:    LD (HL),A
        INC HL
        DJNZ SB1
        POP BC
        INC B
        DEC C
        JR NZ,SB0
        RET
SB9:    POP AF
        RET

; HL = attribute address of band A
BANDADDR:
        LD L,A
        LD H,0
        ADD HL,HL
        ADD HL,HL               ; *4
        LD D,H
        LD E,L
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL               ; *32
        ADD HL,DE               ; *36
        LD DE,ATTR
        ADD HL,DE
        RET

; ---- switch display to hi-res ----
WRXON:  LD IX,HR
        RET
