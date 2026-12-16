; ===========================================================================
;  SYSVARS.INC - the start of the .P file.
;  Part of ZEMPEST.  (C) 2026 SIMON ROUND.  MIT licence.
;
;  A .P file is a copy of memory from $4009 to the end of the BASIC
;  variables. It starts with the ZX81 system variables ($4009-$407C), then
;  the BASIC program. Key values here:
;    D_FILE    a collapsed display file (the game never uses it)
;    NXTLIN    line 10, so the program runs itself after loading
;    FRAMES    $FFFF: counts down every frame; the game times itself by it
;    CDFLAG    $40: SLOW mode, so the ROM keeps the display (NMI) running
;    MARGIN    55 lines (50 Hz); the game sets it again from the settings
;  The printer buffer and calculator memory ($403C-$407C) are not used by
;  the game, so they hold four of its tables (an ASSERT checks they fit).
;  Then comes the header of BASIC line 1, a REM that holds the machine code
;  from $4082 (16514). Labels dfile, vars, last, line2 and line1end are
;  defined in ptail.inc.
; ===========================================================================
VERSN   DB 0
E_PPC   DW 2
D_FILE  DW dfile
DF_CC   DW dfile+1
VARS    DW vars
DEST    DW 0
E_LINE  DW last
CH_ADD  DW last-1
X_PTR   DW 0
STKBOT  DW last
STKEND  DW last
BERG    DB 0
MEM     DW MEMBOT
        DB 0
DF_SZ   DB 2
S_TOP   DW 2
LAST_K  DW $FFFF
DB_ST   DB $FF
MARGIN  DB 55
NXTLIN  DW line2
OLDPPC  DW 0
FLAGX   DB 0
STRLEN  DW 0
T_ADDR  DW $0C8D
SEED    DW 0
FRAMES  DW $FFFF
COORDS  DW 0
PR_CC   DB $BC
S_POSN  DB 33,24
CDFLAG  DB $40
; The printer buffer, calculator memory and spare bytes ($403C-$407C,
; 65 bytes) are not used by the game, so they hold some of its tables.
PRBUFF
MEMBOT  EQU $405D
; LANEPT: for each across position 0-8: base point, target point, shift
; (points: 0 = left edge, 1 = lane centre, 2 = right edge)
FTAB:   DB 0,0,0, 0,1,2, 0,1,1, 1,0,2, 1,1,0, 1,2,2, 1,2,1, 2,1,2, 2,2,0
; settings 1-8: lowest and highest value (the ninth pair is no longer used)
SETLIM: DB 0,4, 0,2, 1,9, 0,15, 0,3, 0,2, 0,14, 0,1, 0,1
; points (BCD) for enemy types 1-6
SCORETAB: DW $0150,$0100,$0000,$0050,$0250,$0200
; pixel mask for x AND 7
MASKTAB: DB $80,$40,$20,$10,$08,$04,$02,$01
        ASSERT $ == $407D
; ---- BASIC line 1: REM <machine code> ----
line1:  DB 0,1
        DW line1end-line1-4
        DB $EA                  ; REM
; machine code starts here at $4082 = 16514
