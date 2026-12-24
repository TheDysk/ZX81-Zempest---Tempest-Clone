# CLAUDE.md — Zempest

Zempest is an original vector tube shooter for the Sinclair ZX81, written in Z80
assembly. It uses WRX hi-res (256×176) graphics and optional Chroma81 colour, and runs
in 16K RAM. Optional AY sound effects (setting 9, off by default) go to the ZON X ports. Its webs, vector font, enemies (bowtie,
carrier, driller, roller, sparker) and all text are its own; keep new content original.
(C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM

## Build

```
cd src
python3 gen_shapes.py      # only if the web shapes change   -> shapes.inc
python3 gen_font.py        # only if the vector font changes  -> font.inc
python3 gen_text.py        # only if the instruction pages change -> text.inc
sjasmplus zempest.asm      # -> zempest.p (autorunning .P file)
```

- The assembler is [sjasmplus](https://github.com/z00m128/sjasmplus). It builds with
  `make USE_LUA=0`.
- The build prints `free bytes below bitmap: n`. It must finish with 0 errors and
  0 warnings. **Memory is full** (5 bytes free since sound was added). See "Memory budget"
  below before adding anything.
- An `ASSERT` checks that the projection table still fits below the bitmap (`HSCR`).
- Debug defines:
  - `-DSTARTLV=n` starts at level n+1.
  - `-DTESTLANE` spawns enemies in the player's lane.
  - `-DTICKS` counts game updates in `TICKCNT`.
  - `-DOUTNAME='"x.p"'` sets the output file name.

## Files

`SOURCE_GUIDE.md` explains the code and indexes every routine. Every routine in
`zempest.asm` / `wrx.inc` has a header (purpose, In, Out, Uses); keep these up to
date when changing code. Comment-only edits must leave `zempest.p` byte-identical.

| File | Contents |
|---|---|
| `zempest.asm` | All game code and data. Includes the files below. |
| `wrx.inc` | WRX display driver (`HSCR`, `LBUFS`, `LTAB` addresses are defined here), line buffers, Chroma81 detection and colour bands (`SETBANDS`, `SETALL`) |
| `sysvars.inc` | ZX81 system variables ($4009–$407C) and the header of BASIC line 1. The printer buffer and calculator memory ($403C–$407C) hold `FTAB`, `SETLIM`, `SCORETAB` and `MASKTAB` (an `ASSERT` checks they fit exactly) |
| `ptail.inc` | End of the BASIC program, collapsed display file, `VARS`, and the `last` label |
| `shapes.inc` | Generated: 16 webs (15 stored as half-shapes, mirrored by `SETUPSHAPE`), plus the `DSCALE` table for depths 0,4..32 |
| `font.inc` | Generated: stroke font. `FONTTAB` holds 1 byte per character 32–90 = glyph offset/2 from `GLYPHS` |
| `text.inc` | Generated: instruction pages (`PAGES`) and the word dictionary (`DICT`/`DICTW`). Bytes $80+n in any string printed by `PRINT` expand to dictionary word n |

BASIC listing (keep it this way):

- Line 1: `REM` holding the machine code, which starts at $4082 = 16514.
- Line 2: `REM (C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM`, stored in ZX81 character codes.
- Line 10: `RAND USR 16514`. `NXTLIN` points at this line so the program autoruns.

The first instruction at $4082 must stay `JP MAIN`. Include files go **after** the
main code.

## Hard rules (break these and the display crashes)

- **Never use `IX`.** It holds the display hook (`HR` or `HRNEXT`), which the ROM
  NMI handler jumps through.
- **Never change `IY`.** It must stay $4000, because the ROM display code uses it.
- **Never use `AF'` or `EX AF,AF'`.** The NMI uses it as its line counter.
- **No `HALT`.** And never read port $FE (or any port with A0 = 0) from game code:
  that starts VSYNC. Read keys from `LAST_K` ($4025) instead, through `GETKEYS`.
- **WRX line timing is exactly 207 T-states.** The line loop (`HR1`…`JP NZ,HR1`) plus
  the line buffer (`LD R,A`, 32 NOPs, `JP (IX)`) must add up to 207. Don't edit it
  without recounting.
- **Line buffers must contain only opcode fetches,** with no instruction that reads
  operand bytes. They execute at +$8000, where Chroma81 RAM would answer operand
  reads.
- **Bitmap rows are 32 bytes and 32-byte aligned.** `HSCR` is calculated in `wrx.inc` and must be a multiple of 32; `PIXADDR` adds it as a 16-bit value. The low 7 bits
  of `R` must not wrap within a row.
- **Every `y` sent to `LINE`/`PIXADDR` must be below `SCRH` (176).** `LINE` already
  ignores lines that go off the bottom. Writing past the bitmap corrupts the line
  buffers.
- **`GETKEYS` and `KEYCODE` both clobber `BC` (and `HL`).** Any loop that counts in `B`
  around them must push and pop it. This caused two bugs: the title stopped
  blinking, and SPACE stopped starting the game.
- **Keep rows 0–9 clear of game graphics.** That is the score line, which is cleared
  and redrawn. Outward claw points are clamped to y ≥ 10.

## Memory map (16K, RAMTOP $8000)

`wrx.inc` lays out everything above the code from the top down. Change `SCRH`,
`BSSTOP` or `BSSSIZE` and the rest follows.

| Address | Contents |
|---|---|
| $4009 | System variables. $403C–$407C hold small tables (see `sysvars.inc`) |
| $4082 | Code and data, in the REM line |
| `PROJ` = last+4 | Projected rim points at depths 0,4..32: 17 points × 9 levels × 2 bytes |
| `HSCR` ($6440) | Bitmap, `SCRH` (176) rows × 32 bytes |
| `LBUFS` | 22 line buffers × 36 bytes. Chroma81 attributes at buffer+$8000+2 |
| `LTAB` | 176 return addresses (SP points here during the picture) |
| `BSS` | Work areas: ENEMY (8 × 10 bytes), SHOTS, PAINTL, CBUF, NUMBUF, SPINE, DSPINE |
| `BSSTOP` ($7FB4) up to $7FFE | Stack. The deepest use measured was 48 bytes (with sound on too); keep at least 70 |

## Memory budget

The game fills 16K. To make room, these steps were taken, roughly biggest first:

- The picture is 176 lines instead of 192.
- The depth table stores every 4th depth and interpolates the others (`PTADDR`).
- Symmetrical webs are stored as halves.
- The instruction text is dictionary-compressed.
- Small tables live in the printer buffer.
- The font index uses 1 byte per character.
- The stack reserve was cut to 74 bytes.
- Adding sound (about 238 bytes) also removed the unused `MOVECOOL` and shortened the
  settings footer. `-DTICKS` builds use a shorter `S_NEWHI` to make room for the counter.

If you need more room, the next candidates are:

- run all other strings through the `gen_text.py` dictionary;
- store the settings value strings without pointer tables;
- compute the settings list layout instead of storing a header for each line;
- trim instruction text.

Avoid growing `BSSSIZE`: every 32 bytes there moves `HSCR` down by 32.

## Sound

- `SET_SND` (setting 9) is **0 by default**. While it is 0, `SFX` and `SNDSTEP` return
  at once and nothing is written to any port. Keep it that way: users without an AY
  interface must not get port writes.
- `AYW` writes AY register A = E to both ZON X port pairs, $CF/$0F then $DF/$1F
  (ZON X-81, ZXpand+ and MrX answer to the first pair, ZON X to the second; the SD81
  Booster and OpenSpand to both).
- Two voices: `VOICE0` (tone, channel A) and `VOICE1` (noise, channel B), each 3 bytes:
  pitch p, sweep, frames left. Tone period = p×4, noise period = p/8, volume =
  min(15, 2 × frames left), so every effect fades out by itself. Mixer = %00101110.
- `SFX` (A = `FX_` number) starts an effect: it keeps HL only. `SFXTAB` holds 3 bytes per
  effect; effects numbered from `FX_HIT` on use the noise voice.
- `SNDSTEP` is called by `WAITF`, by every frame of `DELAYF` and by the pause loop. It
  steps the voices by the frames passed since its last call (`SNDF`, from `FRAMES`) and
  writes the registers, so effects last the same time however busy the game is. It
  keeps BC only. Never call it from the display routine: delays there move the VSYNC.
- Effects are started in `INPUT` (shot), `COLLIDE` (`CLHIT`, enemy or spine hit),
  `ZAPPER`, `BONUSCHK` (extra life), `WARP` (dive) and `BURST` (explosion: wail and
  rumble). The demo plays them too.
- Test sound with `AOFILE=/tmp/x.raw python3 emu.py ...`: ZEsarUX writes 8-bit
  unsigned mono at 15600 Hz, so a silent file means no sound was produced.

## How the game works

- **Main loop.** `GAMELOOP` waits for 2 frames (`WAITF`), then:
  - in a demo, any key or the `DEMOT` timer ends it (`ENDDEMO`);
  - otherwise it checks H (`PAUSE`) and Q (quit, which goes to `GAMEOVER`).

  Then it runs `INPUT` (the zapper on SHIFT, `MOVECLAW`, fire), then the shots pass
  (`UDS1`), `COLLIDE` (enemies, then spines), the enemies pass (`UDE1`), `SPAWN`,
  `DRAWSPINES`, `DRAWCLAW`, `COLOURS`, `BONUSCHK` and `DRAWHUD`. A cleared web calls
  `WARP` (the dive: steerable; carry set means a spine was hit), then adds the web
  bonus.
- **Object records** are copied into `CBUF` by `FOREACH`, processed using the `CE_*`
  or `CS_*` names, then copied back. Empty records that aren't on screen are skipped.
  - Enemy record (10 bytes): type, lane, zf, z, timer, dtype, dlane, dd, flip,
    dflip. Types: 1 bowtie, 2 carrier, 3 bullet, 4 driller, 5 roller, 6 sparker.
  - The look type drawn (`dtype`) is 7 for a sparker that is sparking. `CE_FLIP` is
    the bowtie flip phase (bits 0–1, bit 7 = leftwards), the driller's state, the
    roller's direction, or the sparker's sparking flag. `SPAWN` sets each type's
    extra state using the record pointer `SPAWNE` returns.
  - Shot record (5 bytes): active, lane, z, dd, dlane.
- **Depth** z runs from 0 (rim) to 255 (far end). The drawing depth index is z>>3,
  from 0 to 31.
- **Drawing.**
  - The web is drawn once in OR mode.
  - Moving objects use XOR mode: erase by redrawing with the old (dtype, dlane, dd),
    and only when something changed.
  - `SETOR` and `SETXOR` patch the plot opcode inside `LINE`. Leave it on XOR during
    play.
- **Object scripts** (`SC_*`, macros `M`/`L`) use one byte per point: pen-up bit,
  position across the lane (0–8, in eighths), and depth offset 0–4. Depth offsets
  5–7 mean "outward by k = 1–3" and are used for the claw, which sits outside the rim.
  `DOOUT` takes the rim point and moves it at right angles to that lane's stretch of
  rim, (y0-y1, x1-x0). It scales that direction so its longer side is 9–17 pixels
  (`DMAX`, then doubling or halving), then adds k/4 of it (`SCK`, `ADDCLAMP`). So the
  claw keeps its size on short, steep or corner lanes.
  - This only works if every web's outline winds the same way: lane numbers increase
    left to right along the bottom, and the outline never crosses itself.
    `gen_shapes.py` keeps to that. Infinity is drawn as two lobes joined by a waist
    for this reason.
- **`DRAWENT`** draws any enemy from (lane, depth, look, flip). It uses `SCRTAB` for
  the scripts, and `SC_FLIPR`/`SC_FLIPL` for the two mid-flip frames (the second one
  in the neighbouring lane). A sparking sparker also gets `SC_SPARK` at depth 0.
- **Spines.** `SPINE[lane]` is the top depth of the spine (255 = none). It covers
  that depth to the far end. `DSPINE` is what is drawn. Shots shorten a spine by 24.
- **`LANEPT`** finds a point inside a lane using `PROJ`, the lane midpoint (`MIDPT`,
  stored in `CPT`) and `FTAB`, with shifts only. There's no multiply in the hot path.
  `PE0`, `PC0` and `PE1` must stay adjacent in memory: `SELPT` indexes them as a table.
  Moving a variable between them caused a bad graphics corruption bug once.
- **Object colours** (`COLOURS`, Chroma81 only). Colour is per 8×8 cell. When any
  object is redrawn, `COLDIRTY` is set. On alternate updates, `COLOURS` puts the boxes
  it painted last time (`PAINTL`, up to 10) back to `TUBECOL`, then paints a box
  around each drawn enemy (`EBOX`, colour from `ENEMYCOL`), and then the claw
  (`CBOX`, yellow) so the claw wins overlaps. Band 0 (score line) is never painted.
  `RESTART` resets the web colours and `NPAINT`. This costs about 15% of game speed in
  colour mode and nothing in mono.
- **Levels.**
  - The web shape is `LEVEL & 15`. The colour is `COLTAB[LEVEL>>4 & 7]`.
  - `SETUPLEVEL` works out speed, flip, tanker, fire, crawl and wave-size values
    from the level number, and seeds `RSEED` from it, so each wave is repeatable.
- **Rim flippers** grab the player only when their crawl timer runs out while they
  sit in the player's lane. That gives the player one crawl step to shoot them.
- **Speed.** The display takes about 63% of the CPU and the ROM NMI and keyboard about
  12%. Play runs at about 13–20 updates per second. Profile before adding per-update
  work. Shots are drawn as 2×2 dots for speed.

## Title, instructions, demo

- On the title, `TW1`/`TW2` blink "PRESS SPACE", watch for SPACE, I and S, and count
  `IDLE` to start the demo (`DEMOGO`).
- **Demo.** `READKEYS` gives the demo's keys: it fires every update and taps towards
  the enemy nearest the rim (`TARGET`).
- **Instructions.** `INSTR` shows `PAGES` from `text.inc`. SPACE goes to the next
  page and I goes back. Lines are at most 41 characters, and at most 12 lines fit
  per page.

## Settings screen

- **S** on the title screen opens `SETTINGS`. Keys **1**–**9** step through the values
  (`NEXTSET`, with limits in `SETLIM`), and **S** returns to the title.
- Values live in `SET_SPD`, `SET_ENM`, `SET_LIV`, `SET_WEB`, `SET_FIRE`, `SET_REP`,
  `SET_POS`, `SET_HZ` and `SET_SND` (settings 1–9; they must stay in this order, as
  `NEXTSET` and `DRAWVAL` index them from `SET_SPD`).
  - `NEWGAME` reads the lives and start web.
  - `SETUPLEVEL` applies speed (`SPDSCALE` scales `ESPEED` and `BULSPD`), wave size and
    fire chance.
  - `APPLYSET` copies the key-repeat timings from `REPTAB` into `RDELAY`/`RRATE`.
- Keys other than Z, X and fire are read with `KEYCODE`, which decodes `LAST_K` into
  row*8 + column. For example: S = 9, Q = 16, 1–5 = 24–28, 9–6 = 33–36, I = 42,
  H = 52, SPACE = 56.
- Gameplay keys use `GETKEYS`, which reads columns only, with two additions:
  - 5 also counts as left, but only when it's in the 1–5 row, for cursor joysticks;
  - SHIFT is returned as bit 3, for the zapper, but only when it's the only key
    held. SHIFT+5/8 are the ZX81 cursor keys, and EightyOne sends them for the PC
    arrow keys. When SHIFT+8 counted as the zapper too, every arrow-key move fired it:
    a full-screen flash with every enemy gone, which players took for dying.
- To add a setting: add a `SET_` byte after the others, a min/max pair in `SETLIM`,
  a line in `S_SETLIST`, a value table in `VALTABS`, and a key test in `SETTINGS`.
  Check the line fits on screen (scale 2 means 12 px per character).

## Tunables

- `REPTAB`: key repeat delay and rate (in frames) for SLOW, NORMAL and FAST.
- `SETUPLEVEL` with `PROB`: when each enemy type starts appearing and how common it
  is (`TANKPROB`, `DRILLPROB`, `ROLLPROB` and `SPARKPROB` must stay in that order).
- Sparker timings: in `UESPARK`, 50 updates quiet, 14 sparking, and the first 4 harmless.
- Web bonus: `LVB` in `GAMELOOP`.
- Demo: starts after 45 title blinks (`IDLE`) and runs for `DEMOLEN` frames (2250 = 45 s at 50 Hz). `DEMOT` holds the `FRAMES` value at which it ends. Deaths in the demo restart the web without losing a life.
- Pace, all per game update (about 13–20 updates per second at real speed):
  - `SETUPLEVEL`: enemy speed $0300 + 16 per level (max $0700), then scaled by the
    Speed setting; bullet speed $0700; flip interval 32-2L (min 8); spawn interval
    22-2L (min 6); rim crawl interval 10-L/2 (min 4).
  - Player shots move 20 depth units per update (the `ADD A,20` in `UPDS1` and the
    `SUB 20` in `COLLIDE` go together).
  - Fire cool-down: 2 updates. Dive: 12 depth units per update.
  - Rollers move sideways every 5 updates. Sparkers are quiet for 36 updates and
    spark for 11, of which the first 3 are harmless.
  - Always test pace with the emulator at 1× speed.
- `SETUPLEVEL`: difficulty formulas.
- `COLTAB`: colour for each 16-level cycle.
- `ENEMYCOL`: flipper, tanker and bullet colours. The claw colour is the `LD A,14` at the end of `COLOURS`.
- `TITLECOL`: colour of each title band.
- Picture position: `SET_POS` (settings 7) picks how many of the 14 NOPs before
  `HRSLE` in `HR` run. The default of 6 matches the original centring.
  `APPLYSET` writes the jump at `HRJP`.
- 50/60 Hz: `SET_HZ` sets `MARGIN` to 55 or 31, plus (192-`SCRH`)/2.
- Shot speed: the `ADD A,14` in `UPDS1`, and the matching `SUB 14` in `COLLIDE`.
  Change both together.
- `gen_shapes.py`:
  - Each web's comment in `shapes.inc` gives its thinnest lane in pixels (`thinnest()`).
    Keep it above about 5, or the lanes look like slivers.
  - For steps, W and broken V, the vanishing point is chosen by search to make
    their lanes as wide as possible.
  - `shrink()` keeps the rims inside x 14–242 and y 26–179, which leaves room for the
    outward claw. The asserts enforce this.
  - `FAR` sets the size of the far end of the tube.

## Conventions and gotchas

- Text is plain ASCII in `DB "..."`, covering space, 0–9, A–Z and `-.:!/()`. S and 5 are drawn differently (S has rounded corners); keep them distinct. Drawn
  text is uppercase only. ZX81 BASIC text such as the line 2 REM uses ZX81 character
  codes, not ASCII.
- Text and line endpoints are passed through memory: `TX`/`TY`, `TSX`/`TSY`, and
  `LX0`/`LY0`/`LX1`/`LY1`. Pairs are next to each other so `LD (TX),HL` sets both.
  `LINE` may swap the endpoints, so set all four before every call.
- Watch which registers helpers clobber. `MUL8`, `REFL` and `LANEPT` all trash `BC`
  or `DE`. Bugs here have shown up as garbled shapes.
- sjasmplus treats register and operator names as keywords, so don't use labels
  like `XL`, `YL` or `SHR`.
- Colour numbers are Chroma81 / Spectrum style (0–7, +8 for bright). In mono mode
  the line-buffer NOPs are $80 (inverse), so the picture is white on black.

## Testing (ZEsarUX, headless)

ZEsarUX can be built with
`./configure --disable-xwindows --disable-sdl --disable-pulse --disable-alsa ...`.
Run it with:

```
zesarux --noconfigfile --vo null --ao null --machine ZX81 --zx8081mem 16 \
        --realvideo --wrx --autodetectwrx [--chroma81] \
        --enable-remoteprotocol --snap zempest.p
```

- Drive it over ZRCP (port 10000):
  - `send-keys-event <ascii> 1|0` presses and releases keys.
  - `save-screen x.bmp` takes a screenshot.
  - `read-memory`/`get-registers` read state. Get addresses from `--sym`.
  - `get-registers` PC sampling makes a usable profiler.
- `--wrx` alone is not enough; `--autodetectwrx` is needed too.
- ZEsarUX turns Chroma81 on automatically as soon as the game probes port $7FEF. To
  test mono mode you need to patch that out (the dev build used a `NOCHROMA`
  environment variable check in `operaciones.c`).
- The user also tests in EightyOne with WRX enabled. Neither emulator has been
  checked against real hardware.
- Screenshots: the 256×176 picture sits at (48,40) in the 352×296 frame. Pure blue
  (0,0,255) is dark in greyscale, so use a low threshold when counting pixels.
- ZEsarUX key codes: letters and digits are their ASCII codes, space is 32, and
  SHIFT is 133.
- After any change, check:
  1. The title screen, in mono and colour.
  2. The instructions (3 pages) and settings screens.
  3. Gameplay on several webs (`-DSTARTLV=9` shows all the enemy types).
  4. The zapper, pause and quit.
  5. Clearing a level and the dive (`-DTESTLANE`, hold fire).
  6. The demo: leave the title for 25 seconds.
  7. Death, game over, and the return to the title.
