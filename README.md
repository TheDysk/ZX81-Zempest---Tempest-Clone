# ZEMPEST

![Zempest title screen with Chroma81 colour](screenshots/title_chroma81.png)

An original vector tube shooter for the Sinclair ZX81, written entirely in Z80 machine code.
It uses WRX true hi-res graphics (256 × 176) and Chroma81 colour when one is present.
Sound effects play on an AY sound interface (ZON X-81, ZON X, ZXpand+, MrX, SD81 Booster,
OpenSpand) once you turn them on in the settings.

| Web 13 (Chroma81) | Web 1 (mono) |
|---|---|
| ![Web 13 in colour](screenshots/level13_chroma81.png) | ![Web 1 in mono](screenshots/level01_mono.png) |

`zempest.p` is the game (about 9 KB). Load it like any other `.P` file and it runs by itself.

The BASIC listing is:

- line 1 `REM` (the machine code)
- line 2 `REM (C) 2026 SIMON ROUND - THEDYSK AT GMAIL.COM`
- line 10 `RAND USR 16514`

## Requirements

- A ZX81 (or TS1000) with **16K RAM that supports WRX hi-res**. Most modern RAM packs,
  the Chroma81 with config switch 2 on, ZXpand and similar devices all do this.
- **Chroma81 (optional).** It is detected automatically and gives coloured vectors on a
  black background. Without one, the game draws white vectors on black, but the
  border stays the ZX81's usual white.
- **Sound (optional).** Any AY sound interface on the ZON X ports: ZON X-81, ZON X,
  ZXpand+, MrX, SD81 Booster or OpenSpand. Sound is **off** by default; turn it on with
  setting 9.
- **Emulators.** Turn on WRX and 16K RAM. In EightyOne, select "WRX" under hi-res. In
  ZEsarUX, use `--wrx`.

## Title screen

| Key | Action |
|---|---|
| SPACE | Play |
| I | Instructions (3 pages: SPACE for the next page, I to go back) |
| S | Settings (S to go back) |

Leave the title alone for about 20 seconds and a demo plays itself for about 45 seconds
(it doesn't lose lives). Any key returns to the title.

## Controls

| Key | Joystick | Action |
|---|---|---|
| **Z** | 5 (left) | Rotate left. A tap moves one lane; hold to repeat |
| **X** | 8 (right) | Rotate right |
| **SPACE** | 0 (fire) | Fire. Hold for auto-fire. ENTER also fires |
| **SHIFT** | | Zapper |
| **H** | | Pause; H again to resume |
| **Q** | | Quit the game (your score still counts for the high score) |

Cursor-style joystick interfaces, which send 5, 8 and 0, work without changes. So do
the ZX81 cursor keys (SHIFT+5 and SHIFT+8), which EightyOne uses for the PC's arrow
keys. The zapper only fires when SHIFT is pressed on its own.

## How to play

- You move a claw around the outside of the rim of a web made of 16 lanes. Enemies
  climb up the lanes towards you. Shoot them before they reach the rim.
- **Enemies on the rim** crawl round towards you. When one reaches your lane it grabs
  you a moment later. Shoot it straight away (shots from the rim hit anything on the
  rim in your lane), or move away.
- **Zapper (SHIFT).** The first use on each web destroys every enemy on it. The second
  use destroys the enemy nearest the rim.
- **Clearing a web.** Clear every enemy and your claw dives down the tube to the next
  web. You can steer while you dive. Touching a spine on the way down costs a life.
- **Bonuses.** Each cleared web is worth 250 points × the web number, up to 5,000.
  You get an extra life every 20,000 points.
- **The score line** shows your score, zaps left, the level (or DEMO), the enemies
  still to beat on this web, and your spare lives.

### Enemies

| Enemy | Points | Behaviour | Colour (Chroma81) |
|---|---|---|---|
| Bowtie | 150 | Climbs and flips over into the next lane. Crawls round the rim to you. Fires bullets | red |
| Carrier | 100 | Climbs slowly. Splits into two bowties when shot or when it reaches the rim | magenta |
| Bullet | 0 | Fired by bowties. Can be shot down | white |
| Driller | 50 | From web 3. Climbs to a depth, leaving a **spine** in its lane, then backs away | cyan |
| Roller | 250 | From web 5. Fast; rolls sideways across the lanes and keeps rolling round the rim | green |
| Sparker | 200 | From web 7. Waits near the rim. Every few seconds it electrifies its lane down to the rim, with a short warning flash first | white |
| Spine | 10 per hit | Each hit shortens it. Clear spines before you dive | (web colour) |

Your claw is yellow. Colour on the Chroma81 works in 8×8 cells, so web lines right
next to an enemy briefly take its colour.

### Webs and levels

There are 16 web shapes: circle, square, plus, bow tie, cross, triangle, clover, V,
steps, U, flat, heart, star, W, broken V and infinity. They repeat every 16 levels, up
to level 99, and each repeat uses a new colour: blue, red, yellow, cyan, green,
magenta and white.

- **Built in:** the web shapes are stored as data. Most are symmetrical, so only half
  of each is stored and the rest is mirrored when the level starts.
- **Calculated from the level number:** enemy speed, flip rate, wave size, the mix of
  enemy types, and the fire rate.
- **Repeatable waves:** each wave's random generator is seeded from the level number,
  so a level always attacks the same way.

## Settings

Press **S** on the title screen. Keys **1**–**9** step through the values; **S** returns
to the title. Settings stay in place until the game is reloaded.

| Key | Setting | Values (default in bold) |
|---|---|---|
| 1 | Speed | V.SLOW, SLOW, **NORMAL**, FAST, V.FAST: how fast enemies and their bullets move (50%–150%) |
| 2 | Enemies | FEWER, **NORMAL**, MORE: how many enemies are in each wave |
| 3 | Lives | 1–9 (**3**) |
| 4 | Start web | **01**–16 |
| 5 | Enemy fire | OFF, LOW, **NORMAL**, HIGH |
| 6 | Key repeat | SLOW, **NORMAL**, FAST: the pause and rate when Z or X is held |
| 7 | Screen pos | 00–14 (**06**): moves the picture left or right, 8 pixels per step, for TVs and machines where it sits off-centre |
| 8 | TV | **50HZ**, 60HZ: picture timing. Use 60HZ for US / NTSC machines such as the TS1000 |
| 9 | Sound | **OFF**, ON: sound effects on an AY sound interface (see below) |

## Sound

With setting 9 on, the game plays short sound effects: shots, hits, the zapper, extra
lives, the dive and the claw's explosion. They also play in the demo.

Every sound register is written to both standard ZON X port pairs, $CF/$0F and
$DF/$1F, so one setting covers the ZON X-81, ZON X, ZXpand+, MrX, SD81 Booster
(its ZON X-compatible AY) and OpenSpand. Machines with two AY chips play the same
sound on both.

With sound **off** (the default) the game writes nothing to any port and plays exactly as
before: in testing, the update rate was the same as the version without sound. With
sound on it was within about 1%.

## Technical notes

For a full walk-through of the code, see **[SOURCE_GUIDE.md](SOURCE_GUIDE.md)**:
the display, memory map, game flow, data formats and an index of every routine.
Every routine in the source has its own header comment.

**WRX display driver (`wrx.inc`).** The ROM's NMI chain hands control to the driver
at the start of the picture. The driver then draws 176 lines of exactly 207
T-states each, setting `I` and `R` so that the RAM supplies the bitmap bytes. After
the picture it hands back to the ROM for the margins, VSYNC and the keyboard scan.

- **Colour:** each 8-line band has its own line buffer, chosen by popping a table of
  return addresses. With a Chroma81 in attribute mode, that gives 32 × 22 colour cells.
- **Picture position:** the screen-position setting moves a jump into a run of NOPs
  before the first line.

**Graphics.**

- Lines are drawn with Bresenham, using self-modifying OR or XOR plotting.
- The web is drawn once. Moving objects are XOR-drawn, and only redrawn when their look,
  lane or depth changes.
- Lane positions come from a projection table stored at every fourth depth, with the
  depths in between interpolated. Positions across a lane use shifts only, with no
  multiplies.
- All text, including the title and instructions, is drawn with a vector stroke font.
- The instruction text is compressed with a small word dictionary.

**Speed.** The hi-res picture takes about 60% of the CPU and the ROM's margin and
keyboard work about 12%. The game logic runs at about 13 updates per second under
heavy fire, and faster when less is happening. Movement per update is tuned for
that rate, so the game plays at a good pace on a real-speed (1×) machine or emulator.

**Memory (16K, entirely used: 5 bytes are free).**

| Address | Contents |
|---|---|
| $403C–$407C | Small tables, in the printer buffer and calculator memory (unused by the game) |
| $4082–$6325 | Code and data, in the REM line |
| after the code | Projection table (306 bytes) |
| $6460 | Bitmap: 176 rows × 32 bytes |
| above that | 22 line buffers, the line table, work areas, the stack |

## Building

You need [sjasmplus](https://github.com/z00m128/sjasmplus) and Python 3 (only to
regenerate the data files).

```
cd src
python3 gen_shapes.py      # optional: shapes.inc (webs)
python3 gen_font.py        # optional: font.inc (vector font)
python3 gen_text.py        # optional: text.inc (instruction pages)
sjasmplus zempest.asm      # writes zempest.p and reports the free bytes
```

Debug defines:

- `-DSTARTLV=n` starts at level n+1.
- `-DTESTLANE` spawns every enemy in the player's lane.
- `-DTICKS` counts game updates.
- `-DOUTNAME='"x.p"'` changes the output file name.

## Testing status

All testing was done in the ZEsarUX emulator, with and without Chroma81, including its
ZON X sound emulation. It has also been played in EightyOne, but not on real hardware.
Sound has not yet been tried on a real AY interface; the Chroma81 together with a ZON X is
the main combination to check.

- **Real hardware:** if the picture sits off-centre, use setting 7. On a 60 Hz machine,
  use setting 8.

## Licence

Zempest is released under the MIT Licence. See `LICENSE`.
