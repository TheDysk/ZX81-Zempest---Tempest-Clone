; ===========================================================================
;  PTAIL.INC - the end of the .P file.
;  Part of ZEMPEST.  (C) 2026 SIMON ROUND.  MIT licence.
;
;  Closes the REM of line 1 (the machine code), then:
;    line 2   REM (C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM  (ZX81 codes)
;    line 10  RAND USR 16514  (NXTLIN points here: runs after loading)
;    dfile    a collapsed display file: 25 newlines
;    vars     the end-of-variables marker
;    last     the end of the file (the .P is saved from $4009 to here)
;  ZX81 BASIC line format: line number (2 bytes, high first), length (2
;  bytes, low first), tokens, $76 newline. Numbers are written as text
;  followed by $7E and the 5-byte floating point value.
; ===========================================================================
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
