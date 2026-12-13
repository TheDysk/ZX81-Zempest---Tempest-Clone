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
MAXE    EQU 8                   ; enemy slots
ESIZE   EQU 8
MAXS    EQU 6                   ; player shot slots
SSIZE   EQU 5

; enemy record (copied to CBUF while processed)
CE_TYPE  EQU CBUF+0             ; 0 free, 1 flipper, 2 tanker, 3 enemy bullet
CE_LANE  EQU CBUF+1
CE_ZF    EQU CBUF+2             ; depth fraction
CE_Z     EQU CBUF+3             ; depth 0 = rim, 255 = far end
CE_TIM   EQU CBUF+4
CE_DTYPE EQU CBUF+5             ; what is currently drawn (type, lane, depth)
CE_DLANE EQU CBUF+6
CE_DD    EQU CBUF+7
; player shot record
CS_ACT   EQU CBUF+0
CS_LANE  EQU CBUF+1
CS_Z     EQU CBUF+2
CS_DD    EQU CBUF+3             ; drawn depth index, $FF = not drawn
CS_DLANE EQU CBUF+4

; ---------------------------------------------------------------------------
MAIN:   LD SP,$7FF8
        CALL WRXINIT
        CALL CLS
        CALL WRXON
        LD HL,0
        LD (HISCORE),HL
        LD (HISCORE+1),HL

; ======================= TITLE SCREEN =======================
TITLE:  CALL CLS
        LD HL,TITLECOL
        CALL SETCOLTAB
        CALL SETOR
        ; big bold title
        LD HL,$0405             ; TSY=4, TSX=5
        LD (TSX),HL
        LD HL,$0C1C             ; TY=12 TX=28
        LD (TX),HL
        LD HL,S_TITLE
        CALL PRINT
        LD HL,$0C1D
        LD (TX),HL
        LD HL,S_TITLE
        CALL PRINT
        LD HL,$0D1C
        LD (TX),HL
        LD HL,S_TITLE
        CALL PRINT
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
        LD HL,$A453             ; y=164 x=83
        LD (TX),HL
        LD HL,S_HI
        CALL PRINT
        LD HL,HISCORE
        CALL BCDSTR
        LD HL,NUMBUF
        CALL PRINT
        LD HL,$AE2F             ; y=174 x=47
        LD DE,S_COL
        LD A,(CHROMA)
        OR A
        JR NZ,TI1
        LD HL,$AE3E             ; y=174 x=62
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
TW1:    LD B,22
TW2:    PUSH BC
        LD B,1
        CALL DELAYF
        POP BC
        CALL GETKEYS
        AND 1
        JR NZ,NEWGAME
        CALL KEYCODE
        CP K_S
        JP Z,SETTINGS
        DJNZ TW2
        LD HL,$0202
        LD (TSX),HL
        LD HL,$7A0E
        LD (TX),HL
        LD HL,S_PRESS
        CALL PRINT
        JR TW1

; ======================= NEW GAME =======================
NEWGAME:
        LD HL,(FRAMES)
        LD A,H
        OR L
        JR NZ,NG1
        INC HL
NG1:    LD (RSEED),HL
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

NEXTLEVEL:
        CALL SETUPLEVEL
        CALL LEVELINTRO

RESTART:
        CALL CLS
        LD A,(TUBECOL)
        LD B,1
        LD C,23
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
        XOR A
        LD (PDEAD),A
        LD (MOVECOOL),A
        LD (PREVDIR),A
        LD (FIRECOOL),A
        LD A,3
        LD (HUDDIRTY),A
        LD A,40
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
        CALL INPUT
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
        ; ---- level cleared ----
        CALL WARP
        LD DE,$0000
        LD A,(LEVEL)
        INC A
        CP 99
        JR C,LV1
        LD A,98
LV1:    LD (LEVEL),A
        JP NEXTLEVEL

; ---- player caught ----
DIED:   CALL BURST
        ; enemies still alive come back later
        LD HL,ENEMY
        LD B,MAXE
        LD C,0
DI1:    LD A,(HL)
        CP 1
        JR Z,DI2
        CP 2
        JR NZ,DI3
DI2:    INC C
DI3:    LD DE,ESIZE
        ADD HL,DE
        DJNZ DI1
        LD A,(SPAWNLEFT)
        ADD A,C
        LD (SPAWNLEFT),A
        LD HL,LIVES
        DEC (HL)
        JP NZ,RESTART

; ======================= GAME OVER =======================
GAMEOVER:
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
;  SETTINGS SCREEN  (S from the title screen; S again to return)
; ===========================================================================
SETTINGS:
        CALL CLS
        LD HL,SETCOL
        CALL SETCOLTAB
        CALL SETOR
        LD HL,$0404
        LD (TSX),HL
        LD HL,$0624             ; y=6 x=36
        LD (TX),HL
        LD HL,S_SETTINGS
        CALL PRINT
        LD HL,S_SETLIST
        CALL PRINTLIST
        LD B,0
SEW0:    PUSH BC
        CALL DRAWVAL
        POP BC
        INC B
        LD A,B
        CP 6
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
        LD B,5
        CP K_6
        JR Z,SEW1
        SUB K_1
        JR C,SEWLP
        CP 5
        JR NC,SEWLP
        LD B,A                  ; B = setting 0..5
SEW1:    PUSH BC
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
        RET

; redraw the value of setting B
DRAWVAL:
        LD A,B
        ADD A,A
        ADD A,A
        LD C,A
        ADD A,A
        ADD A,A
        ADD A,C                 ; *20
        ADD A,44
        LD (TY),A
        ; clear x 160..255 for 16 rows
        PUSH BC
        LD E,A
        LD D,160
        CALL PIXADDR
        LD C,16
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
        CALL PRDEC2
        JP SETXOR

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
        LD DE,$0200
        ADD HL,DE
        LD A,H
        CP 5
        JR C,SL1
        LD HL,$0500
SL1:    CALL SPDSCALE
        LD (ESPEED),HL
        LD HL,$0500
        CALL SPDSCALE
        LD (BULSPD),HL
        ; flip interval = max(10, 46-2L)
        LD A,C
        ADD A,A
        LD B,A
        LD A,46
        SUB B
        JR C,SL2a
        CP 10
        JR NC,SL2
SL2a:   LD A,10
SL2:    LD (FLIPINT),A
        ; spawn interval = max(8, 34-2L)
        LD A,34
        SUB B
        JR C,SL3a
        CP 8
        JR NC,SL3
SL3a:   LD A,8
SL3:    LD (SPAWNINT),A
        ; tanker chance = min(100, (L-1)*10), none on level 1
        LD A,C
        OR A
        JR Z,SL4
        DEC A
        CP 10
        JR C,SL4b
        LD A,10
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
        ; rim crawl interval = max(3, 10-L/2)
        LD A,C
        SRL A
        LD B,A
        LD A,14
        SUB B
        JR C,SL6a
        CP 5
        JR NC,SL6
SL6a:   LD A,5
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
        CALL SETXOR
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
        LD L,A
        LD H,0
        ADD HL,HL
        LD D,H
        LD E,L                  ; 2a
        ADD HL,HL
        LD B,H
        LD C,L                  ; 4a
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL               ; 32a
        ADD HL,BC
        ADD HL,DE               ; 38a
        LD DE,SHAPES
        ADD HL,DE
        LD A,(HL)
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
        LD (RIMPTR),HL
        LD HL,PROJ
        LD (PPTR),HL
        LD HL,DSCALE
        LD (DPTR),HL
        LD C,32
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
; D = depth 0..31, E = edge point 0..16 -> HL = address in PROJ
PTADDR: LD L,D
        LD H,0
        ADD HL,HL
        LD B,H
        LD C,L                  ; 2d
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL
        ADD HL,HL               ; 32d
        ADD HL,BC               ; 34d
        LD A,E
        ADD A,A
        LD C,A
        LD B,0
        ADD HL,BC
        LD BC,PROJ
        ADD HL,BC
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
FTAB:   DB 0,0,0, 0,1,2, 0,1,1, 1,0,2, 1,1,0, 1,2,2, 1,2,1, 2,1,2, 2,2,0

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
DOOUT:  SUB 4                   ; outward: P = 2*P(d) - P(d+k)
        LD (OK),A
        XOR A
        CALL OBJPT
        LD A,B
        LD (OX0),A
        LD A,C
        LD (OY0),A
        LD A,(OK)
        CALL OBJPT
        PUSH BC
        LD E,B
        LD A,(OX0)
        CALL REFL
        LD (OX0),A
        POP BC
        LD E,C
        LD A,(OY0)
        CALL REFL
        CP 10                   ; keep clear of the score line
        JR NC,DOY1
        LD A,10
DOY1:   CP 192
        JR C,DOY2
        LD A,191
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
        JR DO1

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

; A = rim coordinate, E = inner coordinate
; -> A = A + (A - E)/2 = (3A - E)/2, clamped to 0..255
REFL:   LD L,A
        LD H,0
        LD C,L
        LD B,H
        ADD HL,HL
        ADD HL,BC               ; 3A
        LD D,0
        OR A
        SBC HL,DE
        SRA H
        RR L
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
        LD D,31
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
        LD D,31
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
        CP 192
        RET NC
        LD A,(LY1)
        CP 192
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
        ADD A,HSCR/256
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
        LD L,A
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
MASKTAB: DB $80,$40,$20,$10,$08,$04,$02,$01

CLS:    LD HL,HSCR
        LD DE,HSCR+1
        LD BC,6143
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
        CALL PCHAR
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
        ADD HL,HL
        LD DE,FONTTAB
        ADD HL,DE
        LD E,(HL)
        INC HL
        LD D,(HL)
        LD A,D
        OR E
        JR Z,PCADV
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
        BIT 1,B
        JR NZ,HUDFULL
        ; score only: clear x 0..39 of rows 0..7
        LD HL,HSCR
        LD C,8
HS1:    LD B,5
        PUSH HL
HS2:    LD (HL),0
        INC HL
        DJNZ HS2
        POP HL
        LD DE,32
        ADD HL,DE
        DEC C
        JR NZ,HS1
        CALL SETOR
        LD HL,$0101
        LD (TSX),HL
        LD HL,$0104
        LD (TX),HL
        LD HL,SCORE
        CALL BCDSTR
        LD HL,NUMBUF
        CALL PRINT
        JP SETXOR
HUDFULL:
        LD HL,HSCR
        LD DE,HSCR+1
        LD BC,32*10-1
        LD (HL),0
        LDIR
        CALL SETOR
        LD HL,$0101
        LD (TSX),HL
        LD HL,$0104
        LD (TX),HL
        LD HL,SCORE
        CALL BCDSTR
        LD HL,NUMBUF
        CALL PRINT
        LD HL,$0164
        LD (TX),HL
        LD HL,S_LV
        CALL PRINT
        LD A,(LEVEL)
        INC A
        CALL PRDEC2
        ; spare lives as little claws (top right)
        LD A,(LIVES)
        DEC A
        JR Z,HU9
        CP 7
        JR C,HU1
        LD A,7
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
        LD A,(LAST_K+1)
        CPL
        RRCA
        AND 7
        RET

INPUT:  CALL GETKEYS
        LD (KEYS),A
        AND 6
        LD B,A
        LD A,(PREVDIR)
        CP B
        LD A,B
        LD (PREVDIR),A
        JR Z,IN0
        ; new press (or change of direction): move one lane now
        OR A
        JR Z,IN3
        LD A,(RDELAY)
        LD C,A
        JR INMV
IN0:    OR A
        JR Z,IN3                ; nothing held
        ; key held: auto-repeat when FRAMES reaches REPF
        LD A,(FRAMES)
        LD HL,REPF
        SUB (HL)
        JR Z,IN1
        BIT 7,A
        JR Z,IN3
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
        LD A,3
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
        ADD A,14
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
        CP 191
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
        OR A
        RET Z
        CP 3
        JP Z,UEBUL
        CP 2
        JP Z,UETANK
        ; flipper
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
UF1:    LD A,(CE_LANE)
        CALL NEXTLANE
        LD (CE_LANE),A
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
        JR Z,UFGRAB             ; it has sat in your lane a whole step: grabbed
        CALL TOWARD
        LD A,C
        OR A
        RET Z
        LD A,(CE_LANE)
        CALL NEXTLANE
        LD (CE_LANE),A
        RET
UFGRAB: LD A,1
        LD (PDEAD),A
        RET

UETANK: LD HL,(ESPEED)
        SRL H
        RR L
        CALL MOVEZ
        LD A,(CE_Z)
        OR A
        RET NZ
        ; reached the rim: split into two flippers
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

; depth -= HL (8.8), clamped at 0
MOVEZ:  EX DE,HL
        LD HL,(CE_ZF)
        OR A
        SBC HL,DE
        JR NC,MZ1
        LD HL,0
MZ1:    LD (CE_ZF),HL
        RET

; spawn enemy: B = type, A = lane, (SPZ) = depth.  Carry set if no room.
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
        OR A
        RET

; ---- wave spawner ----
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
        LD B,1
        CP (HL)
        JR NC,SPW1
        LD B,2
SPW1:   CALL RND
        AND 15
        IFDEF TESTLANE
        LD A,(PLANE)
        ENDIF
        CALL SPAWNE
        RET C
        LD HL,SPAWNLEFT
        DEC (HL)
        RET

; ---- enemy draw (erase old image, draw new) ----
DRAWE1: LD A,(CE_TYPE)
        OR A
        LD B,$FF
        JR Z,DE2
        LD A,(CE_Z)
        RRCA
        RRCA
        RRCA
        AND 31
        CP 30
        JR C,DE1
        LD A,29
DE1:    LD B,A
DE2:    LD A,(CE_DTYPE)
        LD HL,CE_TYPE
        CP (HL)
        JR NZ,DECHG
        OR A
        RET Z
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
        LD A,(CE_DTYPE)
        OR A
        JR Z,DE3
        CALL ESCRIPT
        LD A,(CE_DD)
        LD B,A
        LD A,(CE_DLANE)
        CALL DRAWOBJ
DE3:    POP BC
        LD A,(CE_TYPE)
        LD (CE_DTYPE),A
        OR A
        RET Z
        LD A,B
        LD (CE_DD),A
        LD A,(CE_LANE)
        LD (CE_DLANE),A
        LD A,(CE_TYPE)
        CALL ESCRIPT
        LD A,(CE_DD)
        LD B,A
        LD A,(CE_LANE)
        JP DRAWOBJ

ESCRIPT:
        LD HL,SC_FLIP
        CP 1
        RET Z
        LD HL,SC_TANK
        CP 2
        RET Z
        LD HL,SC_BUL
        RET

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
        SUB 14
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
CLNEXT: LD HL,(COP)
        LD DE,SSIZE
        ADD HL,DE
        LD (COP),HL
        LD HL,COCNT
        DEC (HL)
        JR NZ,CL1
        RET

; HL -> enemy record that was hit
HITENEMY:
        LD A,(HL)
        CP 1
        JR Z,HFLIP
        CP 2
        JR Z,HTANK
        LD (HL),0               ; bullet
        RET
HFLIP:  LD (HL),0
        LD DE,$0150
        JP ADDSC
HTANK:  LD (HL),1               ; tanker becomes a flipper...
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

; box around an enemy: lane E, depths D..D+2
EBOX:   CALL BOXINIT
        LD A,D
        ADD A,2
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

; box around the claw on lane E: rim edges and points outside them
CBOX:   CALL BOXINIT
        LD D,0
        PUSH DE
        CALL PTADDR
        LD (OPTR),HL
        CALL BOX2
        POP DE
        LD D,3
        CALL PTADDR             ; HL -> inner edge points
        LD DE,(OPTR)            ; DE -> rim edge points
        LD B,2
CB1:    PUSH BC
        PUSH HL
        PUSH DE
        LD A,(HL)
        LD (TIX),A              ; inner x
        INC HL
        LD A,(HL)
        LD (TIY),A              ; inner y
        LD A,(DE)
        LD (TRX),A              ; rim x
        INC DE
        LD A,(DE)
        LD (TRY),A              ; rim y
        LD A,(TIX)
        LD E,A
        LD A,(TRX)
        CALL REFL
        LD (OX0),A
        LD A,(TIY)
        LD E,A
        LD A,(TRY)
        CALL REFL
        CP 10
        JR NC,CB2
        LD A,10
CB2:    LD C,A
        LD A,(OX0)
        LD B,A
        CALL BOXPT
        POP DE
        POP HL
        INC HL
        INC HL
        INC DE
        INC DE
        POP BC
        DJNZ CB1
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
        CP 24
        JR C,PB3
        LD A,23
        LD (BY1),A
PB3:    POP AF
        CALL FILLBOX
        LD A,(NPAINT)
        CP 10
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
        LD D,0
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
        CP 192
        JR C,BU3
        LD A,191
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

; dive down the tube at the end of a level
WARP:   LD A,(PLANE)
        LD B,0
        LD HL,SC_CLAW
        CALL DRAWOBJ            ; remove claw
        LD B,0
WA1:    PUSH BC
        LD A,(PLANE)
        LD HL,SC_CLAW
        CALL DRAWOBJ
        LD B,1
        CALL DELAYF
        POP BC
        PUSH BC
        LD A,(PLANE)
        LD HL,SC_CLAW
        CALL DRAWOBJ
        POP BC
        INC B
        LD A,B
        CP 30
        JR NZ,WA1
        RET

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
        CP 24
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
SC_CLAW:  M 1,0 : L 0,7 : L 4,5 : L 8,7 : L 7,0 : M 2,6 : L 4,7 : L 6,6 : DB $FF
SC_FLIP:  M 1,0 : L 7,2 : L 7,0 : L 1,2 : L 1,0 : DB $FF
SC_TANK:  M 4,0 : L 7,1 : L 4,2 : L 1,1 : L 4,0 : L 4,2 : DB $FF
SC_BUL:   M 3,0 : L 5,1 : M 5,0 : L 3,1 : DB $FF

BURSTTAB: DB 0,-22, 15,-15, 22,0, 15,15, 0,22, -15,15, -22,0, -15,-15

; ink colour for each cycle of 16 levels (Chroma81 colour numbers)
COLTAB:   DB 9,10,14,13,12,11,15,9

TITLECOL: DB 10,14,12,13,9,11        ; title bands (rainbow)
          DB 15,15,15,15,15,15,15,15 ; instructions
          DB 14,14,14,14             ; press space
          DB 13,13                   ; info lines
          DB 14,12                   ; high score, mode
          DB 12,15                   ; mode, copyright

S_TITLE:  DB "ZEMPEST",0
S_PRESS:  DB "PRESS SPACE TO PLAY",0
S_INST:   DB 54,40,2,2,"Z  ROTATE LEFT",0
          DB 76,40,2,2,"X  ROTATE RIGHT",0
          DB 98,40,2,2,"SPACE  FIRE",0
          DB 144,20,1,1,"SHOOT EVERYTHING THAT CLIMBS THE WEB",0
          DB 154,68,1,1,"PRESS S FOR SETTINGS",0
          DB 184,68,1,1,"(C) 2026 SIMON ROUND",0
          DB $FF
S_COL:    DB "WRX HI-RES  CHROMA81 COLOUR",0
S_MONO:   DB "WRX HI-RES  MONOCHROME",0
S_HI:     DB "HI-SCORE ",0
S_GAMEOVER: DB "GAME OVER",0
S_SCORE:  DB "SCORE ",0
S_NEWHI:  DB "NEW HIGH SCORE!",0
S_LEVEL:  DB "LEVEL ",0
S_LV:     DB "LEVEL ",0

; ---- settings ----
SET_SPD:  DB 2                  ; 0 very slow .. 4 very fast
SET_ENM:  DB 1                  ; 0 fewer, 1 normal, 2 more
SET_LIV:  DB 3                  ; 1..9
SET_WEB:  DB 0                  ; starting web 0..15
SET_FIRE: DB 2                  ; 0 off, 1 low, 2 normal, 3 high
SET_REP:  DB 1                  ; key repeat 0 slow, 1 normal, 2 fast
SETLIM:   DB 0,4, 0,2, 1,9, 0,15, 0,3, 0,2
REPTAB:   DB 32,20, 24,14, 18,9 ; key repeat delay, rate (frames)
RDELAY:   DB 24
RRATE:    DB 14
BULSPD:   DW $0500
LASTKC:   DB $FF
VALTABS:  DW V_SPD,V_ENM,0,0,V_FIRE,V_REP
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
          DB 44,8,2,2,"1 SPEED",0
          DB 64,8,2,2,"2 ENEMIES",0
          DB 84,8,2,2,"3 LIVES",0
          DB 104,8,2,2,"4 START WEB",0
          DB 124,8,2,2,"5 ENEMY FIRE",0
          DB 144,8,2,2,"6 KEY REPEAT",0
          DB 170,29,1,1,"PRESS 1-6 TO CHANGE  S TO RETURN",0
          DB 182,26,1,1,"SPEED AND ENEMIES AFFECT EVERY WAVE",0
          DB $FF
SETCOL:   DB 13,13,13,13             ; heading
          DB 15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15   ; options
          DB 14,14,14                ; help

; colours: flipper red, tanker magenta, enemy bullet white (claw is yellow)
ENEMYCOL: DB 10,11,15
COLDIRTY: DB 0
COLTICK:  DB 0
NPAINT:   DB 0
PAINTL:   DS 40,0
BX0:      DB 0              ; box: BX0,BY0,BX1,BY1 adjacent
BY0:      DB 0
BX1:      DB 0
BY1:      DB 0
BTMP:     DB 0,0
FCOL:     DB 0
OPTR:     DW 0
TIX:      DB 0
TIY:      DB 0
TRX:      DB 0
TRY:      DB 0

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
NUMBUF: DS 8,0
CBUF:   DS 8,0
ENEMY:  DS MAXE*ESIZE,0
SHOTS:  DS MAXS*SSIZE,0

        INCLUDE "wrx.inc"
        INCLUDE "shapes.inc"
        INCLUDE "font.inc"
        INCLUDE "ptail.inc"

PROJ    EQU (last+$FF)&$FF00    ; 17 x 32 projected points (1088 bytes)
        ASSERT PROJ+1088 <= HSCR
        DISPLAY "code ends at ",/H,last,"  PROJ at ",/H,PROJ
        IFDEF OUTNAME
        SAVEBIN OUTNAME,$4009,last-$4009
        ELSE
        SAVEBIN "zempest.p",$4009,last-$4009
        ENDIF
