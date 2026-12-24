; ===========================================================================
;  ZEMPEST - an original vector tube shooter for the Sinclair ZX81
;  (C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM          MIT licence
;
;  WRX 256x176 hi-res, optional Chroma81 colour, optional AY sound (ZON X
;  ports, off by default), 16K RAM.
;  Assemble with sjasmplus:   sjasmplus zempest.asm   ->  zempest.p
;  Debug builds: -DSTARTLV=n (start web n+1), -DTESTLANE (enemies spawn in
;  the claw's lane), -DTICKS (count updates), -DOUTNAME='"x.p"'.
;
;  FILES
;    zempest.asm  this file: the game
;    wrx.inc      WRX display driver, Chroma81 colour, memory layout above code
;    sysvars.inc  ZX81 system variables + small tables in the printer buffer
;    ptail.inc    BASIC lines 2 and 10, display file, variables, end of file
;    shapes.inc   16 webs + perspective table   (from gen_shapes.py)
;    font.inc     vector stroke font             (from gen_font.py)
;    text.inc     instruction pages + dictionary (from gen_text.py)
;
;  CONTENTS (sections of this file, in order)
;    constants and record layouts
;    MAIN / TITLE / NEWGAME / GAMELOOP / GAMEOVER   - game flow
;    INSTRUCTIONS, SETTINGS                          - front-end screens
;    LEVEL SET-UP     difficulty, web shape and perspective table
;    GEOMETRY         points on the web, object scripts, the web itself
;    LINE DRAWING     Bresenham lines, pixel addresses, CLS
;    TEXT             vector font printing, numbers
;    HUD              score line, scoring, extra lives
;    INPUT            keys, demo player, claw movement, firing
;    OBJECTS          shots, enemies, spawning, drawing, collisions, zapper,
;                     spines, pause, demo
;    OBJECT COLOURS   Chroma81 colour boxes
;    EFFECTS          explosion, the dive
;    TIMING           frame waits
;    SOUND            AY sound effects (SFX, SNDSTEP)
;    RANDOM           random numbers, band colours
;    DATA             scripts, tables, strings, settings, variables
;
;  COORDINATES
;    Screen x 0-255, y 0-175 (rows 0-9 are the score line). A lane is the
;    strip between rim points i and i+1 (16 lanes, 17 points). Depth runs
;    from 0 at the rim to 255 at the far end; the drawing depth step is
;    depth/8 (0-31), and the far end itself is step 32. Positions across a
;    lane are in eighths: 0 = left edge, 4 = centre, 8 = right edge.
;
;  RULES (the WRX display runs inside the ROM's NMI handler)
;    IX belongs to the display driver (HR / HRNEXT); never use it.
;    IY must stay $4000 (ROM system variables).
;    AF' is the ROM's NMI line counter; never use EX AF,AF'.
;    No HALT, and never read port $FE: read keys from LAST_K.
;    Lines must stay above row SCRH, or the line buffers get overwritten.
;    GETKEYS and KEYCODE change BC and HL.
; ===========================================================================
        DEVICE NOSLOT64K
        ORG $4009
        INCLUDE "sysvars.inc"

; ---------------------------------------------------------------------------
; START - Entry point at $4082 (RAND USR 16514). Jumps over the include files
;   and data to MAIN.
;   Uses: AF
; ---------------------------------------------------------------------------
START:  JP MAIN

; ---- constants -------------------------------------------------------------
K_S     EQU 9                   ; KEYCODE values (row*8 + column)
K_1     EQU 24
K_6     EQU 36
K_H     EQU 52
K_Q     EQU 16
K_I     EQU 42
K_SPC   EQU 56
DEMOLEN EQU 2250                ; demo length in frames (45 s at 50 Hz)
MAXE    EQU 8                   ; enemy slots
ESIZE   EQU 10                  ; bytes per enemy record
MAXS    EQU 6                   ; player shot slots
SSIZE   EQU 5                   ; bytes per shot record
BSSSIZE EQU MAXE*ESIZE+MAXS*SSIZE+36+10+8+16+16   ; work areas at the top of RAM

; ---- enemy record (10 bytes; FOREACH copies it to CBUF while processed) -----
CE_TYPE  EQU CBUF+0             ; 0 free, 1 bowtie, 2 carrier, 3 bullet,
                                ; 4 driller, 5 roller, 6 sparker
CE_LANE  EQU CBUF+1             ; lane 0-15
CE_ZF    EQU CBUF+2             ; depth fraction  } CE_ZF/CE_Z read together as
CE_Z     EQU CBUF+3             ; depth 0 = rim, 255 = far end } an 8.8 word
CE_TIM   EQU CBUF+4             ; timer: flip/crawl/roll/spark; driller: target depth
CE_DTYPE EQU CBUF+5             ; look drawn now (0 = nothing; 7 = sparking sparker)
CE_DLANE EQU CBUF+6             ; lane drawn now
CE_DD    EQU CBUF+7             ; depth step drawn now
CE_FLIP  EQU CBUF+8             ; bowtie: flip phase 1-2, bit 7 = leftwards
                                ; driller: 1 = backing away; roller: +1/$FF
                                ; direction; sparker: 1 = sparking
CE_DFLIP EQU CBUF+9             ; flip phase drawn now
; ---- player shot record (5 bytes) -------------------------------------------
CS_ACT   EQU CBUF+0             ; 1 = in flight
CS_LANE  EQU CBUF+1             ; lane
CS_Z     EQU CBUF+2             ; depth 0-255 (moves away from the rim)
CS_DD    EQU CBUF+3             ; depth step drawn now, $FF = not drawn
CS_DLANE EQU CBUF+4             ; lane drawn now

; ---------------------------------------------------------------------------
; MAIN - One-time start-up: sets the stack, builds the WRX line buffers and
;   detects the Chroma81 (WRXINIT), applies the default settings, clears
;   the bitmap and switches the display to hi-res. Falls into TITLE.
;   Uses: all (never returns)
; ---------------------------------------------------------------------------
MAIN:   LD SP,$7FFE
        CALL WRXINIT
        CALL APPLYSET
        CALL CLS
        CALL WRXON
        LD HL,0
        LD (HISCORE),HL
        LD (HISCORE+1),HL

; ===========================================================================
;  GAME FLOW: title, new game, level start, main loop, death, game over
; ===========================================================================

; ---------------------------------------------------------------------------
; TITLE - Title screen. Draws the bold vector title, menu lines, high score,
;   display mode and copyright, then loops: blinks PRESS SPACE TO PLAY,
;   starts a game on fire, opens settings on S or instructions on I, and
;   after about 20 seconds idle (IDLE) starts the attract-mode demo.
;   Uses: all (never returns)
; ---------------------------------------------------------------------------
TITLE:  XOR A
        LD (DEMO),A
        CALL CLS
        LD HL,TITLECOL
        CALL SETCOLTAB
        CALL SETOR
        ; big bold title
        LD HL,$0405             ; TSY=4, TSX=5
        LD (TSX),HL
        LD DE,TPOS              ; drawn three times, offset, for bold lines
TI0:    LD A,(DE)
        OR A
        JR Z,TI0b
        LD L,A
        INC DE
        LD A,(DE)
        LD H,A
        INC DE
        LD (TX),HL
        PUSH DE
        LD HL,S_TITLE
        CALL PRINT
        POP DE
        JR TI0
TI0b:
        ; rule lines
        LD HL,$2A14             ; (20,42)
        LD DE,$2AEC             ; (236,42)
        CALL LINEHD
        LD HL,$2C14
        LD DE,$2CEC
        CALL LINEHD
        ; instructions
        LD HL,$0202
        LD (TSX),HL
        LD HL,S_INST
        CALL PRINTLIST
        LD HL,$0101
        LD (TSX),HL
        LD HL,$9053             ; y=144 x=83
        LD (TX),HL
        LD HL,S_HI
        CALL PRINT
        LD HL,HISCORE
        CALL BCDSTR
        LD HL,NUMBUF
        CALL PRINT
        LD HL,$9C53             ; y=156 x=83
        LD DE,S_COL
        LD A,(CHROMA)
        OR A
        JR NZ,TI1
        LD HL,$9C62             ; y=156 x=98
        LD DE,S_MONO
TI1:    LD (TX),HL
        EX DE,HL
        CALL PRINT
        CALL SETXOR
        ; wait for fire released
TW0:    CALL GETKEYS
        AND 1
        JR NZ,TW0
        LD A,1
        LD (BLINK),A
        XOR A
        LD (IDLE),A
TW1:    LD HL,IDLE           ; about 20 seconds untouched: play the demo
        INC (HL)
        LD A,(HL)
        CP 45
        JP NC,DEMOGO
        LD B,22
TW2:    PUSH BC                 ; (GETKEYS and KEYCODE use BC)
        LD B,1
        CALL DELAYF
        CALL GETKEYS
        AND 1
        JR NZ,TWGO
        CALL KEYCODE
        POP BC
        CP K_S
        JP Z,SETTINGS
        CP K_I
        JP Z,INSTR
        DJNZ TW2
        LD HL,$0202
        LD (TSX),HL
        LD HL,$6E0E             ; y=110 x=14
        LD (TX),HL
        LD HL,S_PRESS
        CALL PRINT
        JR TW1

; ---------------------------------------------------------------------------
; TWGO - Fire was pressed on the title: drop the saved loop counter and
;   start a new game.
;   Uses: AF
; ---------------------------------------------------------------------------
TWGO:   POP BC


; ---------------------------------------------------------------------------
; NEWGAME - Start a game with the current settings: seeds the random number
;   generator from FRAMES, sets the start web, lives, score and the
;   first extra-life threshold. NG2 (shared with the demo) clears the
;   web bonus. Falls into NEXTLEVEL.
;   Uses: all
; ---------------------------------------------------------------------------
NEWGAME:
        LD HL,(FRAMES)
        LD A,H
        OR L
        JR NZ,NG1
        INC HL
NG1:    LD (RSEED),HL
        XOR A
        LD (DEMO),A
        LD A,(SET_WEB)
        IFDEF STARTLV
        LD A,STARTLV
        ENDIF
        LD (LEVEL),A
        XOR A
        LD (SCORE),A
        LD (SCORE+1),A
        LD (SCORE+2),A
        LD A,(SET_LIV)
        LD (LIVES),A
        LD A,2
        LD (NEXTBON),A          ; BCD: extra life at 20000
NG2:    XOR A
        LD (BONUSB+1),A
        LD (BONUSB+2),A

; ---------------------------------------------------------------------------
; NEXTLEVEL - Set up the current LEVEL (shape, difficulty, colours) and show the
;   LEVEL nn screen. Falls into RESTART.
;   Uses: all
; ---------------------------------------------------------------------------
NEXTLEVEL:
        CALL SETUPLEVEL
        CALL LEVELINTRO

; ---------------------------------------------------------------------------
; RESTART - (Re)start play on the current web: clears the screen and colours,
;   draws the web, empties the enemy and shot tables, puts the claw on
;   the start lane, marks spines and the HUD for redrawing and resets
;   the timers. Falls into GAMELOOP. Also used after losing a life.
;   Uses: all
; ---------------------------------------------------------------------------
RESTART:
        CALL CLS
        LD A,(TUBECOL)
        LD B,1
        LD C,NBANDS-1
        CALL SETBANDS
        XOR A
        LD (NPAINT),A
        CALL SETOR
        CALL DRAWTUBE
        CALL SETXOR
        CALL CLEAROBJ
        LD A,(PSTART)
        LD (PLANE),A
        LD A,$FF
        LD (PDLANE),A
        LD HL,DSPINE            ; spines need drawing again
        LD B,16
RS1:    LD (HL),A
        INC HL
        DJNZ RS1
        XOR A
        LD (PDEAD),A
        LD (PREVDIR),A
        LD (FIRECOOL),A
        LD A,3
        LD (HUDDIRTY),A
        LD A,24
        LD (SPAWNTIM),A
        LD A,(FRAMES)
        LD (LASTF),A


; ---------------------------------------------------------------------------
; GAMELOOP - Main game loop, one pass per game update (at least 2 frames):
;     demo: any key or the DEMOT time ends the demo;
;     else H pauses (PAUSE) and Q quits (GAMEOVER);
;     INPUT, shots (UDS1), COLLIDE, enemies (UDE1), SPAWN, DRAWSPINES,
;     DRAWCLAW, COLOURS, BONUSCHK, DRAWHUD;
;     then death (DIED) or, when the web is empty, the dive (WARP),
;     web bonus (LVB) and the next level (LVN).
;   Uses: all
; ---------------------------------------------------------------------------
GAMELOOP:
        CALL WAITF
        IFDEF TICKS
        LD HL,(TICKCNT)
        INC HL
        LD (TICKCNT),HL
        ENDIF
        LD A,(DEMO)
        OR A
        JR Z,GLK
        LD A,(LAST_K+1)         ; demo: any key ends it
        INC A
        JP NZ,ENDDEMO
        LD HL,(FRAMES)          ; FRAMES counts down; stop when it passes DEMOT
        LD DE,(DEMOT)
        OR A
        SBC HL,DE
        JP C,ENDDEMO
        JR GLGO
GLK:    CALL KEYCODE
        CP K_H
        CALL Z,PAUSE
        CP K_Q
        JP Z,GAMEOVER
GLGO:   CALL INPUT
        LD HL,SHOTS
        LD BC,MAXS*256+SSIZE
        LD DE,UDS1
        CALL FOREACH
        CALL COLLIDE
        LD HL,ENEMY
        LD BC,MAXE*256+ESIZE
        LD DE,UDE1
        CALL FOREACH
        CALL SPAWN
        CALL DRAWSPINES
        CALL DRAWCLAW
        CALL COLOURS
        CALL BONUSCHK
        LD A,(HUDDIRTY)
        OR A
        CALL NZ,DRAWHUD
        LD A,(PDEAD)
        OR A
        JR NZ,DIED
        ; level complete?
        LD A,(SPAWNLEFT)
        OR A
        JR NZ,GAMELOOP
        LD HL,ENEMY
        LD B,MAXE
GL1:    LD A,(HL)
        OR A
        JR NZ,GAMELOOP
        LD DE,ESIZE
        ADD HL,DE
        DJNZ GL1
        ; ---- level cleared: dive to the next web ----
        CALL WARP
        JR NC,LVB
        LD A,(DEMO)
        OR A
        JR NZ,LVN
        LD HL,LIVES             ; caught on a spine
        DEC (HL)
        JP Z,GAMEOVER
        JR LVN
LVB:    LD A,(LEVEL)            ; web bonus: 250 per web number, max 5000
        INC A
        CP 20
        JR C,LVB1
        LD A,20
LVB1:   LD B,A
        LD DE,0
LVB2:   LD A,E
        ADD A,$50
        DAA
        LD E,A
        LD A,D
        ADC A,$02
        DAA
        LD D,A
        DJNZ LVB2
        LD A,D
        LD (BONUSB+1),A
        LD A,E
        LD (BONUSB+2),A
        CALL ADDSC
LVN:    LD A,(LEVEL)
        INC A
        CP 99
        JR C,LV1
        LD A,98
LV1:    LD (LEVEL),A
        JP NEXTLEVEL

; ---------------------------------------------------------------------------
; DIED - The claw was caught: explosion (BURST), enemies still on the web go
;   back into the wave count, a life is lost (not in the demo), then
;   RESTART or GAMEOVER.
;   Uses: all
; ---------------------------------------------------------------------------
DIED:   XOR A
        LD (BDEPTH),A
        CALL BURST
        ; enemies still alive come back later
        LD HL,ENEMY
        LD B,MAXE
        LD C,0
DI1:    LD A,(HL)
        OR A
        JR Z,DI3
        CP 3
        JR Z,DI3
DI2:    INC C
DI3:    LD DE,ESIZE
        ADD HL,DE
        DJNZ DI1
        LD A,(SPAWNLEFT)
        ADD A,C
        LD (SPAWNLEFT),A
        LD A,(DEMO)             ; the demo never runs out of lives
        OR A
        JP NZ,RESTART
        LD HL,LIVES
        DEC (HL)
        JP NZ,RESTART


; ---------------------------------------------------------------------------
; GAMEOVER - Game over (also Q to quit). In the demo this just returns to the
;   title. Otherwise shows GAME OVER and the score, records a new high
;   score, waits 4 seconds and returns to TITLE.
;   Uses: all
; ---------------------------------------------------------------------------
GAMEOVER:
        LD A,(DEMO)
        OR A
        JP NZ,ENDDEMO
        CALL CLS
        LD A,10
        CALL SETALL
        CALL SETOR
        LD HL,$0504
        LD (TSX),HL
        LD HL,$3C24             ; y=60 x=36
        LD (TX),HL
        LD HL,S_GAMEOVER
        CALL PRINT
        ; score
        LD HL,$0202
        LD (TSX),HL
        LD HL,$6C3E             ; y=108 x=62
        LD (TX),HL
        LD HL,S_SCORE
        CALL PRINT
        LD HL,SCORE
        CALL BCDSTR
        LD HL,NUMBUF
        CALL PRINT
        ; new high score?
        LD HL,SCORE
        LD DE,HISCORE
        LD B,3
GO1:    LD A,(DE)
        CP (HL)
        JR C,GO2                ; hi < score
        JR NZ,GO3               ; hi > score
        INC HL
        INC DE
        DJNZ GO1
        JR GO3
GO2:    LD HL,SCORE
        LD DE,HISCORE
        LD BC,3
        LDIR
        LD HL,$8C26             ; y=140 x=38
        LD (TX),HL
        LD HL,S_NEWHI
        CALL PRINT
GO3:    CALL SETXOR
        LD B,200
        CALL DELAYF
        JP TITLE


; ===========================================================================
;  INSTRUCTIONS  (I from the title; SPACE for the next page; I to return)
; ===========================================================================

; ---------------------------------------------------------------------------
; INSTR - Instructions screens (I on the title). Draws page IPAGE from PAGES
;   (text.inc): heading at scale 3, body lines at scale 1 every 10
;   pixels, footer with the page number. SPACE shows the next page
;   (wrapping after 3), I returns to the title.
;   Uses: all
; ---------------------------------------------------------------------------
INSTR:  XOR A
        LD (IPAGE),A
IP0:    CALL CLS
        LD HL,INSTCOL
        CALL SETCOLTAB
        CALL SETOR
        LD A,(IPAGE)
        ADD A,A
        LD E,A
        LD D,0
        LD HL,PAGES
        ADD HL,DE
        LD E,(HL)
        INC HL
        LD D,(HL)
        EX DE,HL
        LD A,(HL)               ; heading x
        INC HL
        LD (TX),A
        LD A,4
        LD (TY),A
        LD DE,$0303
        LD (TSX),DE
        CALL PRINT
        INC HL
        LD DE,$0101
        LD (TSX),DE
        LD A,30
        LD (TY),A
IP1:    LD A,(HL)               ; body lines until $FF
        CP $FF
        JR Z,IP2
        LD A,4
        LD (TX),A
        CALL PRINT
        INC HL
        LD A,(TY)
        ADD A,10
        LD (TY),A
        JR IP1
IP2:    LD HL,$A804             ; y=168 x=4
        LD (TX),HL
        LD HL,S_IFOOT
        CALL PRINT
        LD A,(IPAGE)
        ADD A,'1'
        CALL PCHAR
        LD A,'/'
        CALL PCHAR
        LD A,'3'
        CALL PCHAR
        CALL SETXOR
        LD A,$FF
        LD (LASTKC),A
IP3:    LD B,1
        CALL DELAYF
        CALL KEYCODE
        LD HL,LASTKC
        CP (HL)
        JR Z,IP3
        LD (HL),A
        CP K_I
        JP Z,TITLE
        CP K_SPC
        JR NZ,IP3
        LD A,(IPAGE)
        INC A
        CP 3
        JR C,IP4
        XOR A
IP4:    LD (IPAGE),A
        JP IP0

; ===========================================================================
;  SETTINGS SCREEN  (S from the title screen; S again to return)
; ===========================================================================

; ---------------------------------------------------------------------------
; SETTINGS - Settings screen (S on the title). Lists settings 1-9 with their
;   values; a new press of keys 1-9 steps that setting (NEXTSET) and
;   redraws its value (DRAWVAL); S returns to the title. Key codes:
;   1-5 = 24-28, 9/8/7/6 = 33/34/35/36.
;   Uses: all
; ---------------------------------------------------------------------------
SETTINGS:
        CALL CLS
        LD HL,SETCOL
        CALL SETCOLTAB
        CALL SETOR
        LD HL,$0304
        LD (TSX),HL
        LD HL,$0824             ; y=8 x=36
        LD (TX),HL
        LD HL,S_SETTINGS
        CALL PRINT
        LD HL,S_SETLIST
        CALL PRINTLIST
        LD B,0
SEW0:   PUSH BC
        CALL DRAWVAL
        POP BC
        INC B
        LD A,B
        CP 9
        JR NZ,SEW0
        CALL SETXOR
        LD A,$FF
        LD (LASTKC),A
SEWLP:   LD B,1
        CALL DELAYF
        CALL KEYCODE
        LD HL,LASTKC
        CP (HL)
        JR Z,SEWLP               ; wait for a new key press
        LD (HL),A
        CP K_S
        JP Z,TITLE
        SUB 24                  ; keys 1-5 = codes 24-28
        JR C,SEWLP
        CP 5
        JR C,SEW1
        SUB 9                   ; keys 9,8,7,6 = codes 33-36
        JR C,SEWLP
        CP 4
        JR NC,SEWLP
        NEG
        ADD A,8                 ; 9->8, 8->7, 7->6, 6->5 (setting numbers)
SEW1:   LD B,A
        PUSH BC
        CALL NEXTSET
        POP BC
        CALL DRAWVAL
        JR SEWLP

; ---------------------------------------------------------------------------
; NEXTSET - Advance setting B to its next value, wrapping from max back to min
;   (limits in SETLIM), then apply the settings (APPLYSET).
;   In:   B = setting number 0-8
;   Uses: AF, BC, DE, HL
; ---------------------------------------------------------------------------
NEXTSET:
        LD A,B
        ADD A,A
        LD E,A
        LD D,0
        LD HL,SETLIM
        ADD HL,DE               ; HL -> min, max
        LD A,B
        LD E,A
        PUSH HL
        LD HL,SET_SPD
        ADD HL,DE               ; HL -> setting
        POP DE                  ; DE -> min,max
        LD A,(DE)
        LD C,A                  ; min
        INC DE
        LD A,(DE)
        LD B,A                  ; max
        LD A,(HL)
        INC A
        CP B
        JR C,NS1
        JR Z,NS1
        LD A,C
NS1:    LD (HL),A
        JP APPLYSET

; ---------------------------------------------------------------------------
; APPLYSET - Apply settings that act immediately: key repeat delay/rate from
;   REPTAB, picture position (patches the JP at HRJP into the NOP run
;   of the display routine) and the 50/60 Hz margin (MARGIN).
;   Uses: AF, DE, HL
; ---------------------------------------------------------------------------
APPLYSET:
        LD A,(SET_REP)
        LD E,A
        ADD A,A
        LD E,A
        LD D,0
        LD HL,REPTAB
        ADD HL,DE
        LD A,(HL)
        LD (RDELAY),A
        INC HL
        LD A,(HL)
        LD (RRATE),A
        LD A,(SET_POS)          ; picture position: jump into the NOP run in HR
        LD E,A
        LD D,0
        LD HL,HRSLE
        OR A
        SBC HL,DE
        LD (HRJP+1),HL
        LD A,(SET_HZ)           ; 50 / 60 Hz margins
        OR A
        LD A,55+(192-SCRH)/2
        JR Z,AS1
        LD A,31+(192-SCRH)/2
AS1:    LD (MARGIN),A
        RET

; ---------------------------------------------------------------------------
; DRAWVAL - Clear and redraw the value of setting B on the settings screen
;   (right-hand column, row y = 30 + 15*B). Numeric settings (lives,
;   start web, screen position) are printed as numbers, the rest as
;   text from VALTABS.
;   In:   B = setting number 0-8
;   Uses: all
; ---------------------------------------------------------------------------
DRAWVAL:
        LD A,B
        ADD A,A
        ADD A,A
        ADD A,A
        ADD A,A
        SUB B                   ; *15
        ADD A,30
        LD (TY),A
        ; clear x 160..255 for 16 rows
        PUSH BC
        LD E,A
        LD D,160
        CALL PIXADDR
        LD C,15
DV1:    PUSH HL
        LD B,12
DV2:    LD (HL),0
        INC HL
        DJNZ DV2
        POP HL
        LD DE,32
        ADD HL,DE
        DEC C
        JR NZ,DV1
        POP BC
        LD A,164
        LD (TX),A
        LD HL,$0202
        LD (TSX),HL
        CALL SETOR
        LD A,B
        CP 2
        JR Z,DVLIV
        CP 3
        JR Z,DVWEB
        CP 6
        JR Z,DVPOS
        ; text value from a table: index = setting value
        LD E,A
        LD D,0
        LD HL,SET_SPD
        ADD HL,DE
        LD C,(HL)               ; value
        LD HL,VALTABS
        ADD HL,DE
        ADD HL,DE
        LD E,(HL)
        INC HL
        LD D,(HL)               ; DE -> pointer list
        LD A,C
        ADD A,A
        LD L,A
        LD H,0
        ADD HL,DE
        LD E,(HL)
        INC HL
        LD D,(HL)
        EX DE,HL
        JR DVP
DVLIV:  LD A,(SET_LIV)
        ADD A,'0'
        LD (NUMBUF),A
        XOR A
        LD (NUMBUF+1),A
        LD HL,NUMBUF
DVP:    CALL PRINT
        JP SETXOR
DVWEB:  LD A,(SET_WEB)
        INC A
DVW1:   CALL PRDEC2
        JP SETXOR
DVPOS:  LD A,(SET_POS)
        JR DVW1

; ---------------------------------------------------------------------------
; SPDSCALE - Scale a speed by the Speed setting: HL = HL * (SET_SPD+2) / 4,
;   i.e. 50%, 75%, 100%, 125% or 150%.
;   In:   HL = speed (8.8)
;   Out:  HL = scaled speed
;   Uses: AF, B, DE, HL
; ---------------------------------------------------------------------------
SPDSCALE:
        LD A,(SET_SPD)
        ADD A,2
        LD B,A
        EX DE,HL
        LD HL,0
SP1:    ADD HL,DE
        DJNZ SP1
        SRL H
        RR L
        SRL H
        RR L
        RET

; ---------------------------------------------------------------------------
; KEYCODE - Decode the ROM's last keyboard scan (LAST_K) into a single key
;   code = row*8 + column (rows: SHIFT-V=0 ... SPACE-B=7; columns
;   0-4 from the outside in). With several keys down it reports the
;   lowest row and column. Used for menu keys and H/Q.
;   Out:  A = key code, or $FF if no key
;   Uses: AF, BC, HL
; ---------------------------------------------------------------------------
KEYCODE:
        LD HL,(LAST_K)
        LD A,H
        RRA
        CPL
        AND $1F
        JR Z,KCN
        LD C,0
KC1:    RRA
        JR C,KC2
        INC C
        JR KC1
KC2:    LD A,L
        CPL
        OR A
        JR Z,KCN
        LD B,0
KC3:    RRA
        JR C,KC4
        INC B
        JR KC3
KC4:    LD A,B
        RLCA
        RLCA
        RLCA
        OR C
        RET
KCN:    LD A,$FF
        RET

; ===========================================================================
;  LEVEL SET-UP
; ===========================================================================

; ---------------------------------------------------------------------------
; SETUPLEVEL - Set up LEVEL: builds the web (SETUPSHAPE) and works out the
;   difficulty from the level number L (0 based):
;     enemy speed $0300 + 16L (max $0700), bullet speed $0700, both
;     scaled by the Speed setting; flip interval 32-2L (min 8);
;     spawn interval 22-2L (min 6); carrier chance (L-1)*10 (max 70);
;     enemy fire 2+L (max 16) scaled by the Enemy fire setting;
;     rim crawl interval 10-L/2 (min 4); wave size 8+L+2*(L/16)
;     (max 30) scaled by the Enemies setting; driller, roller and
;     sparker chances (PROB). Seeds RSEED from L so a level always
;     attacks the same way, gives 2 zaps, clears the spines and
;     picks the web colour for this 16-level cycle.
;   Uses: all
; ---------------------------------------------------------------------------
SETUPLEVEL:
        LD A,(LEVEL)
        AND 15
        CALL SETUPSHAPE
        LD A,(LEVEL)
        LD C,A                  ; C = level (0 based)
        ; enemy speed (8.8 depth units per tick)
        LD L,A
        LD H,0
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL               ; *16
        LD DE,$0300             ; enemies climb faster
        ADD HL,DE
        LD A,H
        CP 7
        JR C,SL1
        LD HL,$0700
SL1:    CALL SPDSCALE
        LD (ESPEED),HL
        LD HL,$0700
        CALL SPDSCALE
        LD (BULSPD),HL
        ; flip interval = max(8, 32-2L)
        LD A,C
        ADD A,A
        LD B,A
        LD A,32
        SUB B
        JR C,SL2a
        CP 8
        JR NC,SL2
SL2a:   LD A,8
SL2:    LD (FLIPINT),A
        ; spawn interval = max(6, 22-2L)
        LD A,22
        SUB B
        JR C,SL3a
        CP 6
        JR NC,SL3
SL3a:   LD A,6
SL3:    LD (SPAWNINT),A
        ; tanker chance = min(100, (L-1)*10), none on level 1
        LD A,C
        OR A
        JR Z,SL4
        DEC A
        CP 7
        JR C,SL4b
        LD A,7
SL4b:   LD B,A
        ADD A,A
        ADD A,A
        ADD A,B
        ADD A,A                 ; *10
SL4:    LD (TANKPROB),A
        ; enemy fire chance = min(16, 2+L)
        LD A,C
        ADD A,2
        CP 16
        JR C,SL5
        LD A,16
SL5:    LD B,A                  ; B = normal fire chance
        LD A,(SET_FIRE)
        OR A
        JR Z,SL5c               ; 0 off -> 0
        CP 2
        LD A,B
        JR Z,SL5c               ; 2 normal
        JR NC,SL5h
        SRL A                   ; 1 low: half
        JR SL5c
SL5h:   ADD A,A                 ; 3 high: double
SL5c:   LD (FIREPROB),A
        ; rim crawl interval = max(4, 10-L/2)
        LD A,C
        SRL A
        LD B,A
        LD A,10
        SUB B
        JR C,SL6a
        CP 4
        JR NC,SL6
SL6a:   LD A,4
SL6:    LD (CRAWLINT),A
        ; number of enemies = min(30, 8 + L + 2*cycle)
        LD A,C
        RRCA
        RRCA
        RRCA
        AND $1E                 ; 2*(L/16)
        ADD A,C
        ADD A,8
        CP 30
        JR C,SL7
        LD A,30
SL7:    LD B,A                  ; B = normal wave size
        LD A,(SET_ENM)
        CP 1
        LD A,B
        JR Z,SL7b               ; normal
        JR NC,SL7m
        SRL A                   ; fewer: half, at least 4
        CP 4
        JR NC,SL7b
        LD A,4
        JR SL7b
SL7m:   SRL A                   ; more: x1.5
        ADD A,B
SL7b:   LD (SPAWNLEFT),A
        ; procedural wave: random generator seeded from the level number
        LD A,C
        LD H,A
        LD L,A
        LD DE,$9E37
        ADD HL,DE
        LD A,H
        OR L
        JR NZ,SL8
        INC L
SL8:    LD (RSEED),HL
        LD A,2
        LD (ZAPS),A
        LD HL,SPINE
        LD B,16
SL9:    LD (HL),255
        INC HL
        DJNZ SL9
        ; mix of the newer enemies
        LD A,(LEVEL)
        LD BC,$0206             ; drillers from web 3: +6 per web, max 40
        LD D,40
        CALL PROB
        LD (DRILLPROB),A
        LD A,(LEVEL)
        LD BC,$0405             ; rollers from web 5
        LD D,36
        CALL PROB
        LD (ROLLPROB),A
        LD A,(LEVEL)
        LD BC,$0604             ; sparkers from web 7
        LD D,28
        CALL PROB
        LD (SPARKPROB),A
        ; colour for this cycle of 16 levels
        LD A,C
        RRCA
        RRCA
        RRCA
        RRCA
        AND 7
        LD E,A
        LD D,0
        LD HL,COLTAB
        ADD HL,DE
        LD A,(HL)
        LD (TUBECOL),A
        RET

; ---------------------------------------------------------------------------
; PROB - Chance (out of 256) of a newer enemy type: 0 before its first level,
;   then step per level after that, capped.
;   In:   A = level, B = first level, C = step, D = cap
;   Out:  A = chance
;   Uses: AF, E
; ---------------------------------------------------------------------------
PROB:   SUB B
        JR C,PR0
        INC A
        LD E,A
        XOR A
PR1:    ADD A,C
        CP D
        JR NC,PR2
        DEC E
        JR NZ,PR1
        RET
PR2:    LD A,D
        RET
PR0:    XOR A
        RET

; ---------------------------------------------------------------------------
; LEVELINTRO - The LEVEL nn screen between webs, with the web bonus earned by
;   the last dive (then cleared) and DEMO in the demo. Shows for
;   60 frames.
;   Uses: all
; ---------------------------------------------------------------------------
LEVELINTRO:
        CALL CLS
        LD A,(TUBECOL)
        CALL SETALL
        LD A,14
        LD B,0
        LD C,1
        CALL SETBANDS
        CALL SETOR
        LD HL,$0504
        LD (TSX),HL
        LD HL,$4C24
        LD (TX),HL
        LD HL,S_LEVEL
        CALL PRINT
        LD A,(LEVEL)
        INC A
        CALL PRDEC2
        LD A,(BONUSB+1)
        LD HL,BONUSB+2
        OR (HL)
        JR Z,LI1
        LD HL,$0202
        LD (TSX),HL
        LD HL,$7836             ; y=120 x=54
        LD (TX),HL
        LD HL,S_BONUS
        CALL PRINT
        LD HL,BONUSB
        CALL BCDSTR
        LD HL,NUMBUF
        CALL PRINT
        XOR A
        LD (BONUSB+1),A
        LD (BONUSB+2),A
LI1:    LD A,(DEMO)
        OR A
        JR Z,LI2
        LD HL,$0303
        LD (TSX),HL
        LD HL,$1E50             ; y=30 x=80
        LD (TX),HL
        LD HL,S_DEMO
        CALL PRINT
LI2:    CALL SETXOR
        LD B,60
        JP DELAYF

; ---------------------------------------------------------------------------
; CLEAROBJ - Empty the enemy table and mark every player shot as unused and not
;   drawn (drawn depth $FF).
;   Uses: AF, B, HL
; ---------------------------------------------------------------------------
CLEAROBJ:
        LD HL,ENEMY
        LD B,MAXE*ESIZE
CO0:    LD (HL),0
        INC HL
        DJNZ CO0
        LD HL,SHOTS
        LD B,MAXS
CO0b:   LD (HL),0
        INC HL
        INC HL
        INC HL
        LD (HL),$FF
        INC HL
        INC HL
        DJNZ CO0b
        RET

; ---------------------------------------------------------------------------
; SETUPSHAPE - Build the web for shape A (0-15):
;     1. find its record in SHAPES (records are variable length);
;     2. read the flags (closed, mirrored), vanishing point and start
;        lane;
;     3. unpack the 17 rim points into the first row of PROJ,
;        rebuilding mirrored shapes (point j = mirror of point c-j,
;        x -> 256-x; point 16 = point 0 when c = 15);
;     4. project the rim towards the vanishing point at the 9 stored
;        depths 0,4..32 (DSCALE), in place, into PROJ.
;   In:   A = shape number
;   Uses: all
; ---------------------------------------------------------------------------
SETUPSHAPE:
        LD HL,SHAPES
        OR A
        JR Z,SU3
        LD B,A
SU1:    LD A,(HL)               ; skip a shape
        LD DE,38
        BIT 1,A
        JR Z,SU2
        INC HL
        INC HL
        INC HL
        INC HL
        LD A,(HL)               ; mirrored: c byte, then (c/2+1) points
        SRL A
        INC A
        ADD A,A
        INC A
        LD E,A
SU2:    ADD HL,DE
        DJNZ SU1
SU3:    LD A,(HL)
        LD C,A
        AND 1
        LD (CLOSED),A
        INC HL
        LD A,(HL)
        LD (VX),A
        INC HL
        LD A,(HL)
        LD (VY),A
        INC HL
        LD A,(HL)
        LD (PSTART),A
        INC HL
        ; unpack the 17 rim points into the first row of PROJ
        LD DE,PROJ
        BIT 1,C
        JR NZ,SU4
        LD BC,34
        LDIR
        JR SU6
SU4:    LD A,(HL)               ; c
        INC HL
        LD (MC),A
        SRL A
        INC A
        LD C,A                  ; n points stored
        ADD A,A
        PUSH BC
        LD C,A
        LD B,0
        LDIR                    ; DE -> after them
        POP BC
        LD A,(MC)
        SUB C                   ; first source point c-n
        LD B,A
        INC B
        ADD A,A
        LD L,A
        LD H,0
        PUSH DE
        LD DE,PROJ
        ADD HL,DE
        POP DE
SU5:    LD A,(HL)               ; mirror image: x -> 256-x
        NEG
        LD (DE),A
        INC HL
        INC DE
        LD A,(HL)
        LD (DE),A
        INC DE
        DEC HL
        DEC HL
        DEC HL
        DJNZ SU5
        LD A,(MC)
        CP 15
        JR NZ,SU6
        LD HL,PROJ              ; point 16 = point 0
        LDI
        LDI
SU6:    LD HL,PROJ
        LD (RIMPTR),HL
        LD HL,PROJ
        LD (PPTR),HL
        LD HL,DSCALE
        LD (DPTR),HL
        LD C,9
SS1:    LD HL,(DPTR)
        LD A,(HL)
        INC HL
        LD (DPTR),HL
        LD (PS),A
        LD HL,(RIMPTR)
        LD B,17
SS2:    PUSH BC
        LD C,(HL)
        INC HL
        LD A,(VX)
        CALL PROJ1
        CALL PPUT
        LD C,(HL)
        INC HL
        LD A,(VY)
        CALL PROJ1
        CALL PPUT
        POP BC
        DJNZ SS2
        DEC C
        JR NZ,SS1
        RET

; ---------------------------------------------------------------------------
; PPUT - Store A at (PPTR) and advance PPTR.
;   In:   A = byte
;   Uses: -
; ---------------------------------------------------------------------------
PPUT:   PUSH HL
        LD HL,(PPTR)
        LD (HL),A
        INC HL
        LD (PPTR),HL
        POP HL
        RET

; ---------------------------------------------------------------------------
; PROJ1 - Project one coordinate towards the vanishing point:
;   A = v + (c - v) * PS / 256.
;   In:   C = rim coordinate, A = vanishing-point coordinate, (PS) = scale
;   Out:  A = projected coordinate
;   Uses: AF, BC
; ---------------------------------------------------------------------------
PROJ1:  LD B,A
        LD A,C
        SUB B
        JR C,PJN
        CALL SCALEA
        ADD A,B
        RET
PJN:    NEG
        CALL SCALEA
        LD C,A
        LD A,B
        SUB C
        RET

; ---------------------------------------------------------------------------
; SCALEA - A = round(A * (PS) / 256).
;   In:   A
;   Out:  A
;   Uses: AF
; ---------------------------------------------------------------------------
SCALEA: PUSH BC
        PUSH DE
        PUSH HL
        LD E,A
        LD A,(PS)
        LD H,A
        CALL MUL8
        LD A,H
        BIT 7,L
        JR Z,SC1
        INC A
SC1:    POP HL
        POP DE
        POP BC
        RET

; ---------------------------------------------------------------------------
; MUL8 - 8 x 8 bit unsigned multiply.
;   In:   H, E
;   Out:  HL = H * E
;   Uses: AF, B, D, HL
; ---------------------------------------------------------------------------
MUL8:   LD D,0
        LD L,D
        LD B,8
M8:     ADD HL,HL
        JR NC,M8N
        ADD HL,DE
M8N:    DJNZ M8
        RET

; ===========================================================================
;  GEOMETRY
; ===========================================================================

; ---------------------------------------------------------------------------
; PTADDR - Rim/edge points of a lane at any depth. Depths 0,4,8..32 are read
;   straight from PROJ; depths in between are interpolated (1/4, 1/2
;   or 3/4 of the way to the next stored depth) into EDGEBUF. Either
;   way HL points at 4 bytes: x,y of edge point E then of point E+1.
;   In:   D = depth 0-32, E = edge point 0-16
;   Out:  HL -> x0,y0,x1,y1
;   Uses: AF, BC, HL (DE kept)
; ---------------------------------------------------------------------------
PTADDR: LD A,D
        AND 3
        LD (PFRAC),A
        LD A,D
        RRCA
        RRCA
        AND $0F                 ; stored level
        LD L,A
        LD H,0
        ADD HL,HL
        LD B,H
        LD C,L                  ; 2 level
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL               ; 32 level
        ADD HL,BC               ; 34 level
        LD A,E
        ADD A,A
        LD C,A
        LD B,0
        ADD HL,BC
        LD BC,PROJ
        ADD HL,BC
        LD A,(PFRAC)
        OR A
        RET Z
        PUSH DE
        EX DE,HL                ; DE -> nearer level
        LD HL,34
        ADD HL,DE               ; HL -> further level
        LD BC,EDGEBUF
        CP 2
        JR Z,PTH
        JR NC,PTF
PTN:    LD A,(DE)               ; 1/4 of the way: halfway, then halfway to nearer
        ADD A,(HL)
        RRA
        EX DE,HL
        ADD A,(HL)
        EX DE,HL
        RRA
        CALL PTPUT
        JR NZ,PTN
        JR PTX
PTH:    LD A,(DE)               ; halfway
        ADD A,(HL)
        RRA
        CALL PTPUT
        JR NZ,PTH
        JR PTX
PTF:    LD A,(DE)               ; 3/4 of the way: halfway, then halfway to further
        ADD A,(HL)
        RRA
        ADD A,(HL)
        RRA
        CALL PTPUT
        JR NZ,PTF
PTX:    POP DE
        LD HL,EDGEBUF
        RET

; ---------------------------------------------------------------------------
; PTPUT - Helper for PTADDR: store A at (BC), step DE, HL and BC, and return
;   NZ while EDGEBUF is not yet full.
;   In:   A
;   Out:  NZ = more to do
;   Uses: AF, BC, DE, HL
; ---------------------------------------------------------------------------
PTPUT:  LD (BC),A
        INC DE
        INC HL
        INC BC
        LD A,C
        CP (EDGEBUF+4)&$FF
        RET

; ---------------------------------------------------------------------------
; LANEPT - A point inside a lane: across position f in eighths (0 = left
;   edge, 4 = centre, 8 = right edge) at a given depth. Uses the two
;   edges and their midpoint with FTAB (base point, target point,
;   shift), so no multiplication is needed.
;   In:   D = depth, E = lane, A = f (0-8)
;   Out:  B = x, C = y
;   Uses: all
; ---------------------------------------------------------------------------
LANEPT: LD (LPF),A
        CALL PTADDR
        LD (PE0),HL
        INC HL
        INC HL
        LD (PE1),HL
        DEC HL
        DEC HL
        CALL MIDPT              ; lane centre -> CPT
        LD HL,CPT
        LD (PC0),HL
        LD A,(LPF)
        LD C,A
        ADD A,A
        ADD A,C
        LD C,A
        LD B,0
        LD HL,FTAB
        ADD HL,BC
        LD A,(HL)
        CALL SELPT
        PUSH DE
        INC HL
        LD A,(HL)
        CALL SELPT
        INC HL
        LD A,(HL)
        LD (LSH),A
        POP HL                  ; HL -> base point, DE -> target point
        LD A,(DE)
        LD C,A
        LD A,(HL)
        CALL SLERP
        LD (LPX),A
        INC HL
        INC DE
        LD A,(DE)
        LD C,A
        LD A,(HL)
        CALL SLERP
        LD C,A
        LD A,(LPX)
        LD B,A
        RET

; ---------------------------------------------------------------------------
; SELPT - Pick one of the three LANEPT points: 0 = left edge (PE0),
;   1 = centre (PC0), 2 = right edge (PE1). PE0, PC0, PE1 must stay
;   next to each other in memory.
;   In:   A = 0-2
;   Out:  DE -> point
;   Uses: AF, DE
; ---------------------------------------------------------------------------
SELPT:  PUSH HL
        ADD A,A
        LD E,A
        LD D,0
        LD HL,PE0
        ADD HL,DE
        LD E,(HL)
        INC HL
        LD D,(HL)
        POP HL
        RET

; ---------------------------------------------------------------------------
; SLERP - A = base + (target - base) >> LSH, signed; LSH 0 returns base.
;   In:   A = base, C = target, (LSH) = shift 0-2
;   Out:  A
;   Uses: AF, BC
; ---------------------------------------------------------------------------
SLERP:  LD B,A
        LD A,(LSH)
        OR A
        LD A,B
        RET Z
        LD A,C
        SUB B
        JR C,SLN
        CALL SHRA
        ADD A,B
        RET
SLN:    NEG
        CALL SHRA
        LD C,A
        LD A,B
        SUB C
        RET

; ---------------------------------------------------------------------------
; SHRA - A = A >> (LSH), unsigned.
;   In:   A
;   Out:  A
;   Uses: AF
; ---------------------------------------------------------------------------
SHRA:   PUSH BC
        LD B,A
        LD A,(LSH)
        LD C,A
        LD A,B
SH1:    SRL A
        DEC C
        JR NZ,SH1
        POP BC
        RET

; across position f (eighths): base point, target point, shift
; points: 0 = left edge, 1 = lane centre, 2 = right edge

; ---------------------------------------------------------------------------
; MIDPT - Midpoint of two consecutive points, stored in CPT.
;   In:   HL -> x0,y0,x1,y1
;   Out:  B = x, C = y, CPT = (x,y)
;   Uses: AF, BC, HL
; ---------------------------------------------------------------------------
MIDPT:  LD A,(HL)
        INC HL
        INC HL
        ADD A,(HL)
        RRA
        LD (CPT),A
        LD B,A
        DEC HL
        LD A,(HL)
        INC HL
        INC HL
        ADD A,(HL)
        RRA
        LD (CPT+1),A
        LD C,A
        RET

; ---------------------------------------------------------------------------
; DRAWOBJ - Draw (XOR) an object script on a lane. Script bytes: bit 7 = move
;   without drawing, bits 6-3 = across position f (0-8), bits 2-0 =
;   extra depth 0-4, or 5-7 = outward 1-3 (outside the rim, used by
;   the claw: see DOOUT). $FF ends the script. Drawing the same
;   script again erases it.
;   In:   A = lane, B = base depth, HL -> script
;   Uses: all
; ---------------------------------------------------------------------------
DRAWOBJ:
        LD (OLANE),A
        LD A,B
        LD (OD),A
DO1:    LD A,(HL)
        CP $FF
        RET Z
        INC HL
        PUSH HL
        LD (OBYTE),A
        RRCA
        RRCA
        RRCA
        AND 15
        LD (OF),A
        LD A,(OBYTE)
        AND 7
        CP 5
        JR NC,DOOUT
        CALL OBJPT
        JR DODRAW

; ---------------------------------------------------------------------------
; DOOUT - Part of DRAWOBJ: a point outside the rim. Takes the rim point at
;   the current across position and moves it at right angles to the
;   lane's stretch of rim by k/4 of a direction scaled to 9-17 pixels,
;   so the claw keeps its size on short, steep or corner lanes. The
;   result is kept clear of the score line and the screen edges.
;   In:   A = script depth field (5-7)
;   Out:  B = x, C = y
;   Uses: all
; ---------------------------------------------------------------------------
DOOUT:  SUB 4                   ; outward by k = 1..3 (claw parts outside the rim)
        LD (OK),A
        XOR A
        CALL OBJPT              ; point on the rim
        LD A,B
        LD (OX0),A
        LD A,C
        LD (OY0),A
        LD A,(OD)               ; outward = at right angles to this lane's
        LD D,A                  ; stretch of rim: (y0-y1, x1-x0)
        LD A,(OLANE)
        LD E,A
        CALL PTADDR
        LD C,(HL)               ; x0
        INC HL
        LD B,(HL)               ; y0
        INC HL
        LD A,(HL)               ; x1
        INC HL
        SUB C
        LD E,A
        SBC A,A
        LD D,A                  ; DE = x1-x0
        LD A,B
        SUB (HL)
        LD L,A
        SBC A,A
        LD H,A                  ; HL = y0-y1
        EX DE,HL                ; DE = outward x, HL = outward y
        ; scale the direction so its longer side is 9..17 pixels: the claw
        ; keeps its height on short or steep lanes
        LD B,6
DQ1:    CALL DMAX
        CP 9
        JR NC,DQ2
        SLA E
        RL D
        ADD HL,HL
        DJNZ DQ1
DQ2:    CALL DMAX
        CP 18
        JR C,DQ3
        SRA D
        RR E
        SRA H
        RR L
        JR DQ2
DQ3:    PUSH HL
        CALL SCK                ; x = rim x + dx*k/4
        LD A,(OX0)
        CALL ADDCLAMP
        LD (OX0),A
        POP DE
        CALL SCK                ; y = rim y + dy*k/4
        LD A,(OY0)
        CALL ADDCLAMP
        CP 10                   ; keep clear of the score line
        JR NC,DOY1
        LD A,10
DOY1:   CP SCRH
        JR C,DOY2
        LD A,SCRH-1
DOY2:   LD C,A
        LD A,(OX0)
        LD B,A
DODRAW: LD A,(OBYTE)
        RLCA
        JR C,DO3
        CALL LINETO
DO3:    LD A,B
        LD (CURX),A
        LD A,C
        LD (CURY),A
        POP HL
        JP DO1

; ---------------------------------------------------------------------------
; OBJPT - Point of the current DRAWOBJ object at extra depth A and across
;   position (OF); depth is capped at 31.
;   In:   A = extra depth
;   Out:  B = x, C = y
;   Uses: all
; ---------------------------------------------------------------------------
OBJPT:  LD B,A
        LD A,(OD)
        ADD A,B
        CP 32
        JR C,OP1
        LD A,31
OP1:    LD D,A
        LD A,(OLANE)
        LD E,A
        LD A,(OF)
        JP LANEPT

; ---------------------------------------------------------------------------
; DMAX - The larger of |DE| and |HL| for small signed numbers.
;   In:   DE, HL
;   Out:  A
;   Uses: AF, C
; ---------------------------------------------------------------------------
DMAX:   LD A,E
        BIT 7,D
        JR Z,DM1
        NEG
DM1:    LD C,A
        LD A,L
        BIT 7,H
        JR Z,DM2
        NEG
DM2:    CP C
        RET NC
        LD A,C
        RET

; ---------------------------------------------------------------------------
; SCK - DE = DE * k / 4 for k = (OK) 1-3, signed.
;   In:   DE
;   Out:  DE
;   Uses: AF, BC, DE
; ---------------------------------------------------------------------------
SCK:    SRA D
        RR E                    ; d/2
        LD A,(OK)
        CP 2
        RET Z
        LD B,D
        LD C,E
        SRA D
        RR E                    ; d/4
        CP 1
        RET Z
        LD A,E                  ; 3d/4
        ADD A,C
        LD E,A
        LD A,D
        ADC A,B
        LD D,A
        RET

; ---------------------------------------------------------------------------
; ADDCLAMP - A = A + DE, clamped to 0-255.
;   In:   A, DE (signed)
;   Out:  A
;   Uses: AF, HL
; ---------------------------------------------------------------------------
ADDCLAMP:
        LD L,A
        LD H,0
        ADD HL,DE
        BIT 7,H
        JR NZ,RF0
        LD A,H
        OR A
        LD A,L
        RET Z
        LD A,255
        RET
RF0:    XOR A
        RET

; ---------------------------------------------------------------------------
; LINETO - Line from the current point (CURX,CURY) to (B,C).
;   In:   B = x, C = y
;   Uses: AF, DE, HL (BC kept)
; ---------------------------------------------------------------------------
LINETO: PUSH BC
        LD A,(CURX)
        LD (LX0),A
        LD A,(CURY)
        LD (LY0),A
        LD A,B
        LD (LX1),A
        LD A,C
        LD (LY1),A
        CALL LINE
        POP BC
        RET

; ---------------------------------------------------------------------------
; LINEHD - Line from (L,H) to (E,D).
;   In:   L = x0, H = y0, E = x1, D = y1
;   Uses: all
; ---------------------------------------------------------------------------
LINEHD: LD (LX0),HL
        LD (LX1),DE
        JP LINE

; ---------------------------------------------------------------------------
; DRAWTUBE - Draw the web (call in OR mode): rim polyline, far-end polyline
;   and the 17 lines joining them.
;   Uses: all
; ---------------------------------------------------------------------------
DRAWTUBE:
        LD D,0
        CALL POLYD
        LD D,32
        CALL POLYD
        LD E,0
DT1:    PUSH DE
        LD D,0
        CALL PTADDR
        LD A,(HL)
        LD (LX0),A
        INC HL
        LD A,(HL)
        LD (LY0),A
        POP DE
        PUSH DE
        LD D,32
        CALL PTADDR
        LD A,(HL)
        LD (LX1),A
        INC HL
        LD A,(HL)
        LD (LY1),A
        CALL LINE
        POP DE
        INC E
        LD A,E
        CP 17
        JR NZ,DT1
        RET

; ---------------------------------------------------------------------------
; POLYD - Polyline through the 17 edge points at depth D.
;   In:   D = depth
;   Uses: all
; ---------------------------------------------------------------------------
POLYD:  LD E,0
PD1:    PUSH DE
        CALL PTADDR
        LD A,(HL)
        LD (LX0),A
        INC HL
        LD A,(HL)
        LD (LY0),A
        INC HL
        LD A,(HL)
        LD (LX1),A
        INC HL
        LD A,(HL)
        LD (LY1),A
        CALL LINE
        POP DE
        INC E
        LD A,E
        CP 16
        JR NZ,PD1
        RET

; ===========================================================================
;  LINE DRAWING  (Bresenham, OR or XOR plotting)
; ===========================================================================

; ---------------------------------------------------------------------------
; SETOR - Make LINE plot with OR (draw only). SETXOR makes it plot with XOR
;   (draw/erase). Both patch the four plot instructions in LINE.
;   Uses: AF
; ---------------------------------------------------------------------------
SETOR:  LD A,$B1                ; OR C
        JR SETM
SETXOR: LD A,$A9                ; XOR C
SETM:   LD (XOP),A
        LD (YOP),A
        LD (XOP2),A
        LD (YOP2),A
        RET

; ---------------------------------------------------------------------------
; LINE - Bresenham line from (LX0,LY0) to (LX1,LY1) in the current mode.
;   Endpoints may be swapped (so set all four before each call).
;   Lines with an end at or below row SCRH are skipped, to protect the
;   line buffers that follow the bitmap. The step direction and the
;   x-major / y-major loops are patched in place for speed.
;   Uses: all
; ---------------------------------------------------------------------------
LINE:   LD A,(LY0)
        CP SCRH
        RET NC
        LD A,(LY1)
        CP SCRH
        RET NC
        LD A,(LX1)
        LD HL,LX0
        CP (HL)
        JR NC,LN1
        LD HL,(LX0)
        LD DE,(LX1)
        LD (LX0),DE
        LD (LX1),HL
LN1:    LD A,(LX1)
        LD HL,LX0
        SUB (HL)
        LD (DX),A
        LD A,(LY1)
        LD HL,LY0
        SUB (HL)
        JR NC,LNDN
        NEG
        LD B,$D6                ; SUB n
        LD C,$25                ; DEC H
        JR LNST
LNDN:   LD B,$C6                ; ADD A,n
        LD C,$24                ; INC H
LNST:   LD (DY),A
        LD A,B
        LD (XY1),A
        LD (YY1),A
        LD A,C
        LD (XY2),A
        LD (YY2),A
        LD A,(LX0)
        LD D,A
        LD A,(LY0)
        LD E,A
        CALL PIXADDR
        LD A,(DY)
        LD D,A
        LD A,(DX)
        CP D
        JR C,YMAJ
; --- x major: B = count, D = dy, E = error ---
        LD B,A
        LD (XDX+1),A
        SRL A
        LD E,A
        INC B
        DEC B
        JR Z,XEND
XLP:    LD A,(HL)
XOP:    XOR C
        LD (HL),A
        RRC C
        JR NC,XL1
        INC L
XL1:    LD A,E
        SUB D
        JR C,XSTP
        LD E,A
        DJNZ XLP
        JR XEND
XSTP:
XDX:    ADD A,0
        LD E,A
        LD A,L
XY1:    ADD A,32
        LD L,A
        JR NC,XL2
XY2:    INC H
XL2:    DJNZ XLP
XEND:   LD A,(HL)
XOP2:   XOR C
        LD (HL),A
        RET
; --- y major: B = count, D = dx, E = error ---
YMAJ:   LD E,D                  ; E = dy
        LD D,A                  ; D = dx
        LD A,E
        LD B,A
        LD (YDY+1),A
        SRL A
        LD E,A
YLP:    LD A,(HL)
YOP:    XOR C
        LD (HL),A
        LD A,L
YY1:    ADD A,32
        LD L,A
        JR NC,YL1
YY2:    INC H
YL1:    LD A,E
        SUB D
        JR C,YSTP
        LD E,A
        DJNZ YLP
        JR YEND
YSTP:
YDY:    ADD A,0
        LD E,A
        RRC C
        JR NC,YL2
        INC L
YL2:    DJNZ YLP
YEND:   LD A,(HL)
YOP2:   XOR C
        LD (HL),A
        RET

; ---------------------------------------------------------------------------
; PIXADDR - Bitmap address and pixel mask of a point.
;   Address = HSCR + y*32 + x/8.
;   In:   D = x, E = y
;   Out:  HL = byte address, C = mask
;   Uses: AF, C, HL
; ---------------------------------------------------------------------------
PIXADDR:
        LD A,E
        RRCA
        RRCA
        RRCA
        AND $1F
        LD H,A
        LD A,E
        AND 7
        RRCA
        RRCA
        RRCA
        LD L,A
        LD A,D
        RRCA
        RRCA
        RRCA
        AND $1F
        OR L
        ADD A,HSCR&$FF
        LD L,A
        LD A,H
        ADC A,HSCR/256
        LD H,A
        LD A,D
        AND 7
        PUSH HL
        LD HL,MASKTAB
        ADD A,L
        LD L,A
        JR NC,PA1
        INC H
PA1:    LD C,(HL)
        POP HL
        RET

; ---------------------------------------------------------------------------
; CLS - Clear the whole bitmap.
;   Uses: BC, DE, HL
; ---------------------------------------------------------------------------
CLS:    LD HL,HSCR
        LD DE,HSCR+1
        LD BC,SCRH*32-1
        LD (HL),0
        LDIR
        RET

; ===========================================================================
;  TEXT
; ===========================================================================

; ---------------------------------------------------------------------------
; PRINT - Print a 0-terminated string with the vector font at (TX,TY), scale
;   (TSX,TSY); TX advances by 6*TSX per character. Bytes $80+n print
;   dictionary word n (DICT/DICTW in text.inc).
;   In:   HL -> string
;   Out:  HL -> the terminating 0
;   Uses: all
; ---------------------------------------------------------------------------
PRINT:  LD A,(HL)
        OR A
        RET Z
        INC HL
        PUSH HL
        BIT 7,A
        JR NZ,PTOK
        CALL PCHAR
        POP HL
        JR PRINT
PTOK:   AND $7F                 ; a token: print dictionary word n
        LD E,A
        LD D,0
        LD HL,DICT
        ADD HL,DE
        LD E,(HL)
        LD HL,DICTW
        ADD HL,DE
        CALL PRINT
        POP HL
        JR PRINT

; ---------------------------------------------------------------------------
; PRINTLIST - Print a list of strings, each preceded by y, x, scale y, scale x;
;   the list ends with $FF.
;   In:   HL -> list
;   Uses: all
; ---------------------------------------------------------------------------
PRINTLIST:
        LD A,(HL)
        CP $FF
        RET Z
        LD (TY),A
        INC HL
        LD A,(HL)
        LD (TX),A
        INC HL
        LD A,(HL)
        LD (TSY),A
        INC HL
        LD A,(HL)
        LD (TSX),A
        INC HL
        CALL PRINT
        INC HL
        JR PRINTLIST

; ---------------------------------------------------------------------------
; PCHAR - Draw one character with the vector font. The glyph is found through
;   FONTTAB (offset/2 from GLYPHS); each glyph byte is bit 7 = move,
;   bits 6-4 = x 0-4, bits 3-0 = y 0-6, $FF ends it.
;   In:   A = character (ASCII 32-90)
;   Uses: all
; ---------------------------------------------------------------------------
PCHAR:  CP ' '
        JR Z,PCADV
        SUB 32
        LD L,A
        LD H,0
        LD DE,FONTTAB
        ADD HL,DE
        LD A,(HL)
        OR A
        JR Z,PCADV
        LD L,A
        LD H,0
        ADD HL,HL
        LD DE,GLYPHS
        ADD HL,DE
        EX DE,HL
PC1:    LD A,(DE)
        CP $FF
        JR Z,PCADV
        INC DE
        PUSH DE
        LD (OBYTE),A
        RRCA
        RRCA
        RRCA
        RRCA
        AND 7
        LD B,A
        LD A,(TSX)
        CALL MULSM
        LD HL,TX
        ADD A,(HL)
        LD (NX),A
        LD A,(OBYTE)
        AND 15
        LD B,A
        LD A,(TSY)
        CALL MULSM
        LD HL,TY
        ADD A,(HL)
        LD C,A
        LD A,(NX)
        LD B,A
        LD A,(OBYTE)
        RLCA
        CALL NC,LINETO
        LD A,B
        LD (CURX),A
        LD A,C
        LD (CURY),A
        POP DE
        JR PC1
PCADV:  LD A,(TSX)
        LD B,A
        ADD A,A
        ADD A,B
        ADD A,A                 ; 6*TSX
        LD HL,TX
        ADD A,(HL)
        LD (HL),A
        RET

; ---------------------------------------------------------------------------
; MULSM - Small multiply: A = A * B.
;   In:   A, B
;   Out:  A
;   Uses: AF, BC
; ---------------------------------------------------------------------------
MULSM:  LD C,A
        XOR A
        INC B
MS1:    DEC B
        RET Z
        ADD A,C
        JR MS1

; ---------------------------------------------------------------------------
; PRDEC2 - Print A (0-99) as two digits.
;   In:   A
;   Uses: all
; ---------------------------------------------------------------------------
PRDEC2: LD C,0
PD2a:   SUB 10
        JR C,PD2b
        INC C
        JR PD2a
PD2b:   ADD A,'0'+10
        LD (NUMBUF+1),A
        LD A,C
        ADD A,'0'
        LD (NUMBUF),A
        XOR A
        LD (NUMBUF+2),A
        LD HL,NUMBUF
        JP PRINT

; ---------------------------------------------------------------------------
; BCDSTR - Convert 3 BCD bytes (most significant first) to six ASCII digits in
;   NUMBUF.
;   In:   HL -> BCD
;   Out:  NUMBUF
;   Uses: AF, B, DE, HL
; ---------------------------------------------------------------------------
BCDSTR: LD DE,NUMBUF
        LD B,3
BS1:    LD A,(HL)
        RRCA
        RRCA
        RRCA
        RRCA
        AND 15
        ADD A,'0'
        LD (DE),A
        INC DE
        LD A,(HL)
        AND 15
        ADD A,'0'
        LD (DE),A
        INC DE
        INC HL
        DJNZ BS1
        XOR A
        LD (DE),A
        RET

; ===========================================================================
;  HUD
; ===========================================================================

; ---------------------------------------------------------------------------
; DRAWHUD - Redraw the score line (rows 0-9) as flagged by HUDDIRTY:
;   bit 0 = score and enemies-left numbers only, bit 1 = everything
;   (score, ZAP n, LEVEL nn or DEMO, LEFT nn, spare lives as small
;   claws). Drawn in OR mode; leaves XOR mode set.
;   Uses: all
; ---------------------------------------------------------------------------
DRAWHUD:
        LD A,(HUDDIRTY)
        LD B,A
        XOR A
        LD (HUDDIRTY),A
        CALL SETOR
        LD HL,$0101
        LD (TSX),HL
        BIT 1,B
        JR NZ,HUDFULL
        LD C,0                  ; score and enemies-left areas only
        LD B,5
        CALL HUDCLR
        LD C,21
        LD B,3
        CALL HUDCLR
        CALL HUDSC
        CALL HUDLEFT
        JP SETXOR
HUDFULL:
        LD HL,HSCR
        LD DE,HSCR+1
        LD BC,32*10-1
        LD (HL),0
        LDIR
        CALL HUDSC
        LD HL,$0130             ; x=48
        LD (TX),HL
        LD HL,S_ZAP
        CALL PRINT
        LD A,(ZAPS)
        ADD A,'0'
        CALL PCHAR
        LD HL,$0154             ; x=84
        LD (TX),HL
        LD HL,S_DEMO
        LD A,(DEMO)
        OR A
        JR NZ,HUF1
        LD HL,S_LEVEL
        CALL PRINT
        LD A,(LEVEL)
        INC A
        CALL PRDEC2
        JR HUF2
HUF1:   CALL PRINT
HUF2:   LD HL,$018A             ; x=138
        LD (TX),HL
        LD HL,S_LEFT
        CALL PRINT
        CALL HUDLEFT
        ; spare lives as little claws (top right)
        LD A,(LIVES)
        DEC A
        JR Z,HU9
        CP 5
        JR C,HU1
        LD A,5
HU1:    LD B,A
        LD A,246
HU2:    PUSH BC
        PUSH AF
        LD (LX0),A
        ADD A,4
        LD (LX1),A
        LD A,1
        LD (LY0),A
        LD A,7
        LD (LY1),A
        CALL LINE
        POP AF
        PUSH AF
        ADD A,4
        LD (LX0),A
        ADD A,4
        LD (LX1),A
        LD A,7
        LD (LY0),A
        LD A,1
        LD (LY1),A
        CALL LINE
        POP AF
        SUB 12
        POP BC
        DJNZ HU2
HU9:    JP SETXOR

; ---------------------------------------------------------------------------
; HUDCLR - Clear B bytes starting at column C on HUD rows 0-7.
;   In:   B = width in bytes, C = first column
;   Uses: AF, BC, DE, HL
; ---------------------------------------------------------------------------
HUDCLR: LD HL,HSCR
        LD E,C
        LD D,0
        ADD HL,DE
        LD C,8
HC1:    PUSH HL
        PUSH BC
HC2:    LD (HL),0
        INC HL
        DJNZ HC2
        POP BC
        POP HL
        LD DE,32
        ADD HL,DE
        DEC C
        JR NZ,HC1
        RET

; ---------------------------------------------------------------------------
; HUDSC - Print the score at the left of the HUD.
;   Uses: all
; ---------------------------------------------------------------------------
HUDSC:  LD HL,$0104
        LD (TX),HL
        LD HL,SCORE
        CALL BCDSTR
        LD HL,NUMBUF
        JP PRINT

; ---------------------------------------------------------------------------
; HUDLEFT - Print how many enemies are still to beat on this web: those still
;   to come (SPAWNLEFT) plus those on the web, not counting bullets.
;   Uses: all
; ---------------------------------------------------------------------------
HUDLEFT:
        LD HL,$01A8             ; x=168
        LD (TX),HL
        LD HL,ENEMY
        LD B,MAXE
        LD A,(SPAWNLEFT)
        LD C,A
HL1:    LD A,(HL)
        OR A
        JR Z,HL2
        CP 3
        JR Z,HL2
        INC C
HL2:    LD DE,ESIZE
        ADD HL,DE
        DJNZ HL1
        LD A,C
        CP 99
        JR C,HL3
        LD A,99
HL3:    JP PRDEC2

; ---------------------------------------------------------------------------
; ADDSC - Add a BCD amount to SCORE and flag the score for redrawing.
;   In:   DE = BCD amount (e.g. $0150)
;   Uses: AF, HL
; ---------------------------------------------------------------------------
ADDSC:  LD HL,SCORE+2
        LD A,(HL)
        ADD A,E
        DAA
        LD (HL),A
        DEC HL
        LD A,(HL)
        ADC A,D
        DAA
        LD (HL),A
        DEC HL
        LD A,(HL)
        ADC A,0
        DAA
        LD (HL),A
        LD HL,HUDDIRTY
        SET 0,(HL)
        RET

; ---------------------------------------------------------------------------
; BONUSCHK - Extra life every 20,000 points (NEXTBON holds the next threshold
;   in BCD ten-thousands); at most 9 lives.
;   Uses: AF, B
; ---------------------------------------------------------------------------
BONUSCHK:
        LD A,(NEXTBON)
        LD B,A
        LD A,(SCORE)
        CP B
        RET C
        LD A,B
        ADD A,2
        DAA
        LD (NEXTBON),A
        LD A,(LIVES)
        CP 9
        JR NC,BC1
        INC A
        LD (LIVES),A
BC1:    LD A,3
        LD (HUDDIRTY),A
        LD A,FX_LIFE
        JP SFX

; ===========================================================================
;  INPUT
; ===========================================================================

; ---------------------------------------------------------------------------
; GETKEYS - Read the game keys from LAST_K (scanned by the ROM every frame).
;   Keys are read by keyboard column: fire = column of SPACE/ENTER/0,
;   left = column of Z/O, right = column of X/8. The 5 key also means
;   left (cursor keys and joysticks). SHIFT means zapper only when
;   pressed on its own (SHIFT+5/8 are cursor keys).
;   Out:  A: bit 0 fire, 1 left, 2 right, 3 zapper
;   Uses: AF, BC, HL
; ---------------------------------------------------------------------------
GETKEYS:
        LD HL,(LAST_K)
        LD A,H
        CPL
        LD C,A                  ; pressed = 1: bit 0 SHIFT, bits 1-5 columns
        RRCA
        AND 7                   ; fire, left, right by column
        LD B,A
        LD A,C
        AND $3F
        CP 1                    ; SHIFT on its own = zapper (SHIFT+5/8 are the
        JR NZ,GK1               ; cursor keys, e.g. PC arrows in EightyOne)
        SET 3,B
GK1:    LD A,L
        AND 8                   ; a key in the 1-5 row?
        JR NZ,GK2
        BIT 5,C                 ; ...in the column of 5
        JR Z,GK2
        SET 1,B                 ; 5 = left (cursor keys and joysticks)
GK2:    LD A,B
        RET

; ---------------------------------------------------------------------------
; READKEYS - Keys for this update: the player's (GETKEYS) or, in the demo, the
;   demo's own: fire always, and every other update a tap towards
;   the enemy nearest the rim.
;   Out:  A as GETKEYS
;   Uses: all
; ---------------------------------------------------------------------------
READKEYS:
        LD A,(DEMO)
        OR A
        JP Z,GETKEYS
        LD HL,DEMOTAP
        INC (HL)
        BIT 0,(HL)
        LD A,1
        RET Z                   ; every other update: fire only (a "tap")
        CALL TARGET
        CP $FF
        LD A,1
        RET Z
        LD A,D
        CALL TOWARD             ; C = enemy's way to the player
        LD A,C
        OR A
        LD A,1
        RET Z
        LD A,C
        CP 1
        LD A,3                  ; player moves the other way: left
        RET Z
        LD A,5                  ; right
        RET

; ---------------------------------------------------------------------------
; TARGET - Find the enemy nearest the rim (lowest depth), ignoring bullets.
;   Out:  A = D = its lane ($FF if none), (TGTPTR) -> its record
;   Uses: AF, BC, DE, HL
; ---------------------------------------------------------------------------
TARGET: LD HL,ENEMY
        LD B,MAXE
        LD C,$FF
        LD D,$FF
TG1:    LD A,(HL)
        OR A
        JR Z,TG2
        CP 3
        JR Z,TG2
        INC HL
        LD E,(HL)
        INC HL
        INC HL
        LD A,(HL)
        DEC HL
        DEC HL
        DEC HL
        CP C
        JR NC,TG2
        LD C,A
        LD D,E
        LD (TGTPTR),HL
TG2:    PUSH DE
        LD DE,ESIZE
        ADD HL,DE
        POP DE
        DJNZ TG1
        LD A,D
        RET

; ---------------------------------------------------------------------------
; INPUT - Handle this update's keys: zapper on a new press, movement
;   (MOVECLAW), and fire (one shot at a time into a free slot, with a
;   2-update cool-down).
;   Uses: all
; ---------------------------------------------------------------------------
INPUT:  CALL READKEYS
        LD (KEYS),A
        AND 8                   ; zapper, on a new press only
        LD HL,PREVZAP
        LD C,(HL)
        LD (HL),A
        JR Z,IZ0
        LD A,C
        OR A
        CALL Z,ZAPPER
IZ0:    CALL MOVECLAW
        JR IN3

; ---------------------------------------------------------------------------
; MOVECLAW - Move the claw left/right: a new press moves one lane at once; a
;   held key repeats after RDELAY frames and then every RRATE frames
;   (timed by FRAMES, so independent of the game speed).
;   In:   (KEYS)
;   Uses: AF, BC, HL
; ---------------------------------------------------------------------------
MOVECLAW:
        LD A,(KEYS)
        AND 6
        LD B,A
        LD A,(PREVDIR)
        CP B
        LD A,B
        LD (PREVDIR),A
        JR Z,IN0
        ; new press (or change of direction): move one lane now
        OR A
        RET Z
        LD A,(RDELAY)
        LD C,A
        JR INMV
IN0:    OR A
        RET Z                   ; nothing held
        ; key held: auto-repeat when FRAMES reaches REPF
        LD A,(FRAMES)
        LD HL,REPF
        SUB (HL)
        JR Z,IN1
        BIT 7,A
        RET Z
IN1:    LD A,(RRATE)
        LD C,A
INMV:   LD A,(FRAMES)
        SUB C
        LD (REPF),A
        LD C,$FF
        LD A,(KEYS)
        AND 2
        JR NZ,IN2a
        LD C,1
IN2a:   LD A,(PLANE)
        CALL NEXTLANE
        LD (PLANE),A
        RET
IN3:    LD A,(FIRECOOL)
        OR A
        JR Z,IN4
        DEC A
        LD (FIRECOOL),A
        RET
IN4:    LD A,(KEYS)
        AND 1
        RET Z
        LD HL,SHOTS
        LD B,MAXS
        LD DE,SSIZE
IN5:    LD A,(HL)
        OR A
        JR Z,IN6
        ADD HL,DE
        DJNZ IN5
        RET
IN6:    LD (HL),1
        INC HL
        LD A,(PLANE)
        LD (HL),A
        INC HL
        LD (HL),0
        LD A,2
        LD (FIRECOOL),A
        LD A,FX_FIRE
        JP SFX

; ---------------------------------------------------------------------------
; NEXTLANE - The lane next to A in direction C. Closed webs wrap round; open
;   webs stop at the ends (A is returned unchanged).
;   In:   A = lane, C = +1 or $FF
;   Out:  A = new lane
;   Uses: AF
; ---------------------------------------------------------------------------
NEXTLANE:
        PUSH BC
        LD B,A
        ADD A,C
        LD C,A
        LD A,(CLOSED)
        OR A
        LD A,C
        JR Z,NL1
        AND 15
        POP BC
        RET
NL1:    CP 16
        JR C,NL2
        LD A,B
NL2:    POP BC
        RET

; ---------------------------------------------------------------------------
; TOWARD - Direction from lane A towards the claw: the shorter way round on
;   closed webs.
;   In:   A = lane
;   Out:  C = +1, $FF, or 0 if same lane
;   Uses: AF, BC
; ---------------------------------------------------------------------------
TOWARD: LD B,A
        LD A,(PLANE)
        SUB B
        LD C,0
        RET Z
        LD B,A
        LD A,(CLOSED)
        OR A
        LD A,B
        LD C,1
        JR Z,TW_O
        AND 15
        CP 8
        RET C
        LD C,$FF
        RET
TW_O:   BIT 7,A
        RET Z
        LD C,$FF
        RET

; ===========================================================================
;  OBJECTS
; ===========================================================================

; ---------------------------------------------------------------------------
; FOREACH - Call a routine for each record of a table. Each record is copied
;   to CBUF, processed there (CE_* / CS_* names) and copied back.
;   Records that are empty and not on screen are skipped. Record size
;   ESIZE means enemies (drawn type at +5), otherwise shots (drawn
;   depth at +3).
;   In:   HL = table, B = count, C = record size, DE = routine
;   Uses: all
; ---------------------------------------------------------------------------
FOREACH:
        LD (FECALL+1),DE
        LD A,C
        LD (FESIZE),A
        LD DE,$0005             ; enemies: drawn type at +5, 0 = none
        CP ESIZE
        JR Z,FE0
        LD DE,$FF03             ; shots: drawn depth at +3, $FF = none
FE0:    LD (FEOFF),DE
FE1:    PUSH BC
        PUSH HL
        LD A,(HL)
        OR A
        JR NZ,FEDO
        LD A,(FEOFF)
        LD E,A
        LD D,0
        ADD HL,DE
        LD A,(FENONE)
        CP (HL)
        POP HL
        PUSH HL
        JR Z,FESKIP
FEDO:   LD DE,CBUF
        LD B,0
        LD A,(FESIZE)
        LD C,A
        LDIR
FECALL: CALL 0
        POP DE
        PUSH DE
        LD HL,CBUF
        LD B,0
        LD A,(FESIZE)
        LD C,A
        LDIR
FESKIP: POP HL
        LD A,(FESIZE)
        LD C,A
        LD B,0
        ADD HL,BC
        POP BC
        DJNZ FE1
        RET

; ---------------------------------------------------------------------------
; UDS1 - Per-shot routine for FOREACH: move the shot (UPDS1), then redraw it
;   (DRAWS1). UDE1 does the same for an enemy (UPDE1, DRAWE1).
;   Uses: all
; ---------------------------------------------------------------------------
UDS1:   CALL UPDS1
        JP DRAWS1
UDE1:   CALL UPDE1
        JP DRAWE1

; ---------------------------------------------------------------------------
; UPDS1 - Move a player shot 20 depth units down the web; it disappears past
;   the far end.
;   Uses: AF
; ---------------------------------------------------------------------------
UPDS1:  LD A,(CS_ACT)
        OR A
        RET Z
        LD A,(CS_Z)
        ADD A,20
        JR NC,US1
        XOR A
        LD (CS_ACT),A
        RET
US1:    LD (CS_Z),A
        RET

; ---------------------------------------------------------------------------
; DRAWS1 - Redraw a shot if its depth step changed: erase the old dot, draw
;   the new one (SHOTPLOT).
;   Uses: all
; ---------------------------------------------------------------------------
DRAWS1: LD B,$FF
        LD A,(CS_ACT)
        OR A
        JR Z,DS1
        LD A,(CS_Z)
        RRCA
        RRCA
        RRCA
        AND 31
        LD B,A
DS1:    LD A,(CS_DD)
        CP B
        RET Z
        PUSH BC
        CP $FF
        JR Z,DS2
        LD B,A
        LD A,(CS_DLANE)
        CALL SHOTPLOT
DS2:    POP BC
        LD A,B
        LD (CS_DD),A
        CP $FF
        RET Z
        LD A,(CS_LANE)
        LD (CS_DLANE),A

; ---------------------------------------------------------------------------
; SHOTPLOT - XOR a 2x2 dot at the centre of a lane at a depth.
;   In:   A = lane, B = depth
;   Uses: all
; ---------------------------------------------------------------------------
SHOTPLOT:
        LD E,A
        LD D,B
        CALL PTADDR
        CALL MIDPT
        LD D,B                  ; x
        LD E,C                  ; y
        LD A,E
        CP SCRH-1
        RET NC
        CALL PIXADDR
        LD A,C
        SRL A
        OR C
        LD C,A
        LD A,(HL)
        XOR C
        LD (HL),A
        LD DE,32
        ADD HL,DE
        LD A,(HL)
        XOR C
        LD (HL),A
        RET

; ---------------------------------------------------------------------------
; UPDE1 - Per-enemy update: dispatch on type (1 bowtie, 2 carrier, 3 bullet,
;   4 driller, 5 roller, 6 sparker).
;   Uses: all
; ---------------------------------------------------------------------------
UPDE1:  LD A,(CE_TYPE)
        DEC A
        JP Z,UEFLIP             ; 1 bowtie
        DEC A
        JP Z,UETANK             ; 2 carrier
        DEC A
        JP Z,UEBUL              ; 3 bullet
        DEC A
        JP Z,UEDRILL            ; 4 driller
        DEC A
        JP Z,UEROLL             ; 5 roller
        DEC A
        JP Z,UESPARK            ; 6 sparker
        RET

; ---------------------------------------------------------------------------
; UEFLIP - Bowtie: climbs at ESPEED; every FLIPINT(+random) updates flips into
;   a random neighbouring lane; fires bullets now and then
;   (FIREPROB). On the rim it crawls towards the claw one lane each
;   CRAWLINT updates, and grabs the claw (PDEAD) if it is still in the
;   claw's lane when its timer runs out.
;   Uses: all
; ---------------------------------------------------------------------------
UEFLIP: CALL FLIPSTEP
        LD A,(CE_Z)
        OR A
        JR Z,UFRIM
        LD HL,(ESPEED)
        CALL MOVEZ
        LD A,(CE_Z)
        OR A
        JR NZ,UF0
        LD A,(CRAWLINT)         ; just reached the rim
        LD (CE_TIM),A
        RET
UF0:    LD HL,CE_TIM
        DEC (HL)
        JR NZ,UF2
        CALL RND
        AND 15
        LD B,A
        LD A,(FLIPINT)
        ADD A,B
        LD (CE_TIM),A
        CALL RND
        LD C,1
        RLCA
        JR C,UF1
        LD C,$FF
UF1:    CALL STARTFLIP
UF2:    LD A,(CE_Z)
        CP 48
        RET C
        CALL RND
        LD HL,FIREPROB
        CP (HL)
        RET NC
        LD A,(CE_Z)
        LD (SPZ),A
        LD A,(CE_LANE)
        LD B,3
        JP SPAWNE
UFRIM:  LD HL,CE_TIM
        DEC (HL)
        RET NZ
        LD A,(CRAWLINT)
        LD (HL),A
        LD A,(CE_LANE)
        LD HL,PLANE
        CP (HL)
        JR Z,UFGRAB             ; sat in your lane for a whole step: grabbed
        CALL TOWARD
        LD A,C
        OR A
        RET Z
        JP STARTFLIP
UFGRAB: LD A,1
        LD (PDEAD),A
        RET

; ---------------------------------------------------------------------------
; FLIPSTEP - Advance a bowtie flip: phases 1 and 2 are drawn, then the lane
;   changes and the flip ends.
;   Uses: AF, BC
; ---------------------------------------------------------------------------
FLIPSTEP:
        LD A,(CE_FLIP)
        OR A
        RET Z
        INC A
        LD B,A
        AND 3
        CP 3
        LD A,B
        JR Z,FS1
        LD (CE_FLIP),A
        RET
FS1:    LD C,1
        BIT 7,A
        JR Z,FS2
        LD C,$FF
FS2:    LD A,(CE_LANE)
        CALL NEXTLANE
        LD (CE_LANE),A
        XOR A
        LD (CE_FLIP),A
        RET

; ---------------------------------------------------------------------------
; STARTFLIP - Start a flip in direction C unless already flipping or at the
;   end of an open web. CE_FLIP = 1, plus bit 7 for leftwards.
;   In:   C = +1 or $FF
;   Uses: AF, B
; ---------------------------------------------------------------------------
STARTFLIP:
        LD A,(CE_FLIP)
        OR A
        RET NZ
        LD A,(CE_LANE)
        LD B,A
        CALL NEXTLANE
        CP B
        RET Z
        LD A,C
        AND $80
        OR 1
        LD (CE_FLIP),A
        RET

; ---------------------------------------------------------------------------
; UETANK - Carrier: climbs at half speed; at the rim it becomes a bowtie and
;   releases a second one in the other neighbouring lane.
;   Uses: all
; ---------------------------------------------------------------------------
UETANK: LD HL,(ESPEED)
        SRL H
        RR L
        CALL MOVEZ
        LD A,(CE_Z)
        OR A
        RET NZ
        LD A,1
        LD (CE_TYPE),A
        LD A,(CRAWLINT)
        LD (CE_TIM),A
        XOR A
        LD (SPZ),A
        LD A,(CE_LANE)
        PUSH AF
        LD C,$FF
        CALL NEXTLANE
        LD (CE_LANE),A
        POP AF
        LD C,1
        CALL NEXTLANE
        LD B,1
        JP SPAWNE

; ---------------------------------------------------------------------------
; UEBUL - Bullet: climbs at BULSPD; at the rim it hits the claw if in its
;   lane, then disappears.
;   Uses: all
; ---------------------------------------------------------------------------
UEBUL:  LD HL,(BULSPD)
        CALL MOVEZ
        LD A,(CE_Z)
        OR A
        RET NZ
        XOR A
        LD (CE_TYPE),A
        LD A,(CE_LANE)
        LD HL,PLANE
        CP (HL)
        RET NZ
        LD A,1
        LD (PDEAD),A
        RET

; ---------------------------------------------------------------------------
; UEDRILL - Driller: climbs to the depth in its timer, lowering SPINE[lane] to
;   its depth as it goes, then backs down the web and leaves.
;   Uses: all
; ---------------------------------------------------------------------------
UEDRILL:
        LD A,(CE_FLIP)
        OR A
        JR NZ,UD2
        LD HL,(ESPEED)
        CALL MOVEZ
        LD A,(CE_LANE)
        LD E,A
        LD D,0
        LD HL,SPINE
        ADD HL,DE
        LD A,(CE_Z)
        CP (HL)
        JR NC,UD1
        LD (HL),A               ; the spine reaches up to here
UD1:    LD HL,CE_TIM
        CP (HL)
        RET NC
        LD A,1
        LD (CE_FLIP),A
        RET
UD2:    LD HL,(CE_ZF)
        LD DE,(ESPEED)
        ADD HL,DE
        LD (CE_ZF),HL
        LD A,H
        CP 250
        RET C
        XOR A
        LD (CE_TYPE),A          ; gone back down
        LD HL,HUDDIRTY
        SET 0,(HL)
        RET

; ---------------------------------------------------------------------------
; UEROLL - Roller: climbs at 1.25x speed and moves one lane every 5 updates in
;   its direction (CE_FLIP), bouncing at the ends of open webs. On the
;   rim it keeps rolling and grabs the claw like a bowtie.
;   Uses: all
; ---------------------------------------------------------------------------
UEROLL: LD A,(CE_Z)
        OR A
        JR Z,UR2
        LD HL,(ESPEED)
        LD D,H
        LD E,L
        SRL D
        RR E
        SRL D
        RR E
        ADD HL,DE
        CALL MOVEZ
UR2:    LD HL,CE_TIM
        DEC (HL)
        RET NZ
        LD A,(CE_Z)
        OR A
        LD A,5
        JR NZ,UR3
        LD A,(CRAWLINT)
UR3:    LD (HL),A
        LD A,(CE_Z)
        OR A
        JR NZ,UR4
        LD A,(CE_LANE)
        LD HL,PLANE
        CP (HL)
        JP Z,UFGRAB
UR4:    LD A,(CE_FLIP)
        LD C,A
        LD A,(CE_LANE)
        LD B,A
        CALL NEXTLANE
        CP B
        JR NZ,UR5
        LD A,C                  ; end of an open web: roll back
        NEG
        LD (CE_FLIP),A
        RET
UR5:    LD (CE_LANE),A
        RET

; ---------------------------------------------------------------------------
; UESPARK - Sparker: climbs to depth 36 and parks. Then alternates 36 quiet
;   updates and 11 sparking updates; after the first 3 sparking
;   updates (a warning), the claw dies if it is in that lane.
;   Uses: all
; ---------------------------------------------------------------------------
UESPARK:
        LD A,(CE_Z)
        CP 37
        JR C,UK1
        LD HL,(ESPEED)
        CALL MOVEZ
        LD A,(CE_Z)
        CP 36
        RET NC
        LD A,36
        LD (CE_Z),A
        LD A,40
        LD (CE_TIM),A
        RET
UK1:    LD HL,CE_TIM
        DEC (HL)
        JR NZ,UK2
        LD A,(CE_FLIP)
        XOR 1
        LD (CE_FLIP),A
        LD (HL),36              ; quiet
        JR Z,UK2
        LD (HL),11              ; sparking
UK2:    LD A,(CE_FLIP)
        OR A
        RET Z
        LD A,(CE_TIM)
        CP 8                    ; first few updates of a spark are a warning
        RET NC
        LD A,(CE_LANE)
        LD HL,PLANE
        CP (HL)
        RET NZ
        LD A,1
        LD (PDEAD),A
        RET

; ---------------------------------------------------------------------------
; MOVEZ - Move the current enemy up the web: depth (8.8) -= HL, stopping at 0.
;   In:   HL = speed (8.8)
;   Uses: AF, DE, HL
; ---------------------------------------------------------------------------
MOVEZ:  EX DE,HL
        LD HL,(CE_ZF)
        OR A
        SBC HL,DE
        JR NC,MZ1
        LD HL,0
MZ1:    LD (CE_ZF),HL
        RET

; ---------------------------------------------------------------------------
; SPAWNE - Put a new enemy into the first free slot of the enemy table:
;   type, lane, depth (SPZ), timer FLIPINT, no flip.
;   In:   B = type, A = lane, (SPZ) = depth
;   Out:  carry = table full, else HL -> the new record
;   Uses: AF, C, DE, HL
; ---------------------------------------------------------------------------
SPAWNE: LD C,A
        LD HL,ENEMY
        LD DE,ESIZE
        LD A,MAXE
SE1:    PUSH AF
        LD A,(HL)
        OR A
        JR Z,SE2
        POP AF
        ADD HL,DE
        DEC A
        JR NZ,SE1
        SCF
        RET
SE2:    POP AF
        PUSH HL
        LD (HL),B
        INC HL
        LD (HL),C
        INC HL
        LD (HL),0
        INC HL
        LD A,(SPZ)
        LD (HL),A
        INC HL
        LD A,(FLIPINT)
        LD (HL),A
        LD DE,4
        ADD HL,DE
        LD (HL),0               ; no flip / state
        POP HL
        OR A
        RET

; ---------------------------------------------------------------------------
; SPAWN - The wave: every SPAWNINT(+random) updates, while enemies remain to
;   come, add one at the far end of a random lane. The type comes from
;   the level's chances (TANKPROB, DRILLPROB, ROLLPROB, SPARKPROB;
;   otherwise a bowtie). Drillers get a random depth to climb to,
;   rollers a random direction.
;   Uses: all
; ---------------------------------------------------------------------------
SPAWN:  LD A,(SPAWNLEFT)
        OR A
        RET Z
        LD HL,SPAWNTIM
        DEC (HL)
        RET NZ
        CALL RND
        AND 15
        LD B,A
        LD A,(SPAWNINT)
        ADD A,B
        LD (SPAWNTIM),A
        LD A,255
        LD (SPZ),A
        CALL RND
        LD HL,TANKPROB
        LD B,2
        SUB (HL)
        JR C,SPW1
        INC HL
        LD B,4
        SUB (HL)
        JR C,SPW1
        INC HL
        LD B,5
        SUB (HL)
        JR C,SPW1
        INC HL
        LD B,6
        SUB (HL)
        JR C,SPW1
        LD B,1
SPW1:   CALL RND
        AND 15
        IFDEF TESTLANE
        LD A,(PLANE)
        ENDIF
        PUSH BC
        CALL SPAWNE
        POP BC
        RET C
        LD A,B
        CP 4
        JR NZ,SPW2
        LD DE,4                 ; driller: depth it climbs to (48-175)
        ADD HL,DE
        CALL RND
        AND 127
        ADD A,48
        LD (HL),A
        JR SPW3
SPW2:   CP 5
        JR NZ,SPW3
        LD DE,8                 ; roller: direction it rolls
        ADD HL,DE
        LD (HL),1
        CALL RND
        RLCA
        JR NC,SPW3
        LD (HL),$FF
SPW3:   LD HL,SPAWNLEFT
        DEC (HL)
        RET

; ---------------------------------------------------------------------------
; DRAWE1 - Redraw an enemy if its look changed. The look is the type (7 for a
;   sparking sparker), flip phase, lane and depth step; the drawn look
;   is stored in the record so it can be erased exactly. Marks the
;   colours for repainting. Falls into DRAWENT to draw.
;   Uses: all
; ---------------------------------------------------------------------------
DRAWE1: LD A,(CE_TYPE)
        LD C,A
        LD E,0
        LD B,$FF
        OR A
        JR Z,DE2
        CP 1
        JR NZ,DEa
        LD A,(CE_FLIP)
        LD E,A
DEa:    LD A,C
        CP 6
        JR NZ,DEb
        LD A,(CE_FLIP)
        ADD A,C
        LD C,A
DEb:    LD A,(CE_Z)
        RRCA
        RRCA
        RRCA
        AND 31
        CP 30
        JR C,DE1
        LD A,29
DE1:    LD B,A
DE2:    LD A,(CE_DTYPE)
        CP C
        JR NZ,DECHG
        OR A
        RET Z
        LD A,(CE_DFLIP)
        CP E
        JR NZ,DECHG
        LD A,(CE_DLANE)
        LD HL,CE_LANE
        CP (HL)
        JR NZ,DECHG
        LD A,(CE_DD)
        CP B
        RET Z
DECHG:  LD A,1
        LD (COLDIRTY),A
        PUSH BC
        PUSH DE
        LD A,(CE_DTYPE)
        OR A
        JR Z,DE3
        LD C,A
        LD A,(CE_DFLIP)
        LD E,A
        LD A,(CE_DD)
        LD B,A
        LD A,(CE_DLANE)
        CALL DRAWENT            ; erase the old image
DE3:    POP DE
        POP BC
        LD A,C
        LD (CE_DTYPE),A
        OR A
        RET Z
        LD A,E
        LD (CE_DFLIP),A
        LD A,B
        LD (CE_DD),A
        LD A,(CE_LANE)
        LD (CE_DLANE),A
        ; fall through to draw the new one

; ---------------------------------------------------------------------------
; DRAWENT - Draw (XOR) an enemy look. Bowties mid-flip use SC_FLIPR/SC_FLIPL,
;   the second phase in the neighbouring lane; a sparking sparker
;   also gets the lightning script (SC_SPARK) down to the rim; other
;   types use SCRTAB.
;   In:   A = lane, B = depth, C = look type 1-7, E = flip phase
;   Uses: all
; ---------------------------------------------------------------------------
DRAWENT:
        LD (DLN),A
        LD A,C
        CP 7
        JR NZ,DN1
        PUSH BC                 ; sparking: lightning down to the rim
        PUSH DE
        LD A,(DLN)
        LD B,0
        LD HL,SC_SPARK
        CALL DRAWOBJ
        POP DE
        POP BC
        LD C,6
DN1:    LD A,C
        CP 1
        JR NZ,DN3
        LD A,E
        OR A
        JR Z,DN3
        ; bowtie mid-flip: narrow towards the shared edge, then open out
        ; on the far side of it in the next lane
        LD HL,SC_FLIPR
        BIT 7,E
        JR Z,DN2
        LD HL,SC_FLIPL
DN2:    LD A,E
        AND 3
        CP 2
        LD A,(DLN)
        JP NZ,DRAWOBJ
        LD HL,SC_FLIPL
        LD C,1
        BIT 7,E
        JR Z,DN2a
        LD HL,SC_FLIPR
        LD C,$FF
DN2a:   CALL NEXTLANE
        JP DRAWOBJ
DN3:    LD A,C
        DEC A
        ADD A,A
        LD E,A
        LD D,0
        LD HL,SCRTAB
        ADD HL,DE
        LD E,(HL)
        INC HL
        LD D,(HL)
        EX DE,HL
        LD A,(DLN)
        JP DRAWOBJ

; ---------------------------------------------------------------------------
; DRAWCLAW - Move the claw: when PLANE differs from the drawn lane PDLANE,
;   erase the old claw and draw the new one (SC_CLAW at depth 0).
;   Uses: all
; ---------------------------------------------------------------------------
DRAWCLAW:
        LD A,(PDLANE)
        LD HL,PLANE
        CP (HL)
        RET Z
        CP $FF
        JR Z,DC1
        LD B,0
        LD HL,SC_CLAW
        CALL DRAWOBJ
DC1:    LD A,1
        LD (COLDIRTY),A
        LD A,(PLANE)
        LD (PDLANE),A
        LD B,0
        LD HL,SC_CLAW
        JP DRAWOBJ

; ---------------------------------------------------------------------------
; COLLIDE - Player shots against enemies, then spines. A shot hits an enemy in
;   its lane whose depth is between (shot - 20) and (shot + 4); it
;   hits a spine when it reaches the spine's top, shortening it by
;   24 (10 points).
;   Uses: all
; ---------------------------------------------------------------------------
COLLIDE:
        LD HL,SHOTS
        LD (COP),HL
        LD A,MAXS
        LD (COCNT),A
CL1:    LD HL,(COP)
        LD A,(HL)
        OR A
        JR Z,CLNEXT
        INC HL
        LD A,(HL)
        LD (CLANE),A
        INC HL
        LD A,(HL)
        LD C,A
        SUB 20
        JR NC,CL2
        XOR A
CL2:    LD (CLO),A
        LD A,C
        ADD A,4
        JR NC,CL3
        LD A,255
CL3:    LD (CHI),A
        LD HL,ENEMY
        LD B,MAXE
CL4:    LD A,(HL)
        OR A
        JR Z,CL8
        INC HL
        LD A,(CLANE)
        CP (HL)
        DEC HL
        JR NZ,CL8
        INC HL
        INC HL
        INC HL
        LD E,(HL)               ; enemy depth
        DEC HL
        DEC HL
        DEC HL
        LD A,(CLO)
        LD D,A
        LD A,E
        CP D
        JR C,CL8
        LD A,(CHI)
        CP E
        JR C,CL8
        CALL HITENEMY
        JR CLHIT
CL8:    LD DE,ESIZE
        ADD HL,DE
        DJNZ CL4
        ; no enemy hit: does it hit a spine in its lane?
        LD A,(CLANE)
        LD E,A
        LD D,0
        LD HL,SPINE
        ADD HL,DE
        LD A,(HL)
        INC A
        JR Z,CLNEXT
        LD A,(CHI)
        CP (HL)
        JR C,CLNEXT
        LD A,(HL)
        ADD A,24                ; each hit shortens it
        JR C,CLS1
        CP 248
        JR C,CLS2
CLS1:   LD A,255
CLS2:   LD (HL),A
        LD DE,$0010
        CALL ADDSC
CLHIT:  LD HL,(COP)             ; the shot is used up
        LD (HL),0
        LD A,FX_HIT
        CALL SFX
CLNEXT: LD HL,(COP)
        LD DE,SSIZE
        ADD HL,DE
        LD (COP),HL
        LD HL,COCNT
        DEC (HL)
        JP NZ,CL1
        RET

; ---------------------------------------------------------------------------
; HITENEMY - An enemy was shot: carriers split into two bowties (100 points);
;   anything else is removed and scored (SCORETYPE).
;   In:   HL -> enemy record
;   Uses: all
; ---------------------------------------------------------------------------
HITENEMY:
        LD A,(HL)
        CP 2
        JR Z,HTANK
        LD (HL),0
        JP SCORETYPE
HTANK:  LD (HL),1               ; carrier becomes a bowtie...
        INC HL
        LD A,(HL)
        PUSH AF
        LD C,$FF
        CALL NEXTLANE
        LD (HL),A
        INC HL
        INC HL
        LD A,(HL)
        LD (SPZ),A
        POP AF
        LD C,1                  ; ...and releases a second one
        CALL NEXTLANE
        LD B,1
        CALL SPAWNE
        LD DE,$0100
        JP ADDSC

; ---------------------------------------------------------------------------
; SCORETYPE - Add the score for enemy type A from SCORETAB.
;   In:   A = type
;   Uses: all
; ---------------------------------------------------------------------------
SCORETYPE:
        DEC A
        ADD A,A
        LD E,A
        LD D,0
        LD HL,SCORETAB
        ADD HL,DE
        LD E,(HL)
        INC HL
        LD D,(HL)
        LD A,D
        OR E
        RET Z
        JP ADDSC

; ---------------------------------------------------------------------------
; ZAPPER - SHIFT: the first use on a web destroys every enemy, the second the
;   one nearest the rim; both flash the picture. Uses up ZAPS.
;   Uses: all
; ---------------------------------------------------------------------------
ZAPPER: LD A,(ZAPS)
        OR A
        RET Z
        DEC A
        LD (ZAPS),A
        LD A,FX_ZAP
        CALL SFX
        LD HL,HUDDIRTY
        SET 1,(HL)
        LD A,(ZAPS)
        OR A
        JR Z,ZP2
        LD HL,ENEMY
        LD B,MAXE
ZP1:    PUSH BC
        PUSH HL
        LD A,(HL)
        OR A
        CALL NZ,ZAPONE
        POP HL
        LD DE,ESIZE
        ADD HL,DE
        POP BC
        DJNZ ZP1
        JR FLASH
ZP2:    CALL TARGET
        CP $FF
        JR Z,FLASH
        LD HL,(TGTPTR)
        CALL ZAPONE

; ---------------------------------------------------------------------------
; FLASH - Flash the picture (inverted for 3 frames). INVERT toggles inverse
;   video on every line buffer NOP.
;   Uses: AF, BC, DE, HL
; ---------------------------------------------------------------------------
FLASH:  CALL INVERT             ; flash the whole picture
        LD B,3
        CALL DELAYF
INVERT: LD HL,LBUFS+2
        LD C,NBANDS
IV1:    LD B,32
IV2:    LD A,(HL)
        XOR $80
        LD (HL),A
        INC HL
        DJNZ IV2
        LD DE,LSTRIDE-32
        ADD HL,DE
        DEC C
        JR NZ,IV1
        RET

; ---------------------------------------------------------------------------
; ZAPONE - Remove one enemy and score it.
;   In:   HL -> enemy record
;   Uses: all
; ---------------------------------------------------------------------------
ZAPONE: LD A,(HL)
        LD (HL),0
        JR SCORETYPE

; ---------------------------------------------------------------------------
; DRAWSPINES - Redraw spines whose length changed (SPINE vs drawn DSPINE).
;   Uses: all
; ---------------------------------------------------------------------------
DRAWSPINES:
        LD B,0
DSP1:   LD HL,SPINE
        LD E,B
        LD D,0
        ADD HL,DE
        LD A,(HL)
        CP 255
        JR Z,DSP2
        RRCA
        RRCA
        RRCA
        AND 31
DSP2:   LD C,A
        LD HL,DSPINE
        ADD HL,DE
        LD A,(HL)
        CP C
        JR Z,DSP9
        LD (HL),C
        PUSH BC
        CP 255
        CALL NZ,SPINELINE       ; erase the old one
        POP BC
        PUSH BC
        LD A,C
        CP 255
        CALL NZ,SPINELINE       ; draw the new one
        POP BC
DSP9:   INC B
        LD A,B
        CP 16
        JR NZ,DSP1
        RET

; ---------------------------------------------------------------------------
; SPINELINE - XOR a spine: the lane centre from depth A to the far end.
;   In:   A = top depth step, B = lane
;   Uses: all
; ---------------------------------------------------------------------------
SPINELINE:
        PUSH BC
        LD D,A
        LD E,B
        LD A,4
        CALL LANEPT
        LD A,B
        LD (LX0),A
        LD A,C
        LD (LY0),A
        POP BC
        PUSH BC
        LD E,B
        LD D,32
        LD A,4
        CALL LANEPT
        LD A,B
        LD (LX1),A
        LD A,C
        LD (LY1),A
        CALL LINE
        POP BC
        RET

; ---------------------------------------------------------------------------
; PAUSE - H: show PAUSED and wait for H again (Q quits to GAMEOVER). Resets
;   the update timer so the game does not jump on.
;   Out:  A = 0
;   Uses: all
; ---------------------------------------------------------------------------
PAUSE:  CALL PAUSETXT
PS1:    CALL KEYCODE            ; wait for H to be let go
        CP K_H
        JR Z,PS1
PS2:    CALL SNDSTEP            ; let any sound fade out
        CALL KEYCODE
        CP K_Q
        JR Z,PSQ
        CP K_H
        JR NZ,PS2
PS3:    CALL KEYCODE
        CP K_H
        JR Z,PS3
        CALL PAUSETXT
        LD A,(FRAMES)
        LD (LASTF),A
        XOR A
        RET
PSQ:    POP HL                  ; drop the return address
        JP GAMEOVER

; ---------------------------------------------------------------------------
; PAUSETXT - Draw or erase (XOR) the PAUSED text.
;   Uses: all
; ---------------------------------------------------------------------------
PAUSETXT:
        LD HL,$0202
        LD (TSX),HL
        LD HL,$5C5C             ; y=92 x=92
        LD (TX),HL
        LD HL,S_PAUSED
        JP PRINT

; ---------------------------------------------------------------------------
; DEMOGO - Start the attract-mode demo: DEMO flag, end time DEMOLEN frames
;   from now, a random web 1-8, one life (the demo never loses it),
;   no extra lives.
;   Uses: all
; ---------------------------------------------------------------------------
DEMOGO: LD A,1
        LD (DEMO),A
        LD HL,(FRAMES)          ; DEMOLEN frames from now
        LD DE,DEMOLEN
        OR A
        SBC HL,DE
        LD (DEMOT),HL
        CALL RND
        AND 7
        LD (LEVEL),A
        LD A,1
        LD (LIVES),A
        LD A,$99
        LD (NEXTBON),A
        XOR A
        LD (SCORE),A
        LD (SCORE+1),A
        LD (SCORE+2),A
        JP NG2

; ---------------------------------------------------------------------------
; ENDDEMO - Leave the demo and return to the title.
;   Uses: all
; ---------------------------------------------------------------------------
ENDDEMO:
        XOR A
        LD (DEMO),A
        JP TITLE


; ===========================================================================
;  OBJECT COLOURS (Chroma81 only)
;  Colour is per 8x8 cell, so each object paints the cells it covers.
;  Boxes painted last time are put back to the web colour first.
; ===========================================================================

; ---------------------------------------------------------------------------
; COLOURS - Chroma81 object colours (nothing in mono). Colour is per 8x8 cell,
;   so each object paints the cells it covers: when something was
;   redrawn (COLDIRTY), on every other update, repaint the boxes
;   painted last time (PAINTL) in the web colour, then paint a box
;   round each drawn enemy (EBOX, colour from ENEMYCOL) and finally the
;   claw (CBOX, yellow) so the claw wins overlaps.
;   Uses: all
; ---------------------------------------------------------------------------
COLOURS:
        LD A,(CHROMA)
        OR A
        RET Z
        LD A,(COLDIRTY)
        OR A
        RET Z
        LD HL,COLTICK           ; repaint on every other update only
        INC (HL)
        BIT 0,(HL)
        RET Z
        XOR A
        LD (COLDIRTY),A
        ; restore last boxes
        LD A,(NPAINT)
        OR A
        JR Z,CS2
        LD B,A
        LD HL,PAINTL
CS1:    PUSH BC
        LD DE,BX0
        LD BC,4
        LDIR
        PUSH HL
        LD A,(TUBECOL)
        CALL FILLBOX
        POP HL
        POP BC
        DJNZ CS1
CS2:    XOR A
        LD (NPAINT),A
        ; enemies
        LD HL,ENEMY+5
        LD B,MAXE
CS3:    PUSH BC
        PUSH HL
        LD A,(HL)               ; drawn type
        OR A
        JR Z,CS4
        LD C,A
        INC HL
        LD E,(HL)               ; drawn lane
        INC HL
        LD D,(HL)               ; drawn depth
        LD A,C
        CP 7
        LD A,D
        JR NZ,CS3a
        LD D,0                  ; sparking: box reaches the rim
CS3a:   ADD A,2
        PUSH BC
        CALL EBOX
        POP BC
        LD B,0
        LD HL,ENEMYCOL-1
        ADD HL,BC
        LD A,(HL)
        CALL PAINTBOX
CS4:    POP HL
        LD DE,ESIZE
        ADD HL,DE
        POP BC
        DJNZ CS3
        ; the claw, last so it wins
        LD A,(PDLANE)
        CP $FF
        RET Z
        LD E,A
        CALL CBOX
        LD A,14                 ; yellow
        JP PAINTBOX

; ---------------------------------------------------------------------------
; EBOX - Pixel box round lane E from depth D to depth A (capped at 31).
;   In:   D = first depth, A = last depth, E = lane
;   Out:  BX0,BY0,BX1,BY1
;   Uses: all
; ---------------------------------------------------------------------------
EBOX:   PUSH AF
        CALL BOXINIT
        POP AF
        CP 32
        JR C,EB1
        LD A,31
EB1:    LD (BTMP),A
        PUSH DE
        CALL PTADDR
        CALL BOX2
        POP DE
        LD A,(BTMP)
        LD D,A
        CALL PTADDR
        JP BOX2

; ---------------------------------------------------------------------------
; CBOX - Pixel box round the claw on lane E: its lane to depth 3, widened by
;   12 pixels each way to take in the parts outside the rim.
;   In:   E = lane
;   Out:  BX0,BY0,BX1,BY1
;   Uses: all
; ---------------------------------------------------------------------------
CBOX:   LD D,0
        LD A,3
        CALL EBOX
        LD HL,BX0
        CALL CB1                ; BX0, BY0 down by 12
        CALL CB1
CB2:    LD A,(HL)               ; BX1, BY1 up by 12
        ADD A,12
        JR NC,CB3
        LD A,255
CB3:    LD (HL),A
        INC HL
        LD A,(HL)
        ADD A,12
        JR NC,CB4
        LD A,255
CB4:    LD (HL),A
        RET
CB1:    LD A,(HL)
        SUB 12
        JR NC,CB5
        XOR A
CB5:    LD (HL),A
        INC HL
        RET

; ---------------------------------------------------------------------------
; BOXINIT - Start an empty box (min 255, max 0).
;   Uses: AF
; ---------------------------------------------------------------------------
BOXINIT:
        LD A,255
        LD (BX0),A
        LD (BY0),A
        XOR A
        LD (BX1),A
        LD (BY1),A
        RET

; ---------------------------------------------------------------------------
; BOX2 - Add the two points at HL and HL+2 to the box. BOXPT adds the point
;   (B,C).
;   In:   HL -> x0,y0,x1,y1  /  B = x, C = y
;   Uses: AF, BC, HL
; ---------------------------------------------------------------------------
BOX2:   LD B,(HL)
        INC HL
        LD C,(HL)
        INC HL
        CALL BOXPT
        LD B,(HL)
        INC HL
        LD C,(HL)
; add point B = x, C = y to the box (in pixels)
BOXPT:  LD A,(BX0)
        CP B
        JR C,BP1
        LD A,B
        LD (BX0),A
BP1:    LD A,(BX1)
        CP B
        JR NC,BP2
        LD A,B
        LD (BX1),A
BP2:    LD A,(BY0)
        CP C
        JR C,BP3
        LD A,C
        LD (BY0),A
BP3:    LD A,(BY1)
        CP C
        RET NC
        LD A,C
        LD (BY1),A
        RET

; ---------------------------------------------------------------------------
; PAINTBOX - Convert the pixel box to cells (never the score band, never past
;   the last band), fill it with colour A and remember it in PAINTL
;   (up to 9 boxes).
;   In:   A = colour
;   Uses: all
; ---------------------------------------------------------------------------
PAINTBOX:
        PUSH AF
        LD HL,BX0
        LD B,4
PB1:    LD A,(HL)
        RRCA
        RRCA
        RRCA
        AND $1F
        LD (HL),A
        INC HL
        DJNZ PB1
        LD A,(BY0)
        OR A
        JR NZ,PB2
        INC A                   ; never paint the score band
        LD (BY0),A
PB2:    LD A,(BY1)
        CP NBANDS
        JR C,PB3
        LD A,NBANDS-1
        LD (BY1),A
PB3:    POP AF
        CALL FILLBOX
        LD A,(NPAINT)
        CP 9
        RET NC
        INC A
        LD (NPAINT),A
        DEC A
        ADD A,A
        ADD A,A
        LD E,A
        LD D,0
        LD HL,PAINTL
        ADD HL,DE
        EX DE,HL
        LD HL,BX0
        LD BC,4
        LDIR
        RET

; ---------------------------------------------------------------------------
; FILLBOX - Fill attribute cells BX0..BX1 x BY0..BY1 with colour A.
;   In:   A = colour
;   Uses: all
; ---------------------------------------------------------------------------
FILLBOX:
        LD (FCOL),A
        LD A,(BY0)
FB1:    PUSH AF
        CALL BANDADDR
        LD A,(BX0)
        LD E,A
        LD D,0
        ADD HL,DE
        LD A,(BX1)
        SUB E
        INC A
        LD B,A
        LD A,(FCOL)
FB2:    LD (HL),A
        INC HL
        DJNZ FB2
        POP AF
        LD HL,BY1
        CP (HL)
        RET NC
        INC A
        JR FB1

; ===========================================================================
;  EFFECTS
; ===========================================================================

; ---------------------------------------------------------------------------
; BURST - The claw's explosion: 8 lines from the claw (at depth BDEPTH),
;   flashed 12 times, then a short pause.
;   Uses: all
; ---------------------------------------------------------------------------
BURST:  LD A,FX_BOOM
        CALL SFX
        LD A,FX_WAIL
        CALL SFX
        LD A,(PLANE)
        LD E,A
        LD A,(BDEPTH)
        LD D,A
        LD A,4
        CALL LANEPT
        LD (BCX),BC
        LD B,12
BU1:    PUSH BC
        LD HL,BURSTTAB
        LD B,8
BU2:    PUSH BC
        LD BC,(BCX)
        LD A,B
        LD (LX0),A
        LD A,C
        LD (LY0),A
        LD A,(HL)
        INC HL
        LD C,A
        LD A,B
        CALL ADDCL
        LD (LX1),A
        LD A,(HL)
        INC HL
        LD C,A
        LD A,(LY0)
        CALL ADDCL
        CP SCRH
        JR C,BU3
        LD A,SCRH-1
BU3:    LD (LY1),A
        PUSH HL
        CALL LINE
        POP HL
        POP BC
        DJNZ BU2
        LD B,3
        CALL DELAYF
        POP BC
        DJNZ BU1
        LD B,20
        JP DELAYF

; ---------------------------------------------------------------------------
; ADDCL - A = A + signed C, clamped to 0-255.
;   In:   A, C
;   Out:  A
;   Uses: AF
; ---------------------------------------------------------------------------
ADDCL:  BIT 7,C
        JR NZ,AC1
        ADD A,C
        RET NC
        LD A,255
        RET
AC1:    ADD A,C
        RET C
        XOR A
        RET

; ---------------------------------------------------------------------------
; WARP - The dive after a web is cleared: the claw travels down its lane 12
;   depth units per update while the player can steer. Touching a spine
;   (dive depth >= SPINE[lane]) explodes the claw.
;   Out:  carry = caught on a spine
;   Uses: all
; ---------------------------------------------------------------------------
WARP:   LD A,FX_DIVE
        CALL SFX
        LD A,(PLANE)
        LD B,0
        LD HL,SC_CLAW
        CALL DRAWOBJ            ; remove the claw from the rim
        XOR A
        LD (DIVEZ),A
        LD (PREVDIR),A
        CALL DIVEDRAW
WA1:    CALL WAITF
        CALL DIVEDRAW           ; erase
        CALL READKEYS
        LD (KEYS),A
        CALL MOVECLAW
        LD A,(DIVEZ)
        ADD A,12
        JR C,WA9
        LD (DIVEZ),A
        CALL DIVEDRAW           ; draw at the new place
        LD A,(PLANE)            ; spine in this lane at this depth?
        LD E,A
        LD D,0
        LD HL,SPINE
        ADD HL,DE
        LD A,(DIVEZ)
        CP (HL)
        JR C,WA1
        LD A,(DIVEZ)            ; caught
        RRCA
        RRCA
        RRCA
        AND 31
        LD (BDEPTH),A
        CALL BURST
        SCF
        RET
WA9:    OR A
        RET

; ---------------------------------------------------------------------------
; DIVEDRAW - Draw or erase (XOR) the claw at the dive depth.
;   Uses: all
; ---------------------------------------------------------------------------
DIVEDRAW:
        LD A,(DIVEZ)
        RRCA
        RRCA
        RRCA
        AND 31
        LD B,A
        LD A,(PLANE)
        LD HL,SC_CLAW
        JP DRAWOBJ

; ===========================================================================
;  TIMING, RANDOM, COLOUR
; ===========================================================================

; ---------------------------------------------------------------------------
; WAITF - Wait until at least 2 frames have passed since the last call: one
;   game update is never shorter than 2 frames (25 per second).
;   Uses: AF, B, HL
; ---------------------------------------------------------------------------
WAITF:  LD HL,LASTF
WF1:    LD A,(FRAMES)
        LD B,A
        LD A,(HL)
        SUB B
        CP 2
        JR C,WF1
        LD (HL),B
        JP SNDSTEP

; ---------------------------------------------------------------------------
; DELAYF - Wait B frames (stepping the sound effects every frame).
;   In:   B = frames
;   Uses: AF, BC
; ---------------------------------------------------------------------------
DELAYF: CALL SNDSTEP
        LD A,(FRAMES)
        LD C,A
DF1:    LD A,(FRAMES)
        CP C
        JR Z,DF1
        DJNZ DELAYF
        RET

; ===========================================================================
;  SOUND (AY chip, ZON X ports; off unless SET_SND = 1)
; ===========================================================================
; Every register write goes to both ZON X port pairs: $CF/$0F (ZON X-81,
; ZXpand+, MrX) and $DF/$1F (ZON X, MrX). The SD81 Booster and OpenSpand
; answer to both. Two voices: voice 0 = tone on channel A, voice 1 = noise
; on channel B. Each voice is 3 bytes: pitch p, sweep (added to p every
; frame), frames left. Tone period = p*4, noise period = p/8, volume =
; 2 * frames left (at most 15), so every effect fades out by itself.
; Effects are stepped by FRAMES (from WAITF and DELAYF), so they keep the
; same length however busy the game is. With sound off nothing is written
; to any port.

; ---------------------------------------------------------------------------
; SFX - Start sound effect A (FX_ numbers) on its voice, replacing whatever
;   that voice was playing. Does nothing when sound is off.
;   In:   A = effect number
;   Uses: AF, BC, DE (HL kept)
; ---------------------------------------------------------------------------
SFX:    PUSH HL
        LD HL,SET_SND
        INC (HL)
        DEC (HL)
        JR Z,SFX9
        LD E,A
        ADD A,A
        ADD A,E                 ; 3 bytes per effect
        LD E,A
        LD D,0
        LD HL,SFXTAB
        ADD HL,DE
        LD DE,VOICE0
        CP FX_HIT*3             ; effects from FX_HIT on use the noise voice
        JR C,SFX1
        LD DE,VOICE1
SFX1:   LDI                     ; pitch, sweep, length
        LDI
        LDI
SFX9:   POP HL
        RET

; ---------------------------------------------------------------------------
; SNDSTEP - Advance both voices by the frames passed since the last call
;   (at most 15) and write them to the AY. Returns at once when sound is
;   off.
;   Uses: AF, DE, HL (BC kept)
; ---------------------------------------------------------------------------
SNDSTEP:
        LD A,(SET_SND)
        OR A
        RET Z
        PUSH BC
        LD HL,SNDF
        LD A,(FRAMES)
        LD C,(HL)
        LD (HL),A
        LD B,A
        LD A,C
        SUB B                   ; frames passed (FRAMES counts down)
        AND 15                  ; (a long gap just wraps)
        JR Z,SN3
        LD B,A
SN2:    LD HL,VOICE0
        CALL VSTEP
        LD HL,VOICE1
        CALL VSTEP
        DJNZ SN2
SN3:    LD A,(VOICE0)           ; channel A tone period = p*4
        LD L,A
        LD H,0
        ADD HL,HL
        ADD HL,HL
        LD E,L
        XOR A
        CALL AYW
        LD E,H
        LD A,1
        CALL AYW
        LD A,(VOICE0+2)
        LD C,8                  ; channel A volume
        CALL AYVOL
        LD A,(VOICE1)           ; noise period = p/8
        RRCA
        RRCA
        RRCA
        AND 31
        LD E,A
        LD A,6
        CALL AYW
        LD A,(VOICE1+2)
        LD C,9                  ; channel B volume
        CALL AYVOL
        LD E,%00101110          ; mixer: tone A and noise B only
        LD A,7
        CALL AYW
        POP BC
        RET

; ---------------------------------------------------------------------------
; VSTEP - One frame of a voice: if it is playing, count down its frames and
;   add the sweep to its pitch.
;   In:   HL -> voice (pitch, sweep, frames left)
;   Uses: AF, HL
; ---------------------------------------------------------------------------
VSTEP:  INC HL
        INC HL
        LD A,(HL)
        OR A
        RET Z
        DEC (HL)
        DEC HL
        LD A,(HL)
        DEC HL
        ADD A,(HL)
        LD (HL),A
        RET

; ---------------------------------------------------------------------------
; AYVOL - Write volume min(15, 2 * frames left) to AY register C.
;   In:   A = frames left, C = register
;   Uses: AF, D, E
; ---------------------------------------------------------------------------
AYVOL:  ADD A,A
        CP 16
        JR C,AV1
        LD A,15
AV1:    LD E,A
        LD A,C

; ---------------------------------------------------------------------------
; AYW - Write E to AY register A on both ZON X port pairs.
;   In:   A = register, E = value
;   Uses: AF, D
; ---------------------------------------------------------------------------
AYW:    LD D,A
        OUT ($CF),A
        LD A,E
        OUT ($0F),A
        LD A,D
        OUT ($DF),A
        LD A,E
        OUT ($1F),A
        RET

; ---------------------------------------------------------------------------
; RND - 16-bit xorshift random number generator (RSEED).
;   Out:  A = random byte
;   Uses: AF (HL kept)
; ---------------------------------------------------------------------------
RND:    PUSH HL
        LD HL,(RSEED)
        LD A,H
        RRA
        LD A,L
        RRA
        XOR H
        LD H,A
        LD A,L
        RRA
        LD A,H
        RRA
        XOR L
        LD L,A
        XOR H
        LD H,A
        LD (RSEED),HL
        POP HL
        RET

; ---------------------------------------------------------------------------
; SETCOLTAB - Set every 8-line band to the colours in a table.
;   In:   HL -> one colour per band (NBANDS bytes)
;   Uses: all
; ---------------------------------------------------------------------------
SETCOLTAB:
        LD B,0
SCT1:   LD A,(HL)
        INC HL
        PUSH HL
        PUSH BC
        LD C,1
        CALL SETBANDS
        POP BC
        POP HL
        INC B
        LD A,B
        CP NBANDS
        JR NZ,SCT1
        RET

; ===========================================================================
;  DATA
; ===========================================================================
; ---- object scripts (see DRAWOBJ) ------------------------------------------
; M a,d = move to, L a,d = line to: across position a (0-8 eighths of the
; lane), extra depth d (0-4 deeper, 5-7 = 1-3 outside the rim). $FF ends.
M       MACRO a,d
        DB $80+a*8+d
        ENDM
L       MACRO a,d
        DB a*8+d
        ENDM
; bowtie mid-flip: squeezed against the right edge / opened out from the left
SC_FLIPR: M 5,0 : L 8,2 : L 8,0 : L 5,2 : L 5,0 : DB $FF
SC_FLIPL: M 3,0 : L 0,2 : L 0,0 : L 3,2 : L 3,0 : DB $FF
SC_DRILL: M 2,2 : L 4,0 : L 6,2 : M 4,0 : L 4,3 : DB $FF
SC_ROLL:  M 2,0 : L 6,0 : L 8,1 : L 6,2 : L 2,2 : L 0,1 : L 2,0 : DB $FF
SC_SPRK:  M 2,0 : L 6,2 : M 6,0 : L 2,2 : M 4,0 : L 4,2 : DB $FF
SC_SPARK: M 4,4 : L 2,3 : L 6,2 : L 2,1 : L 4,0 : DB $FF
; script for each enemy type 1-6 (DRAWENT)
SCRTAB:   DW SC_FLIP,SC_TANK,SC_BUL,SC_DRILL,SC_ROLL,SC_SPRK
; the claw: prongs from the rim out to tips 3 steps outside, with a cross-bar
SC_CLAW:  M 1,0 : L 0,7 : L 4,5 : L 8,7 : L 7,0 : M 2,6 : L 4,7 : L 6,6 : DB $FF
SC_FLIP:  M 1,0 : L 7,2 : L 7,0 : L 1,2 : L 1,0 : DB $FF
SC_TANK:  M 4,0 : L 7,1 : L 4,2 : L 1,1 : L 4,0 : L 4,2 : DB $FF
SC_BUL:   M 3,0 : L 5,1 : M 5,0 : L 3,1 : DB $FF

; explosion: 8 line ends as signed x,y offsets from the claw
BURSTTAB: DB 0,-22, 15,-15, 22,0, 15,15, 0,22, -15,15, -22,0, -15,-15

; ink colour for each cycle of 16 levels (Chroma81 colour numbers)
COLTAB:   DB 9,10,14,13,12,11,15,9

; band colours (one per 8-line band) for the title and instructions screens
TITLECOL: DB 10,14,12,13,9,11,15,15,15,15,15,15,15,14,14,14,13,13,14,12,12,15
INSTCOL:  DB 13,13,13,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,14

; ---- strings (ASCII, 0-terminated, printed with PRINT) ---------------------
S_TITLE:  DB "ZEMPEST",0
; title positions x,y: drawn three times, offset by a pixel, for bold lines
TPOS:     DB 28,12, 29,12, 28,13, 0
S_PRESS:  DB "PRESS SPACE TO PLAY",0
; title menu: y, x, scale y, scale x, text (PRINTLIST)
S_INST:   DB 56,38,2,2,"I  INSTRUCTIONS",0
          DB 78,62,2,2,"S  SETTINGS",0
          DB 168,68,1,1,"(C) 2026 SIMON ROUND",0
          DB $FF
S_COL:    DB "CHROMA81 COLOUR",0
S_MONO:   DB "MONOCHROME",0
S_HI:     DB "HI-SCORE ",0
S_GAMEOVER: DB "GAME OVER",0
S_SCORE:  DB "SCORE ",0
        IFDEF TICKS                 ; (the update counter needs the room)
S_NEWHI:  DB "NEW HI",0
        ELSE
S_NEWHI:  DB "NEW HIGH SCORE!",0
        ENDIF
S_LEVEL:  DB "LEVEL ",0

; ---- settings (stay set until the game is reloaded) ------------------------
SET_SPD:  DB 2                  ; 0 very slow .. 4 very fast
SET_ENM:  DB 1                  ; 0 fewer, 1 normal, 2 more
SET_LIV:  DB 3                  ; 1..9
SET_WEB:  DB 0                  ; starting web 0..15
SET_FIRE: DB 2                  ; 0 off, 1 low, 2 normal, 3 high
SET_REP:  DB 1                  ; key repeat 0 slow, 1 normal, 2 fast
SET_POS:  DB 6                  ; picture position 0..14
SET_HZ:   DB 0                  ; 0 = 50 Hz, 1 = 60 Hz
SET_SND:  DB 0                  ; sound effects 0 = off (default), 1 = on
REPTAB:   DB 32,20, 24,14, 18,9 ; key repeat delay, rate (frames) for slow/normal/fast
RDELAY:   DB 24                 ; current key repeat delay (frames)
RRATE:    DB 14                 ; current key repeat rate (frames)
BULSPD:   DW $0500              ; enemy bullet speed (8.8), set per level
LASTKC:   DB $FF                ; last key code on menu screens (new presses only)
; value names for each setting (0 = shown as a number instead)
VALTABS:  DW V_SPD,V_ENM,0,0,V_FIRE,V_REP,0,V_HZ,V_SND
V_SND:    DW S_OFF,S_ON
V_HZ:     DW S_50,S_60
S_50:     DB "50HZ",0
S_60:     DB "60HZ",0
V_SPD:    DW S_VSLOW,S_SLOW,S_NORMAL,S_FAST,S_VFAST
V_ENM:    DW S_FEWER,S_NORMAL,S_MORE
V_FIRE:   DW S_OFF,S_LOW,S_NORMAL,S_HIGH
V_REP:    DW S_SLOW,S_NORMAL,S_FAST
S_VSLOW:  DB "V.SLOW",0
S_SLOW:   DB "SLOW",0
S_NORMAL: DB "NORMAL",0
S_FAST:   DB "FAST",0
S_VFAST:  DB "V.FAST",0
S_FEWER:  DB "FEWER",0
S_MORE:   DB "MORE",0
S_OFF:    DB "OFF",0
S_ON:     DB "ON",0
S_LOW:    DB "LOW",0
S_HIGH:   DB "HIGH",0
S_SETTINGS: DB "SETTINGS",0
S_SETLIST:
          DB 30,8,2,2,"1 SPEED",0
          DB 45,8,2,2,"2 ENEMIES",0
          DB 60,8,2,2,"3 LIVES",0
          DB 75,8,2,2,"4 START WEB",0
          DB 90,8,2,2,"5 ENEMY FIRE",0
          DB 105,8,2,2,"6 KEY REPEAT",0
          DB 120,8,2,2,"7 SCREEN POS",0
          DB 135,8,2,2,"8 TV",0
          DB 150,8,2,2,"9 SOUND",0
          DB 168,50,1,1,"1-9 TO CHANGE  S TO RETURN",0
          DB $FF
; band colours for the settings screen
SETCOL:   DB 13,13,13,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,14

; ---- object colours (Chroma81 colour numbers: +8 = bright) ----------------
; look types 1-7: bowtie red, carrier magenta, bullet white, driller cyan,
; roller green, sparker white, sparking sparker white (the claw is yellow)
ENEMYCOL: DB 10,11,15,13,12,15,15
COLDIRTY: DB 0                  ; something was redrawn: repaint colours
COLTICK:  DB 0                  ; repaint on odd updates only
NPAINT:   DB 0                  ; boxes in PAINTL
BX0:      DB 0                  ; box being built: BX0,BY0,BX1,BY1 adjacent
BY0:      DB 0                  ; (pixels while building, cells after PAINTBOX)
BX1:      DB 0
BY1:      DB 0
BTMP:     DB 0,0                ; EBOX: last depth
FCOL:     DB 0                  ; FILLBOX colour

S_ZAP:    DB "ZAP ",0
S_LEFT:   DB "LEFT ",0
S_DEMO:   DB "DEMO",0
S_BONUS:  DB "BONUS ",0
S_PAUSED: DB "PAUSED",0
S_IFOOT:  DB "SPACE NEXT PAGE  I RETURN  PAGE ",0

; ---- sound effects (see SFX): pitch, sweep per frame, frames ---------------
; tone voice first, then the noise voice (from FX_HIT on)
FX_FIRE EQU 0
FX_ZAP  EQU 1
FX_LIFE EQU 2
FX_DIVE EQU 3
FX_WAIL EQU 4
FX_HIT  EQU 5
FX_BOOM EQU 6
SFXTAB:   DB 20,6,6             ; shot: a short falling blip
          DB 200,-5,36          ; zapper: rising whoop
          DB 60,-3,16           ; extra life: rising chirp
          DB 30,4,50            ; dive: long falling tone
          DB 30,5,40            ; claw destroyed: falling wail...
          DB 40,16,10           ; enemy or spine hit: noise burst
          DB 80,2,40            ; ...and a long rumble
VOICE0:   DB 0,0,0              ; tone voice: pitch, sweep, frames left
VOICE1:   DB 0,0,0              ; noise voice
SNDF:     DB 0                  ; FRAMES at the last SNDSTEP

; ---- game state -------------------------------------------------------------
DRILLPROB: DB 0                 ; chances out of 256 for each new enemy; SPAWN
ROLLPROB: DB 0                  ; reads them in order after TANKPROB
SPARKPROB: DB 0
ZAPS:     DB 2                  ; zapper uses left on this web
PREVZAP:  DB 0                  ; zapper key last update (new presses only)
DEMO:     DB 0                  ; 1 = demo playing
DEMOT:    DW 0                  ; FRAMES value at which the demo ends
DEMOTAP:  DB 0                  ; demo: alternates tap / release
IDLE:     DB 0                  ; title blinks without a key (starts the demo)
IPAGE:    DB 0                  ; instructions page 0-2
TGTPTR:   DW 0                  ; TARGET: record of the enemy nearest the rim
DLN:      DB 0                  ; DRAWENT: lane
DIVEZ:    DB 0                  ; dive depth 0-255
BDEPTH:   DB 0                  ; explosion depth step
BONUSB:   DB 0,0,0              ; web bonus, BCD (most significant first)

; ---- drawing and text work variables ---------------------------------------
TX:     DB 0                    ; text position x  } TX,TY adjacent
TY:     DB 0                    ; text position y  }
TSX:    DB 1                    ; text scale x     } TSX,TSY adjacent
TSY:    DB 1                    ; text scale y     }
NX:     DB 0                    ; PCHAR: next point x
CURX:   DB 0                    ; current point for LINETO
CURY:   DB 0
LX0:    DB 0                    ; line endpoints: LX0,LY0,LX1,LY1 adjacent
LY0:    DB 0
LX1:    DB 0
LY1:    DB 0
DX:     DB 0                    ; LINE: |dx|, |dy|
DY:     DB 0
OBYTE:  DB 0                    ; DRAWOBJ / PCHAR: current script or glyph byte
OF:     DB 0                    ; DRAWOBJ: across position of the current point
OK:     DB 0                    ; DOOUT: outward step k (1-3)
OX0:    DB 0                    ; DOOUT: rim point x, y
OY0:    DB 0
OLANE:  DB 0                    ; DRAWOBJ: lane
OD:     DB 0                    ; DRAWOBJ: base depth step
LPF:    DB 0                    ; LANEPT: across position
LSH:    DB 0                    ; LANEPT: shift for SLERP
LPX:    DB 0                    ; LANEPT: result x
PE0:    DW 0                    ; LANEPT: left edge point
PC0:    DW 0                    ;         lane centre point
PE1:    DW 0                    ;         right edge point (PE0,PC0,PE1 adjacent)
CPT:    DB 0,0                  ; MIDPT result
EDGEBUF: DS 4,0                 ; PTADDR: interpolated pair of edge points
PFRAC:  DB 0                    ; PTADDR: depth step within 4 (0 = stored)
MC:     DB 0                    ; SETUPSHAPE: mirror constant c

; ---- web (set by SETUPSHAPE) ---------------------------------------------------
PS:     DB 0                    ; scale being projected (DSCALE entry)
PPTR:   DW 0                    ; PROJ write pointer
DPTR:   DW 0                    ; DSCALE read pointer
RIMPTR: DW 0                    ; rim points being projected
CLOSED: DB 1                    ; 1 = closed web (lanes wrap round)
VX:     DB 128                  ; vanishing point
VY:     DB 96
PSTART: DB 0                    ; claw's start lane

; ---- player and game -----------------------------------------------------------
PLANE:  DB 0                    ; claw lane
PDLANE: DB $FF                  ; claw lane drawn ($FF = not drawn)
PDEAD:  DB 0                    ; 1 = caught this update
KEYS:   DB 0                    ; this update's keys (GETKEYS format)
PREVDIR: DB 0                   ; direction keys last update
REPF:   DB 0                    ; FRAMES value of the next key repeat
FIRECOOL: DB 0                  ; updates before the next shot
LEVEL:  DB 0                    ; level, 0 based (web = LEVEL and 15)
LIVES:  DB 3
SCORE:  DB 0,0,0                ; BCD, most significant byte first
HISCORE: DB 0,0,0               ; BCD
NEXTBON: DB 2                   ; next extra life, BCD ten-thousands
HUDDIRTY: DB 0                  ; bit 0 = score/left, bit 1 = whole score line

; ---- this level's difficulty (SETUPLEVEL) -----------------------------------
ESPEED: DW $0150                ; enemy climb speed (8.8 depth units per update)
FLIPINT: DB 40                  ; updates between bowtie flips (+ random)
SPAWNINT: DB 30                 ; updates between new enemies (+ random)
TANKPROB: DB 0                  ; carrier chance /256 (then DRILLPROB...)
FIREPROB: DB 2                  ; bowtie fire chance /256 per update
CRAWLINT: DB 8                  ; updates per lane when crawling on the rim
SPAWNLEFT: DB 0                 ; enemies still to come on this web
SPAWNTIM: DB 0                  ; updates until the next enemy
SPZ:    DB 0                    ; SPAWNE: depth of the new enemy
TUBECOL: DB 9                   ; web colour for this level

; ---- timing, random and loop work variables ---------------------------------
LASTF:  DB 0                    ; FRAMES at the last game update (WAITF)
RSEED:  DW $ACE1                ; random number seed
BLINK:  DB 0                    ; title: PRESS SPACE drawn or not
TICKCNT: DW 0                   ; -DTICKS builds: game updates counted
FESIZE: DB 0                    ; FOREACH: record size
FEOFF:  DB 0                    ; FOREACH: offset of the drawn byte } adjacent
FENONE: DB 0                    ; FOREACH: value meaning "not drawn" }
COP:    DW 0                    ; COLLIDE: shot record pointer
COCNT:  DB 0                    ; COLLIDE: shots left to check
CLANE:  DB 0                    ; COLLIDE: shot lane
CLO:    DB 0                    ; COLLIDE: depth window low
CHI:    DB 0                    ; COLLIDE: depth window high
BCX:    DW 0                    ; BURST: centre (x in low byte, y in high byte)

        INCLUDE "wrx.inc"
        INCLUDE "shapes.inc"
        INCLUDE "font.inc"
        INCLUDE "text.inc"
        INCLUDE "ptail.inc"

; ---- memory above the program (not saved in the .P file) ---------------------
; PROJ: the web projected at depths 0,4,8..32: 9 rows of 17 points (x,y).
PROJ    EQU last+4
        ASSERT PROJ+306 <= HSCR
; uninitialised work areas, between the line table and the stack (BSSSIZE
; bytes; wrx.inc places LTAB below them)
BSS     EQU LTAB+SCRH*2
ENEMY   EQU BSS                 ; MAXE enemy records
SHOTS   EQU ENEMY+MAXE*ESIZE    ; MAXS shot records
PAINTL  EQU SHOTS+MAXS*SSIZE    ; up to 9 colour boxes painted (cells x0,y0,x1,y1)
CBUF    EQU PAINTL+36           ; FOREACH: the record being processed
NUMBUF  EQU CBUF+10             ; digits for printing numbers
SPINE   EQU NUMBUF+8            ; spine top depth per lane (255 = no spine)
DSPINE  EQU SPINE+16            ; spine top depth step drawn ($FF = none)
BSSEND  EQU DSPINE+16
        ASSERT BSSEND <= BSSTOP
        DISPLAY "free bytes below bitmap: ",/D,HSCR-(PROJ+306)
        DISPLAY "code ends at ",/H,last,"  PROJ at ",/H,PROJ
        IFDEF OUTNAME
        SAVEBIN OUTNAME,$4009,last-$4009
        ELSE
        SAVEBIN "zempest.p",$4009,last-$4009
        ENDIF
