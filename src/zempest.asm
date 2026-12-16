; ===========================================================================
;  ZEMPEST - a vector tube shooter for the Sinclair ZX81
;  (C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM
;  WRX 256x192 hi-res, optional Chroma81 colour.  16K RAM.
;  Assemble with sjasmplus:  sjasmplus zempest.asm   ->  zempest.p
;
;  Controls:  Z = rotate left   X = rotate right   SPACE (or ENTER) = fire
;
;  Register rules while the WRX display runs:
;    IX belongs to the display driver, IY must stay $4000, AF' is used by
;    the ROM NMI line counter.  None of them are touched here.
; ===========================================================================
        DEVICE NOSLOT64K
        ORG $4009
        INCLUDE "sysvars.inc"

START:  JP MAIN

K_S     EQU 9                   ; KEYCODE values (row*8 + column)
K_1     EQU 24
K_6     EQU 36
K_H     EQU 52
K_Q     EQU 16
K_I     EQU 42
K_SPC   EQU 56
DEMOLEN EQU 2250                ; demo length in frames (45 s at 50 Hz)
MAXE    EQU 8                   ; enemy slots
ESIZE   EQU 10
MAXS    EQU 6                   ; player shot slots
SSIZE   EQU 5
BSSSIZE EQU MAXE*ESIZE+MAXS*SSIZE+36+10+8+16+16   ; work areas at the top of RAM

; enemy record (copied to CBUF while processed)
CE_TYPE  EQU CBUF+0             ; 0 free, 1 flipper, 2 tanker, 3 enemy bullet
CE_LANE  EQU CBUF+1
CE_ZF    EQU CBUF+2             ; depth fraction
CE_Z     EQU CBUF+3             ; depth 0 = rim, 255 = far end
CE_TIM   EQU CBUF+4
CE_DTYPE EQU CBUF+5             ; what is currently drawn (type, lane, depth)
CE_DLANE EQU CBUF+6
CE_DD    EQU CBUF+7
CE_FLIP  EQU CBUF+8             ; flipper flip phase / other per-type state
CE_DFLIP EQU CBUF+9             ; drawn flip phase
; player shot record
CS_ACT   EQU CBUF+0
CS_LANE  EQU CBUF+1
CS_Z     EQU CBUF+2
CS_DD    EQU CBUF+3             ; drawn depth index, $FF = not drawn
CS_DLANE EQU CBUF+4

; ---------------------------------------------------------------------------
MAIN:   LD SP,$7FFE
        CALL WRXINIT
        CALL APPLYSET
        CALL CLS
        CALL WRXON
        LD HL,0
        LD (HISCORE),HL
        LD (HISCORE+1),HL

; ======================= TITLE SCREEN =======================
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
TWGO:   POP BC

; ======================= NEW GAME =======================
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

NEXTLEVEL:
        CALL SETUPLEVEL
        CALL LEVELINTRO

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
        LD (MOVECOOL),A
        LD (PREVDIR),A
        LD (FIRECOOL),A
        LD A,3
        LD (HUDDIRTY),A
        LD A,24
        LD (SPAWNTIM),A
        LD A,(FRAMES)
        LD (LASTF),A

; ======================= MAIN GAME LOOP =======================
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

; ---- player caught ----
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

; ======================= GAME OVER =======================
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
        CP 8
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
        JR Z,SEWLP              ; (9 is not used)
        CP 4
        JR NC,SEWLP
        NEG
        ADD A,8                 ; 9->8, 8->7, 7->6, 6->5
SEW1:   LD B,A
        PUSH BC
        CALL NEXTSET
        POP BC
        CALL DRAWVAL
        JR SEWLP

; advance setting B to its next value (wrapping)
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

; key repeat timings follow the setting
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

; redraw the value of setting B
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

; HL = HL * (speed factor)/4    speed factor 2..6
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

; decode LAST_K: A = row*8 + column of the key held, $FF if none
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

; A = level, B = first level, C = step, D = cap -> A = chance out of 256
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

; ---- "LEVEL nn" screen ----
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

; ---- clear enemy and shot tables ----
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

; ---- shape set-up: A = shape 0..15; builds the projection table ----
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

PPUT:   PUSH HL
        LD HL,(PPTR)
        LD (HL),A
        INC HL
        LD (PPTR),HL
        POP HL
        RET

; C = rim coordinate, A = vanishing coordinate -> A = v + (c-v)*PS/256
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

; HL = H * E   (uses B, D)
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
; D = depth 0..32, E = edge point 0..16 -> HL -> points E and E+1 at that depth.
; Depths 0,4,8..32 are stored in PROJ; the others are interpolated between
; their neighbours into EDGEBUF.  Preserves DE.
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
; store A, step all three pointers; NZ while bytes remain
PTPUT:  LD (BC),A
        INC DE
        INC HL
        INC BC
        LD A,C
        CP (EDGEBUF+4)&$FF
        RET

; point inside a lane.  D = depth, E = lane, A = across 0..8 (eighths)
; -> B = x, C = y.   Uses the two lane edges, their midpoint and shifts only.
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

; A = 0/1/2 -> DE = edge 0 / centre / edge 1 pointer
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

; A = base, C = target -> A = base + (target-base) >> LSH  (LSH 0 = base)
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

; HL -> edge point (x,y), next edge follows -> CPT = midpoint, B = x, C = y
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

; draw an object script.  A = lane, B = depth, HL = script
; script byte: bit7 pen-up, bits 6-3 across (0-8), bits 2-0 extra depth.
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

; point of the current object: A = extra depth, (OF) = across -> B = x, C = y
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

; A = larger of |DE| and |HL| (both small signed numbers)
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

; DE = DE * k / 4 for k = (OK) 1..3 (signed)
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

; A = A + DE, clamped to 0..255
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

; line from (CURX,CURY) to (B,C); preserves BC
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

; line from H=y0,L=x0 to D=y1,E=x1
LINEHD: LD (LX0),HL
        LD (LX1),DE
        JP LINE

; ---- draw the tube (OR mode) ----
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

; polyline of the 17 edge points at depth D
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
SETOR:  LD A,$B1                ; OR C
        JR SETM
SETXOR: LD A,$A9                ; XOR C
SETM:   LD (XOP),A
        LD (YOP),A
        LD (XOP2),A
        LD (YOP2),A
        RET

; draw (LX0,LY0)-(LX1,LY1).  Endpoints may be swapped.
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

; D = x, E = y -> HL = byte address, C = pixel mask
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

CLS:    LD HL,HSCR
        LD DE,HSCR+1
        LD BC,SCRH*32-1
        LD (HL),0
        LDIR
        RET

; ===========================================================================
;  TEXT
; ===========================================================================
; print 0-terminated string at HL using TX,TY,TSX,TSY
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

; list of strings: each entry  y, x, sy, sx, "text",0 ... terminated by $FF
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

; A = A * B  (small numbers)
MULSM:  LD C,A
        XOR A
        INC B
MS1:    DEC B
        RET Z
        ADD A,C
        JR MS1

; print A (0..99) as two digits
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

; HL -> 3 BCD bytes (most significant first) -> NUMBUF "000000",0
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

; clear B bytes from column C on HUD rows 0..7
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

HUDSC:  LD HL,$0104
        LD (TX),HL
        LD HL,SCORE
        CALL BCDSTR
        LD HL,NUMBUF
        JP PRINT

; enemies still to beat on this web: waiting + on the web (not bullets)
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

; ---- scoring: add BCD DE to SCORE ----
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

; extra life every 20000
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
        RET

; ===========================================================================
;  INPUT
; ===========================================================================
; A = bit0 fire, bit1 left, bit2 right (pressed = 1)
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

; keys for this update: the player's, or the demo's own play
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

; most dangerous enemy (lowest depth): A = D = lane ($FF none), (TGTPTR)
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

; left / right with tap and auto-repeat (KEYS already read)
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
        RET

; A = lane, C = +1/-1 -> A = new lane (wraps on closed tubes, stops on open)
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

; A = lane -> C = direction towards the player (0 = same lane)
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
; call DE for each record: HL = table, B = count, C = record size.
; The record is copied to CBUF, processed, and copied back.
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

; ---- update then redraw one shot / one enemy ----
UDS1:   CALL UPDS1
        JP DRAWS1
UDE1:   CALL UPDE1
        JP DRAWE1

; ---- player shot update ----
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

; ---- player shot draw: a small diamond of pixels at the lane centre ----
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

; A = lane, B = depth: XOR a 2x2 dot at the lane centre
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

; ---- enemy update ----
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

; ---- bowtie: climbs, flips between lanes, crawls round the rim ----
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

; advance a flip in progress; on the last phase move to the new lane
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

; start a flip in direction C unless already flipping or at the end of an open web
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

; ---- carrier: climbs slowly, splits into two bowties at the rim ----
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

; ---- bullet ----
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

; ---- driller: climbs to a set depth leaving a spine, then backs away ----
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

; ---- roller: quick, rolls across the lanes, keeps rolling on the rim ----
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

; ---- sparker: parks near the rim and electrifies its lane now and then ----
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

; depth -= HL (8.8), clamped at 0
MOVEZ:  EX DE,HL
        LD HL,(CE_ZF)
        OR A
        SBC HL,DE
        JR NC,MZ1
        LD HL,0
MZ1:    LD (CE_ZF),HL
        RET

; spawn enemy: B = type, A = lane, (SPZ) = depth.  Carry set if no room,
; otherwise HL = the new record.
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

; ---- wave spawner: picks the type from the level's mix ----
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

; ---- enemy draw (erase old image, draw new) ----
; the look of an enemy is its type (7 = sparker sparking), flip phase,
; lane and depth; it is redrawn only when one of these changes.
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

; draw (XOR) an enemy: A = lane, B = depth, C = look type, E = flip phase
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

; ---- player claw ----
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

; ---- shots against enemies ----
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
        LD HL,(COP)
        LD (HL),0
        JR CLNEXT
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
        LD HL,(COP)
        LD (HL),0
        LD DE,$0010
        CALL ADDSC
CLNEXT: LD HL,(COP)
        LD DE,SSIZE
        ADD HL,DE
        LD (COP),HL
        LD HL,COCNT
        DEC (HL)
        JP NZ,CL1
        RET

; HL -> enemy record that was hit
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

; A = enemy type: add its score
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

; ---- the zapper (SHIFT): first use clears the web, second use one enemy ----
ZAPPER: LD A,(ZAPS)
        OR A
        RET Z
        DEC A
        LD (ZAPS),A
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
ZAPONE: LD A,(HL)
        LD (HL),0
        JR SCORETYPE

; ---- redraw spines whose length changed ----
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

; XOR a spine: lane B, from depth A down to the far end, along the lane centre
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

; ---- pause (H) ----
PAUSE:  CALL PAUSETXT
PS1:    CALL KEYCODE            ; wait for H to be let go
        CP K_H
        JR Z,PS1
PS2:    CALL KEYCODE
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
PAUSETXT:
        LD HL,$0202
        LD (TSX),HL
        LD HL,$5C5C             ; y=92 x=92
        LD (TX),HL
        LD HL,S_PAUSED
        JP PRINT

; ---- demo (attract mode) ----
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
ENDDEMO:
        XOR A
        LD (DEMO),A
        JP TITLE


; ===========================================================================
;  OBJECT COLOURS (Chroma81 only)
;  Colour is per 8x8 cell, so each object paints the cells it covers.
;  Boxes painted last time are put back to the web colour first.
; ===========================================================================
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

; box around an enemy: lane E, depths D..A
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

; box around the claw on lane E: its lane to depth 3, widened 12 pixels
; each way to take in the parts outside the rim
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

BOXINIT:
        LD A,255
        LD (BX0),A
        LD (BY0),A
        XOR A
        LD (BX1),A
        LD (BY1),A
        RET

; add the two points at HL and HL+2 to the box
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

; paint the pixel box in colour A and remember it (as cells)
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

; fill cells BX0..BX1, BY0..BY1 with colour A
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
; player explosion
BURST:  LD A,(PLANE)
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

; A + signed C, clamped to 0..255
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

; dive down the tube at the end of a level.  You can steer; touching a
; spine kills you (carry set).
WARP:   LD A,(PLANE)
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
; wait until two frames have passed since the last call (25 game ticks/s)
WAITF:  LD HL,LASTF
WF1:    LD A,(FRAMES)
        LD B,A
        LD A,(HL)
        SUB B
        CP 2
        JR C,WF1
        LD (HL),B
        RET

; wait B frames
DELAYF: LD A,(FRAMES)
        LD C,A
DF1:    LD A,(FRAMES)
        CP C
        JR Z,DF1
        DJNZ DELAYF
        RET

; 16-bit xorshift.  A = random byte.  Preserves HL.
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

; HL -> 24 colour bytes, one per 8-line band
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
; object scripts: (pen-up flag, across 0..8, extra depth 0..7)
M       MACRO a,d
        DB $80+a*8+d
        ENDM
L       MACRO a,d
        DB a*8+d
        ENDM
SC_FLIPR: M 5,0 : L 8,2 : L 8,0 : L 5,2 : L 5,0 : DB $FF
SC_FLIPL: M 3,0 : L 0,2 : L 0,0 : L 3,2 : L 3,0 : DB $FF
SC_DRILL: M 2,2 : L 4,0 : L 6,2 : M 4,0 : L 4,3 : DB $FF
SC_ROLL:  M 2,0 : L 6,0 : L 8,1 : L 6,2 : L 2,2 : L 0,1 : L 2,0 : DB $FF
SC_SPRK:  M 2,0 : L 6,2 : M 6,0 : L 2,2 : M 4,0 : L 4,2 : DB $FF
SC_SPARK: M 4,4 : L 2,3 : L 6,2 : L 2,1 : L 4,0 : DB $FF
SCRTAB:   DW SC_FLIP,SC_TANK,SC_BUL,SC_DRILL,SC_ROLL,SC_SPRK
SC_CLAW:  M 1,0 : L 0,7 : L 4,5 : L 8,7 : L 7,0 : M 2,6 : L 4,7 : L 6,6 : DB $FF
SC_FLIP:  M 1,0 : L 7,2 : L 7,0 : L 1,2 : L 1,0 : DB $FF
SC_TANK:  M 4,0 : L 7,1 : L 4,2 : L 1,1 : L 4,0 : L 4,2 : DB $FF
SC_BUL:   M 3,0 : L 5,1 : M 5,0 : L 3,1 : DB $FF

BURSTTAB: DB 0,-22, 15,-15, 22,0, 15,15, 0,22, -15,15, -22,0, -15,-15

; ink colour for each cycle of 16 levels (Chroma81 colour numbers)
COLTAB:   DB 9,10,14,13,12,11,15,9

TITLECOL: DB 10,14,12,13,9,11,15,15,15,15,15,15,15,14,14,14,13,13,14,12,12,15
INSTCOL:  DB 13,13,13,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,14

S_TITLE:  DB "ZEMPEST",0
TPOS:     DB 28,12, 29,12, 28,13, 0
S_PRESS:  DB "PRESS SPACE TO PLAY",0
S_INST:   DB 56,38,2,2,"I  INSTRUCTIONS",0
          DB 78,62,2,2,"S  SETTINGS",0
          DB 168,68,1,1,"(C) 2026 SIMON ROUND",0
          DB $FF
S_COL:    DB "CHROMA81 COLOUR",0
S_MONO:   DB "MONOCHROME",0
S_HI:     DB "HI-SCORE ",0
S_GAMEOVER: DB "GAME OVER",0
S_SCORE:  DB "SCORE ",0
S_NEWHI:  DB "NEW HIGH SCORE!",0
S_LEVEL:  DB "LEVEL ",0

; ---- settings ----
SET_SPD:  DB 2                  ; 0 very slow .. 4 very fast
SET_ENM:  DB 1                  ; 0 fewer, 1 normal, 2 more
SET_LIV:  DB 3                  ; 1..9
SET_WEB:  DB 0                  ; starting web 0..15
SET_FIRE: DB 2                  ; 0 off, 1 low, 2 normal, 3 high
SET_REP:  DB 1                  ; key repeat 0 slow, 1 normal, 2 fast
SET_POS:  DB 6                  ; picture position 0..14
SET_HZ:   DB 0                  ; 0 = 50 Hz, 1 = 60 Hz
REPTAB:   DB 32,20, 24,14, 18,9 ; key repeat delay, rate (frames)
RDELAY:   DB 24
RRATE:    DB 14
BULSPD:   DW $0500
LASTKC:   DB $FF
VALTABS:  DW V_SPD,V_ENM,0,0,V_FIRE,V_REP,0,V_HZ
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
          DB 168,29,1,1,"PRESS 1-8 TO CHANGE  S TO RETURN",0
          DB $FF
SETCOL:   DB 13,13,13,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,14

; colours: flipper red, tanker magenta, enemy bullet white (claw is yellow)
ENEMYCOL: DB 10,11,15,13,12,15,15     ; bowtie, carrier, bullet, driller, roller, sparker x2
COLDIRTY: DB 0
COLTICK:  DB 0
NPAINT:   DB 0
BX0:      DB 0              ; box: BX0,BY0,BX1,BY1 adjacent
BY0:      DB 0
BX1:      DB 0
BY1:      DB 0
BTMP:     DB 0,0
FCOL:     DB 0

S_ZAP:    DB "ZAP ",0
S_LEFT:   DB "LEFT ",0
S_DEMO:   DB "DEMO",0
S_BONUS:  DB "BONUS ",0
S_PAUSED: DB "PAUSED",0
S_IFOOT:  DB "SPACE NEXT PAGE  I RETURN  PAGE ",0
; sound effects: AY register, value ... $FF
DRILLPROB: DB 0                  ; these follow TANKPROB in SPAWN order
ROLLPROB: DB 0
SPARKPROB: DB 0
ZAPS:     DB 2
PREVZAP:  DB 0
DEMO:     DB 0
DEMOT:    DW 0
DEMOTAP:  DB 0
IDLE:     DB 0
IPAGE:    DB 0
TGTPTR:   DW 0
DLN:      DB 0
DIVEZ:    DB 0
BDEPTH:   DB 0
BONUSB:   DB 0,0,0

; ---- variables ----
TX:     DB 0                    ; text position (TX,TY adjacent)
TY:     DB 0
TSX:    DB 1                    ; text scale (TSX,TSY adjacent)
TSY:    DB 1
NX:     DB 0
CURX:   DB 0
CURY:   DB 0
LX0:    DB 0                    ; line endpoints: LX0,LY0,LX1,LY1 adjacent
LY0:    DB 0
LX1:    DB 0
LY1:    DB 0
DX:     DB 0
DY:     DB 0
OBYTE:  DB 0
OF:     DB 0
OK:     DB 0
OX0:    DB 0
OY0:    DB 0
OLANE:  DB 0
OD:     DB 0
LPF:    DB 0
LSH:    DB 0
LPX:    DB 0
PE0:    DW 0
PC0:    DW 0
PE1:    DW 0                    ; PE0, PC0, PE1 must stay adjacent (SELPT)
CPT:    DB 0,0
EDGEBUF: DS 4,0
PFRAC:  DB 0
MC:     DB 0
PS:     DB 0
PPTR:   DW 0
DPTR:   DW 0
RIMPTR: DW 0
CLOSED: DB 1
VX:     DB 128
VY:     DB 96
PSTART: DB 0
PLANE:  DB 0
PDLANE: DB $FF
PDEAD:  DB 0
KEYS:   DB 0
MOVECOOL: DB 0
PREVDIR: DB 0
REPF:   DB 0
FIRECOOL: DB 0
LEVEL:  DB 0
LIVES:  DB 3
SCORE:  DB 0,0,0
HISCORE: DB 0,0,0
NEXTBON: DB 2
HUDDIRTY: DB 0
ESPEED: DW $0150
FLIPINT: DB 40
SPAWNINT: DB 30
TANKPROB: DB 0
FIREPROB: DB 2
CRAWLINT: DB 8
SPAWNLEFT: DB 0
SPAWNTIM: DB 0
SPZ:    DB 0
TUBECOL: DB 9
LASTF:  DB 0
RSEED:  DW $ACE1
BLINK:  DB 0
TICKCNT: DW 0
FESIZE: DB 0
FEOFF:  DB 0
FENONE: DB 0
COP:    DW 0
COCNT:  DB 0
CLANE:  DB 0
CLO:    DB 0
CHI:    DB 0
BCX:    DW 0

        INCLUDE "wrx.inc"
        INCLUDE "shapes.inc"
        INCLUDE "font.inc"
        INCLUDE "text.inc"
        INCLUDE "ptail.inc"

PROJ    EQU last+4    ; 17 x 32 projected points (1088 bytes)
        ASSERT PROJ+306 <= HSCR
; uninitialised work areas, between the line table and the stack
BSS     EQU LTAB+SCRH*2
ENEMY   EQU BSS
SHOTS   EQU ENEMY+MAXE*ESIZE
PAINTL  EQU SHOTS+MAXS*SSIZE
CBUF    EQU PAINTL+36
NUMBUF  EQU CBUF+10
SPINE   EQU NUMBUF+8
DSPINE  EQU SPINE+16
BSSEND  EQU DSPINE+16
        ASSERT BSSEND <= BSSTOP
        DISPLAY "free bytes below bitmap: ",/D,HSCR-(PROJ+306)
        DISPLAY "code ends at ",/H,last,"  PROJ at ",/H,PROJ
        IFDEF OUTNAME
        SAVEBIN OUTNAME,$4009,last-$4009
        ELSE
        SAVEBIN "zempest.p",$4009,last-$4009
        ENDIF
