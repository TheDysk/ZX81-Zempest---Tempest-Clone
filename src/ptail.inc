; end of REM line, line 2 copyright REM, autorun line 10 (RAND USR 16514),
; display file, variables
        DB $76
line1end:
lineC:  DB 0,2
        DW lineCend-lineC-4
        DB $EA                          ; REM
        DB $10,$28,$11,$00,$1E,$1C,$1E,$22,$00,$38,$2E,$32,$34,$33,$00,$37,$34,$3A,$33,$29,$00,$16,$00,$39,$2D,$2A,$29,$3E,$38,$30,$00,$26,$39,$00,$2C,$32,$26,$2E,$31,$1B,$28,$34,$32  ; (C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM
        DB $76
lineCend:
line2:  DB 0,10
        DW line2end-line2-4
        DB $F9,$D4                      ; RAND USR
        DB $1D,$22,$21,$1D,$20          ; "16514"
        DB $7E,$8F,$01,$04,$00,$00      ; number 16514
        DB $76
line2end:
dfile:  BLOCK 25,$76                    ; collapsed display file
vars:   DB $80
last:
