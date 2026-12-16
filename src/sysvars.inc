; ZX81 system variables for a .P file ($4009-$407C), followed by the
; header of BASIC line 1 (a REM statement that holds the machine code).
; Labels dfile, vars, last, line2, line1end come from ptail.inc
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
FTAB:   DB 0,0,0, 0,1,2, 0,1,1, 1,0,2, 1,1,0, 1,2,2, 1,2,1, 2,1,2, 2,2,0
SETLIM: DB 0,4, 0,2, 1,9, 0,15, 0,3, 0,2, 0,14, 0,1, 0,1
SCORETAB: DW $0150,$0100,$0000,$0050,$0250,$0200
MASKTAB: DB $80,$40,$20,$10,$08,$04,$02,$01
        ASSERT $ == $407D
; ---- BASIC line 1: REM <machine code> ----
line1:  DB 0,1
        DW line1end-line1-4
        DB $EA                  ; REM
; machine code starts here at $4082 = 16514
