; ===========================================================================
;  WRX.INC - WRX true hi-res display driver (256 x 176) with optional
;            Chroma81 colour, and the memory layout above the program.
;  Part of ZEMPEST.  (C) 2026 SIMON ROUND.  MIT licence.
;
;  HOW WRX WORKS
;    The ZX81 makes its picture by "executing" the display file at address
;    +$8000: for each byte the ULA forces a NOP onto the data bus and uses
;    the refresh cycle (address I*256 + R) to fetch the 8 pixels. With the
;    RAM pack seeing that refresh address, I and R can point straight at a
;    bitmap in RAM. So for each screen line this driver sets I = the row's
;    high byte and R = its low byte, then executes 32 NOPs at +$8000; R
;    counts up by one per NOP, fetching the row's 32 bytes in order.
;
;  TIMING (every line exactly 207 T-states, one PAL/NTSC scan line)
;    HR1:  LD A,H 4, LD I,A 9, LD A,L 4, RET 10            (into the buffer)
;    LBUF: LD R,A 9, 32 x NOP 128, JP (IX) 8               (back to HRRET)
;    HRRET: ADD HL,DE 11, JP HRPAD 10, DEC B 4, JP NZ 10   = 207
;    Rows are 32 bytes and 32-byte aligned so the low 7 bits of R never wrap
;    inside a row.
;
;  LINE BUFFERS AND COLOUR
;    Each 8-line band has its own line buffer (LD R,A / 32 NOPs / JP (IX)),
;    picked for each line by RET from the line table LTAB (SP points at the
;    table while the picture is drawn). With a Chroma81 in attribute mode the
;    colour of each 8-pixel cell is read from the buffer's address + $8000,
;    so the 32 x NBANDS bytes at ATTR give a grid of colour cells. Without a
;    Chroma81 the NOP bytes are $80 (inverse video): white lines on black.
;    The buffers hold opcodes only (no operand reads), because operand reads
;    at +$8000 would hit the Chroma81's RAM instead of the RAM mirror.
;
;  ROM HAND-OVER
;    The ROM's NMI handler counts the top margin and then does JP (IX):
;    IX = HR draws the picture, CALL $0292 starts the bottom margin and sets
;    IX = HRNEXT; after the margin HRNEXT runs the ROM's VSYNC / FRAMES /
;    keyboard code (CALL $0220) and sets IX = HR again.
;
;  MEMORY (top of 16K, worked out from the sizes below)
;    $7FB4-$7FFE  stack (deepest measured use 48 bytes)
;    BSS          work areas, BSSSIZE bytes (defined in zempest.asm)
;    LTAB         SCRH return addresses
;    LBUFS        NBANDS line buffers of LSTRIDE bytes
;    HSCR         bitmap, SCRH rows x 32 bytes, 32-byte aligned
; ===========================================================================
SCRH    EQU 176                 ; picture lines
NBANDS  EQU SCRH/8              ; 8-line colour bands / line buffers
LSTRIDE EQU 36                  ; bytes per line buffer: 2 + 32 + 2
; memory is laid out down from the top of 16K: stack, work areas (BSS,
; defined in zempest.asm), line table, line buffers, bitmap
BSSTOP  EQU $7FB4               ; stack gets $7FB4-$7FFE (measured use: 44 bytes)
LTAB    EQU BSSTOP-BSSSIZE-SCRH*2       ; one return address per line
LBUFS   EQU LTAB-NBANDS*LSTRIDE         ; line buffers
HSCR    EQU (LBUFS-SCRH*32)&$FFE0       ; bitmap, rows 32-byte aligned
ATTR    EQU LBUFS+$8000+2       ; Chroma81 attributes for band 0, column 0

; ---------------------------------------------------------------------------
; HR - THE WRX DISPLAY ROUTINE. Entered from the ROM's NMI handler by
;   JP (IX) at the end of the top margin. For each of the SCRH lines it
;   loads I with the bitmap row's high byte and A with its low byte, then
;   RETs into that band's line buffer (address popped from LTAB):
;     LD R,A / 32 x NOP / JP (IX)
;   executed at +$8000, so the ULA fetches the row's 32 bytes from
;   I*256+R while the CPU sees NOPs. Every line takes exactly 207
;   T-states. HRJP jumps into a run of NOPs to set the picture position.
;   At the end it restores SP, lets the ROM run the bottom margin
;   (CALL $0292, which sets IX = HRNEXT) and returns to the program.
;   Uses: all (runs inside the NMI chain)
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; HRNEXT - Entered by JP (IX) after the bottom margin: runs the ROM's VSYNC,
;   FRAMES and keyboard code (CALL $0220), points IX back at HR and
;   returns to the program.
;   Uses: all (runs inside the NMI chain)
; ---------------------------------------------------------------------------
HRNEXT: CALL $0220              ; VSYNC, FRAMES, keyboard, top margin
        LD IX,HR
        JP $02A4                ; back to program

SAVESP: DW 0
CHROMA: DB 0                    ; 1 if a Chroma81 was detected

; ---------------------------------------------------------------------------
; WRXINIT - Detect a Chroma81 (port $7FEF bit 5 = 0) and if present switch
;   it to attribute colour mode with a black border. Build the
;   NBANDS line buffers (NOP bytes $00 with Chroma81, $80 = inverse
;   video without, for white on black) and the line table LTAB, then
;   set every band to white.
;   Uses: all
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; SETALL - Set every band to ink colour A (paper black).
;   In:   A = colour
;   Uses: all
; ---------------------------------------------------------------------------
SETALL: LD B,0
        LD C,NBANDS
        JP SETBANDS

; ---------------------------------------------------------------------------
; SETBANDS - Set bands B..B+C-1 to ink colour A. Does nothing without a
;   Chroma81 (its attribute area would otherwise overwrite the line
;   buffers through the RAM mirror).
;   In:   A = colour, B = first band, C = number of bands
;   Uses: AF, BC, DE, HL
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; BANDADDR - Address of the Chroma81 attribute for column 0 of band A
;   (ATTR + A*36).
;   In:   A = band
;   Out:  HL
;   Uses: AF, DE, HL
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; WRXON - Switch the display to WRX hi-res (IX = HR). The ROM's next NMI at
;   the end of a margin jumps there.
;   Uses: IX
; ---------------------------------------------------------------------------
WRXON:  LD IX,HR
        RET
