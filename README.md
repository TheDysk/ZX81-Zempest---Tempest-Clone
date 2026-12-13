# ZEMPEST

![Zempest title screen with Chroma81 colour](screenshots/title_chroma81.png)

A vector tube shooter for the Sinclair ZX81, written entirely in Z80 machine code.
It uses WRX true hi-res graphics (256 × 192) and Chroma81 colour when one is present.

The BASIC listing is: line 1 `REM` (the machine code), line 2 `REM (C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM`, line 10 `RAND USR 16514`.

`zempest.p` is the game (about 6.7 KB). Load it like any other `.P` file and it runs by itself.

| Level 1 (Chroma81) | Level 2 (mono) |
|---|---|
| ![Level 1 in colour](screenshots/level01_chroma81.png) | ![Level 2 in mono](screenshots/level01_mono.png) |

## Requirements

- A ZX81 (or TS1000) with **16K RAM that supports WRX hi-res**. WRX needs the RAM
  pack to respond to refresh addresses. Most modern RAM packs, the Chroma81 with
  config switch 2 on, ZXpand and similar devices all do this.
- **Chroma81 (optional).** It is detected automatically. With one fitted, the game
  draws coloured vectors on a black background. The web uses the level's colour, your claw
  is yellow, flippers are red, tankers magenta and enemy bullets white. Colour on the
  Chroma81 works in 8×8 cells, so web lines next to an object briefly take its colour
  (like attribute clash on a Spectrum). Without one, it draws white vectors
  on black, but the border stays the ZX81's usual white.
- In emulators, turn on WRX and 16K RAM. In EightyOne, select "WRX" under hi-res; in
  ZEsarUX, use `--wrx`.

## Controls

| Key | Action |
|---|---|
| **Z** | Rotate left along the rim |
| **X** | Rotate right along the rim |
| **SPACE** | Fire |

Each tap moves exactly one lane. Holding a key moves one lane, pauses, then repeats.
How fast it repeats is set on the settings screen.

## Settings screen

Press **S** on the title screen to open the settings. Press **1** to **6** to step
through the values, then **S** again to go back to the title. Settings stay in place
until you reload the game.

| Key | Setting | Values (default in bold) |
|---|---|---|
| 1 | Speed | V.SLOW, SLOW, **NORMAL**, FAST, V.FAST: how fast enemies and enemy bullets move (50%, 75%, 100%, 125%, 150%) |
| 2 | Enemies | FEWER (half, at least 4), **NORMAL**, MORE (1.5×): how many enemies are in each wave |
| 3 | Lives | 1–9 (**3**) |
| 4 | Start web | 01–16 (**01**): which web the game starts on |
| 5 | Enemy fire | OFF, LOW, **NORMAL**, HIGH: how often flippers shoot |
| 6 | Key repeat | SLOW, **NORMAL**, FAST: the pause and rate when Z or X is held |
| **SPACE** (or ENTER) | Fire (hold for auto-fire) |

The keys are read from the ROM's keyboard scan by column, so the other keys in the
same column also work: O and S act as left, M and D as right, P and A as fire.

## The game

- You move a claw around the outside of the near rim of a web made of 16 lanes. Enemies climb up
  the lanes from the far end towards you.
- **Flippers** (bow-ties) climb up the web and flip into the lane next door. Once a
  flipper reaches the rim it crawls round towards you one lane at a time. When it
  lands on your lane it pauses for one crawl step before grabbing you. In that moment
  you can shoot it, because shots fired from the rim hit anything on the rim in your
  lane. You can also step into a rim flipper's lane and fire straight away. They also shoot back: their bullets (little crosses) can be shot down.
- **Tankers** (diamonds) climb slowly. When one is shot or reaches the rim, it splits
  into two flippers.
- Scores: flipper 150, tanker 100. You get an extra life every 20,000 points.
- You start with **3 lives**. The score, level number and spare lives are shown along
  the top of the screen.
- When you clear a web, the claw dives down the tube to the next one.

### Levels: built in, with procedural difficulty

There are 16 web shapes: circle, square, plus, bow tie, cross, triangle, clover, V,
steps, U, flat, heart, star, W, broken V and infinity. They repeat every 16 levels,
up to level 99. Each repeat uses a new colour: blue, red, yellow, cyan, green,
magenta and white.

I stored the shapes as data rather than generating them procedurally. Each shape
takes only 38 bytes (17 rim points plus a vanishing point), so all 16 take 608
bytes. That buys hand-designed, recognisable webs for very little memory. A
procedural generator would cost about as much code and give less interesting
shapes.

Procedural generation is used where it pays off:

- The perspective table for each web is calculated when the level starts.
- Difficulty comes from formulas on the level number: enemy speed, flip rate,
  tanker frequency, enemy fire rate, crawl speed and wave size.
- Each wave's random generator is seeded from the level number, so a given level
  always produces the same pattern of attacks.

## Technical notes

**WRX display driver (`wrx.inc`).** The standard ROM NMI chain hands control to the
driver at the start of the picture. The driver produces 192 lines of exactly
207 T-states each, setting `I` and `R` so that the RAM supplies the bitmap bytes.
It then hands back to the ROM for the bottom margin, VSYNC and the keyboard scan.
That way `FRAMES` and `LAST_K` keep working.

- **One line buffer per 8-line band.** There are 24 line buffers instead of the
  usual single one. A table of return addresses is popped with `RET`, which picks the
  right buffer for each line without breaking the 207 T-state timing.
- **Colour.** In Chroma81 attribute mode, the colour comes from the line buffer
  address + $8000. Separate buffers therefore give the screen 32 × 24 colour cells,
  like a Spectrum.
- **Prefixed instructions.** The line buffer contains only opcode fetches (`LD R,A`,
  32 NOPs, `JP (IX)`) and no operand reads. Operand reads from the upper 32K would
  hit Chroma81 RAM instead of the mirror.
- **Mono mode.** Without a Chroma81, the NOPs carry bit 7 set, which gives inverse
  video: white lines on black.

**Graphics.**

- Lines are drawn with Bresenham, using self-modifying OR or XOR plotting.
- The web is drawn once with OR. Moving objects are drawn and erased with XOR, and
  only redrawn when their lane or depth changes.
- Positions inside lanes come from a projected rim table (17 points × 32 depths), the
  midpoint of the two lane edges, and shifts only (no multiplies).
- All text, including the title, uses a vector stroke font drawn with lines.

**Speed.** The hi-res picture takes about 63% of the CPU and the ROM's margin and
keyboard work another 12%. The game logic runs at about 19–25 updates per second in mono
and about 16–25 with Chroma81 object colours, depending on how much is moving.

**Memory map (16K).**

| Address | Contents |
|---|---|
| $4082–$5A30 | Code and data, in a REM line |
| $5B00 | Projection table (1088 bytes) |
| $6200–$79FF | Bitmap |
| $7A00–$7D5F | 24 line buffers, 36 bytes each |
| $7D60–$7EDF | Line table |
| top of RAM | Stack |

The driver never touches `IX` (the display hook), `IY` (system variables) or `AF'`
(the NMI line counter).

## Building

You need [sjasmplus](https://github.com/z00m128/sjasmplus) and Python 3 (only to
regenerate the data files).

```
cd src
python3 gen_shapes.py      # optional: regenerates shapes.inc
python3 gen_font.py        # optional: regenerates font.inc
sjasmplus zempest.asm      # writes zempest.p
```

Debug defines:

- `-DSTARTLV=n` starts at level n+1.
- `-DTESTLANE` spawns every enemy in the player's lane.
- `-DTICKS` counts game updates.
- `-DOUTNAME='"x.p"'` changes the output file name.

## Testing status

All testing was done in both the ZEsarUX and EightyOne emulators, with and without Chroma81. The game
has not been run on real hardware.

- The horizontal centring delay (`HDELAY` plus two NOPs in `wrx.inc`) was tuned in
  the emulator. On a real machine the picture may need a small adjustment there.
- The WRX loop timing follows the standard 207 T-state line.

## Licence

Zempest is released under the MIT Licence. See `LICENSE`.
