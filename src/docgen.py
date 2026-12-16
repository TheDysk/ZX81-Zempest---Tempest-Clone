#!/usr/bin/env python3
"""Insert a documentation header above every routine in zempest.asm / wrx.inc.

Each header gives the routine's purpose, inputs, outputs and the registers it
changes. Any plain comment lines directly above a routine are replaced; section
banners (lines of '=') are kept. Run once on the source; it is idempotent
(headers it wrote are recognised by their '; ---- ROUTINE' marker and replaced)."""
import re
import sys

RULE = "; " + "-" * 75

# name: (purpose lines, in, out, uses)
D = {}


def doc(name, purpose, i="-", o="-", u="AF"):
    D[name] = (purpose, i, o, u)


# ---------------------------------------------------------------- start-up / flow
doc("START", ["Entry point at $4082 (RAND USR 16514). Jumps over the include files",
              "and data to MAIN."])
doc("MAIN", ["One-time start-up: sets the stack, builds the WRX line buffers and",
             "detects the Chroma81 (WRXINIT), applies the default settings, clears",
             "the bitmap and switches the display to hi-res. Falls into TITLE."],
    u="all (never returns)")
doc("TITLE", ["Title screen. Draws the bold vector title, menu lines, high score,",
              "display mode and copyright, then loops: blinks PRESS SPACE TO PLAY,",
              "starts a game on fire, opens settings on S or instructions on I, and",
              "after about 20 seconds idle (IDLE) starts the attract-mode demo."],
    u="all (never returns)")
doc("TWGO", ["Fire was pressed on the title: drop the saved loop counter and",
             "start a new game."])
doc("NEWGAME", ["Start a game with the current settings: seeds the random number",
                "generator from FRAMES, sets the start web, lives, score and the",
                "first extra-life threshold. NG2 (shared with the demo) clears the",
                "web bonus. Falls into NEXTLEVEL."], u="all")
doc("NEXTLEVEL", ["Set up the current LEVEL (shape, difficulty, colours) and show the",
                  "LEVEL nn screen. Falls into RESTART."], u="all")
doc("RESTART", ["(Re)start play on the current web: clears the screen and colours,",
                "draws the web, empties the enemy and shot tables, puts the claw on",
                "the start lane, marks spines and the HUD for redrawing and resets",
                "the timers. Falls into GAMELOOP. Also used after losing a life."],
    u="all")
doc("GAMELOOP", ["Main game loop, one pass per game update (at least 2 frames):",
                 "  demo: any key or the DEMOT time ends the demo;",
                 "  else H pauses (PAUSE) and Q quits (GAMEOVER);",
                 "  INPUT, shots (UDS1), COLLIDE, enemies (UDE1), SPAWN, DRAWSPINES,",
                 "  DRAWCLAW, COLOURS, BONUSCHK, DRAWHUD;",
                 "  then death (DIED) or, when the web is empty, the dive (WARP),",
                 "  web bonus (LVB) and the next level (LVN)."], u="all")
doc("DIED", ["The claw was caught: explosion (BURST), enemies still on the web go",
             "back into the wave count, a life is lost (not in the demo), then",
             "RESTART or GAMEOVER."], u="all")
doc("GAMEOVER", ["Game over (also Q to quit). In the demo this just returns to the",
                 "title. Otherwise shows GAME OVER and the score, records a new high",
                 "score, waits 4 seconds and returns to TITLE."], u="all")

# ---------------------------------------------------------------- front-end screens
doc("INSTR", ["Instructions screens (I on the title). Draws page IPAGE from PAGES",
              "(text.inc): heading at scale 3, body lines at scale 1 every 10",
              "pixels, footer with the page number. SPACE shows the next page",
              "(wrapping after 3), I returns to the title."], u="all")
doc("SETTINGS", ["Settings screen (S on the title). Lists settings 1-8 with their",
                 "values; a new press of keys 1-8 steps that setting (NEXTSET) and",
                 "redraws its value (DRAWVAL); S returns to the title. Key codes:",
                 "1-5 = 24-28, 8/7/6 = 34/35/36 (9 is ignored)."], u="all")
doc("NEXTSET", ["Advance setting B to its next value, wrapping from max back to min",
                "(limits in SETLIM), then apply the settings (APPLYSET)."],
    i="B = setting number 0-7", u="AF, BC, DE, HL")
doc("APPLYSET", ["Apply settings that act immediately: key repeat delay/rate from",
                 "REPTAB, picture position (patches the JP at HRJP into the NOP run",
                 "of the display routine) and the 50/60 Hz margin (MARGIN)."],
    u="AF, DE, HL")
doc("DRAWVAL", ["Clear and redraw the value of setting B on the settings screen",
                "(right-hand column, row y = 30 + 15*B). Numeric settings (lives,",
                "start web, screen position) are printed as numbers, the rest as",
                "text from VALTABS."], i="B = setting number 0-7", u="all")
doc("SPDSCALE", ["Scale a speed by the Speed setting: HL = HL * (SET_SPD+2) / 4,",
                 "i.e. 50%, 75%, 100%, 125% or 150%."],
    i="HL = speed (8.8)", o="HL = scaled speed", u="AF, B, DE, HL")
doc("KEYCODE", ["Decode the ROM's last keyboard scan (LAST_K) into a single key",
                "code = row*8 + column (rows: SHIFT-V=0 ... SPACE-B=7; columns",
                "0-4 from the outside in). With several keys down it reports the",
                "lowest row and column. Used for menu keys and H/Q."],
    o="A = key code, or $FF if no key", u="AF, BC, HL")

# ---------------------------------------------------------------- level set-up
doc("SETUPLEVEL", ["Set up LEVEL: builds the web (SETUPSHAPE) and works out the",
                   "difficulty from the level number L (0 based):",
                   "  enemy speed $0300 + 16L (max $0700), bullet speed $0700, both",
                   "  scaled by the Speed setting; flip interval 32-2L (min 8);",
                   "  spawn interval 22-2L (min 6); carrier chance (L-1)*10 (max 70);",
                   "  enemy fire 2+L (max 16) scaled by the Enemy fire setting;",
                   "  rim crawl interval 10-L/2 (min 4); wave size 8+L+2*(L/16)",
                   "  (max 30) scaled by the Enemies setting; driller, roller and",
                   "  sparker chances (PROB). Seeds RSEED from L so a level always",
                   "  attacks the same way, gives 2 zaps, clears the spines and",
                   "  picks the web colour for this 16-level cycle."], u="all")
doc("PROB", ["Chance (out of 256) of a newer enemy type: 0 before its first level,",
             "then step per level after that, capped."],
    i="A = level, B = first level, C = step, D = cap", o="A = chance", u="AF, E")
doc("LEVELINTRO", ["The LEVEL nn screen between webs, with the web bonus earned by",
                   "the last dive (then cleared) and DEMO in the demo. Shows for",
                   "60 frames."], u="all")
doc("CLEAROBJ", ["Empty the enemy table and mark every player shot as unused and not",
                 "drawn (drawn depth $FF)."], u="AF, B, HL")
doc("SETUPSHAPE", ["Build the web for shape A (0-15):",
                   "  1. find its record in SHAPES (records are variable length);",
                   "  2. read the flags (closed, mirrored), vanishing point and start",
                   "     lane;",
                   "  3. unpack the 17 rim points into the first row of PROJ,",
                   "     rebuilding mirrored shapes (point j = mirror of point c-j,",
                   "     x -> 256-x; point 16 = point 0 when c = 15);",
                   "  4. project the rim towards the vanishing point at the 9 stored",
                   "     depths 0,4..32 (DSCALE), in place, into PROJ."],
    i="A = shape number", u="all")
doc("PPUT", ["Store A at (PPTR) and advance PPTR."], i="A = byte", u="-")
doc("PROJ1", ["Project one coordinate towards the vanishing point:",
              "A = v + (c - v) * PS / 256."],
    i="C = rim coordinate, A = vanishing-point coordinate, (PS) = scale",
    o="A = projected coordinate", u="AF, BC")
doc("SCALEA", ["A = round(A * (PS) / 256)."], i="A", o="A", u="AF")
doc("MUL8", ["8 x 8 bit unsigned multiply."], i="H, E", o="HL = H * E", u="AF, B, D, HL")

# ---------------------------------------------------------------- geometry
doc("PTADDR", ["Rim/edge points of a lane at any depth. Depths 0,4,8..32 are read",
               "straight from PROJ; depths in between are interpolated (1/4, 1/2",
               "or 3/4 of the way to the next stored depth) into EDGEBUF. Either",
               "way HL points at 4 bytes: x,y of edge point E then of point E+1."],
    i="D = depth 0-32, E = edge point 0-16", o="HL -> x0,y0,x1,y1",
    u="AF, BC, HL (DE kept)")
doc("PTPUT", ["Helper for PTADDR: store A at (BC), step DE, HL and BC, and return",
              "NZ while EDGEBUF is not yet full."], i="A", o="NZ = more to do",
    u="AF, BC, DE, HL")
doc("LANEPT", ["A point inside a lane: across position f in eighths (0 = left",
               "edge, 4 = centre, 8 = right edge) at a given depth. Uses the two",
               "edges and their midpoint with FTAB (base point, target point,",
               "shift), so no multiplication is needed."],
    i="D = depth, E = lane, A = f (0-8)", o="B = x, C = y", u="all")
doc("SELPT", ["Pick one of the three LANEPT points: 0 = left edge (PE0),",
              "1 = centre (PC0), 2 = right edge (PE1). PE0, PC0, PE1 must stay",
              "next to each other in memory."], i="A = 0-2", o="DE -> point",
    u="AF, DE")
doc("SLERP", ["A = base + (target - base) >> LSH, signed; LSH 0 returns base."],
    i="A = base, C = target, (LSH) = shift 0-2", o="A", u="AF, BC")
doc("SHRA", ["A = A >> (LSH), unsigned."], i="A", o="A", u="AF")
doc("MIDPT", ["Midpoint of two consecutive points, stored in CPT."],
    i="HL -> x0,y0,x1,y1", o="B = x, C = y, CPT = (x,y)", u="AF, BC, HL")
doc("DRAWOBJ", ["Draw (XOR) an object script on a lane. Script bytes: bit 7 = move",
                "without drawing, bits 6-3 = across position f (0-8), bits 2-0 =",
                "extra depth 0-4, or 5-7 = outward 1-3 (outside the rim, used by",
                "the claw: see DOOUT). $FF ends the script. Drawing the same",
                "script again erases it."],
    i="A = lane, B = base depth, HL -> script", u="all")
doc("DOOUT", ["Part of DRAWOBJ: a point outside the rim. Takes the rim point at",
              "the current across position and moves it at right angles to the",
              "lane's stretch of rim by k/4 of a direction scaled to 9-17 pixels,",
              "so the claw keeps its size on short, steep or corner lanes. The",
              "result is kept clear of the score line and the screen edges."],
    i="A = script depth field (5-7)", o="B = x, C = y", u="all")
doc("OBJPT", ["Point of the current DRAWOBJ object at extra depth A and across",
              "position (OF); depth is capped at 31."],
    i="A = extra depth", o="B = x, C = y", u="all")
doc("DMAX", ["The larger of |DE| and |HL| for small signed numbers."],
    i="DE, HL", o="A", u="AF, C")
doc("SCK", ["DE = DE * k / 4 for k = (OK) 1-3, signed."], i="DE", o="DE",
    u="AF, BC, DE")
doc("ADDCLAMP", ["A = A + DE, clamped to 0-255."], i="A, DE (signed)", o="A",
    u="AF, HL")
doc("LINETO", ["Line from the current point (CURX,CURY) to (B,C)."],
    i="B = x, C = y", u="AF, DE, HL (BC kept)")
doc("LINEHD", ["Line from (L,H) to (E,D)."], i="L = x0, H = y0, E = x1, D = y1",
    u="all")
doc("DRAWTUBE", ["Draw the web (call in OR mode): rim polyline, far-end polyline",
                 "and the 17 lines joining them."], u="all")
doc("POLYD", ["Polyline through the 17 edge points at depth D."], i="D = depth",
    u="all")

# ---------------------------------------------------------------- line drawing / screen
doc("SETOR", ["Make LINE plot with OR (draw only). SETXOR makes it plot with XOR",
              "(draw/erase). Both patch the four plot instructions in LINE."],
    u="AF")
doc("LINE", ["Bresenham line from (LX0,LY0) to (LX1,LY1) in the current mode.",
             "Endpoints may be swapped (so set all four before each call).",
             "Lines with an end at or below row SCRH are skipped, to protect the",
             "line buffers that follow the bitmap. The step direction and the",
             "x-major / y-major loops are patched in place for speed."],
    u="all")
doc("PIXADDR", ["Bitmap address and pixel mask of a point.",
                "Address = HSCR + y*32 + x/8."],
    i="D = x, E = y", o="HL = byte address, C = mask", u="AF, C, HL")
doc("CLS", ["Clear the whole bitmap."], u="BC, DE, HL")

# ---------------------------------------------------------------- text
doc("PRINT", ["Print a 0-terminated string with the vector font at (TX,TY), scale",
              "(TSX,TSY); TX advances by 6*TSX per character. Bytes $80+n print",
              "dictionary word n (DICT/DICTW in text.inc)."],
    i="HL -> string", o="HL -> the terminating 0", u="all")
doc("PRINTLIST", ["Print a list of strings, each preceded by y, x, scale y, scale x;",
                  "the list ends with $FF."], i="HL -> list", u="all")
doc("PCHAR", ["Draw one character with the vector font. The glyph is found through",
              "FONTTAB (offset/2 from GLYPHS); each glyph byte is bit 7 = move,",
              "bits 6-4 = x 0-4, bits 3-0 = y 0-6, $FF ends it."],
    i="A = character (ASCII 32-90)", u="all")
doc("MULSM", ["Small multiply: A = A * B."], i="A, B", o="A", u="AF, BC")
doc("PRDEC2", ["Print A (0-99) as two digits."], i="A", u="all")
doc("BCDSTR", ["Convert 3 BCD bytes (most significant first) to six ASCII digits in",
               "NUMBUF."], i="HL -> BCD", o="NUMBUF", u="AF, B, DE, HL")

# ---------------------------------------------------------------- HUD / score
doc("DRAWHUD", ["Redraw the score line (rows 0-9) as flagged by HUDDIRTY:",
                "bit 0 = score and enemies-left numbers only, bit 1 = everything",
                "(score, ZAP n, LEVEL nn or DEMO, LEFT nn, spare lives as small",
                "claws). Drawn in OR mode; leaves XOR mode set."], u="all")
doc("HUDCLR", ["Clear B bytes starting at column C on HUD rows 0-7."],
    i="B = width in bytes, C = first column", u="AF, BC, DE, HL")
doc("HUDSC", ["Print the score at the left of the HUD."], u="all")
doc("HUDLEFT", ["Print how many enemies are still to beat on this web: those still",
                "to come (SPAWNLEFT) plus those on the web, not counting bullets."],
    u="all")
doc("ADDSC", ["Add a BCD amount to SCORE and flag the score for redrawing."],
    i="DE = BCD amount (e.g. $0150)", u="AF, HL")
doc("BONUSCHK", ["Extra life every 20,000 points (NEXTBON holds the next threshold",
                 "in BCD ten-thousands); at most 9 lives."], u="AF, B")

# ---------------------------------------------------------------- input
doc("GETKEYS", ["Read the game keys from LAST_K (scanned by the ROM every frame).",
                "Keys are read by keyboard column: fire = column of SPACE/ENTER/0,",
                "left = column of Z/O, right = column of X/8. The 5 key also means",
                "left (cursor keys and joysticks). SHIFT means zapper only when",
                "pressed on its own (SHIFT+5/8 are cursor keys)."],
    o="A: bit 0 fire, 1 left, 2 right, 3 zapper", u="AF, BC, HL")
doc("READKEYS", ["Keys for this update: the player's (GETKEYS) or, in the demo, the",
                 "demo's own: fire always, and every other update a tap towards",
                 "the enemy nearest the rim."], o="A as GETKEYS", u="all")
doc("TARGET", ["Find the enemy nearest the rim (lowest depth), ignoring bullets."],
    o="A = D = its lane ($FF if none), (TGTPTR) -> its record", u="AF, BC, DE, HL")
doc("INPUT", ["Handle this update's keys: zapper on a new press, movement",
              "(MOVECLAW), and fire (one shot at a time into a free slot, with a",
              "2-update cool-down)."], u="all")
doc("MOVECLAW", ["Move the claw left/right: a new press moves one lane at once; a",
                 "held key repeats after RDELAY frames and then every RRATE frames",
                 "(timed by FRAMES, so independent of the game speed)."],
    i="(KEYS)", u="AF, BC, HL")
doc("NEXTLANE", ["The lane next to A in direction C. Closed webs wrap round; open",
                 "webs stop at the ends (A is returned unchanged)."],
    i="A = lane, C = +1 or $FF", o="A = new lane", u="AF")
doc("TOWARD", ["Direction from lane A towards the claw: the shorter way round on",
               "closed webs."], i="A = lane", o="C = +1, $FF, or 0 if same lane",
    u="AF, BC")

# ---------------------------------------------------------------- objects
doc("FOREACH", ["Call a routine for each record of a table. Each record is copied",
                "to CBUF, processed there (CE_* / CS_* names) and copied back.",
                "Records that are empty and not on screen are skipped. Record size",
                "ESIZE means enemies (drawn type at +5), otherwise shots (drawn",
                "depth at +3)."],
    i="HL = table, B = count, C = record size, DE = routine", u="all")
doc("UDS1", ["Per-shot routine for FOREACH: move the shot (UPDS1), then redraw it",
             "(DRAWS1). UDE1 does the same for an enemy (UPDE1, DRAWE1)."], u="all")
doc("UPDS1", ["Move a player shot 20 depth units down the web; it disappears past",
              "the far end."], u="AF")
doc("DRAWS1", ["Redraw a shot if its depth step changed: erase the old dot, draw",
               "the new one (SHOTPLOT)."], u="all")
doc("SHOTPLOT", ["XOR a 2x2 dot at the centre of a lane at a depth."],
    i="A = lane, B = depth", u="all")
doc("UPDE1", ["Per-enemy update: dispatch on type (1 bowtie, 2 carrier, 3 bullet,",
              "4 driller, 5 roller, 6 sparker)."], u="all")
doc("UEFLIP", ["Bowtie: climbs at ESPEED; every FLIPINT(+random) updates flips into",
               "a random neighbouring lane; fires bullets now and then",
               "(FIREPROB). On the rim it crawls towards the claw one lane each",
               "CRAWLINT updates, and grabs the claw (PDEAD) if it is still in the",
               "claw's lane when its timer runs out."], u="all")
doc("FLIPSTEP", ["Advance a bowtie flip: phases 1 and 2 are drawn, then the lane",
                 "changes and the flip ends."], u="AF, BC")
doc("STARTFLIP", ["Start a flip in direction C unless already flipping or at the",
                  "end of an open web. CE_FLIP = 1, plus bit 7 for leftwards."],
    i="C = +1 or $FF", u="AF, B")
doc("UETANK", ["Carrier: climbs at half speed; at the rim it becomes a bowtie and",
               "releases a second one in the other neighbouring lane."], u="all")
doc("UEBUL", ["Bullet: climbs at BULSPD; at the rim it hits the claw if in its",
              "lane, then disappears."], u="all")
doc("UEDRILL", ["Driller: climbs to the depth in its timer, lowering SPINE[lane] to",
                "its depth as it goes, then backs down the web and leaves."],
    u="all")
doc("UEROLL", ["Roller: climbs at 1.25x speed and moves one lane every 5 updates in",
               "its direction (CE_FLIP), bouncing at the ends of open webs. On the",
               "rim it keeps rolling and grabs the claw like a bowtie."], u="all")
doc("UESPARK", ["Sparker: climbs to depth 36 and parks. Then alternates 36 quiet",
                "updates and 11 sparking updates; after the first 3 sparking",
                "updates (a warning), the claw dies if it is in that lane."],
    u="all")
doc("MOVEZ", ["Move the current enemy up the web: depth (8.8) -= HL, stopping at 0."],
    i="HL = speed (8.8)", u="AF, DE, HL")
doc("SPAWNE", ["Put a new enemy into the first free slot of the enemy table:",
               "type, lane, depth (SPZ), timer FLIPINT, no flip."],
    i="B = type, A = lane, (SPZ) = depth",
    o="carry = table full, else HL -> the new record", u="AF, C, DE, HL")
doc("SPAWN", ["The wave: every SPAWNINT(+random) updates, while enemies remain to",
              "come, add one at the far end of a random lane. The type comes from",
              "the level's chances (TANKPROB, DRILLPROB, ROLLPROB, SPARKPROB;",
              "otherwise a bowtie). Drillers get a random depth to climb to,",
              "rollers a random direction."], u="all")
doc("DRAWE1", ["Redraw an enemy if its look changed. The look is the type (7 for a",
               "sparking sparker), flip phase, lane and depth step; the drawn look",
               "is stored in the record so it can be erased exactly. Marks the",
               "colours for repainting. Falls into DRAWENT to draw."], u="all")
doc("DRAWENT", ["Draw (XOR) an enemy look. Bowties mid-flip use SC_FLIPR/SC_FLIPL,",
                "the second phase in the neighbouring lane; a sparking sparker",
                "also gets the lightning script (SC_SPARK) down to the rim; other",
                "types use SCRTAB."],
    i="A = lane, B = depth, C = look type 1-7, E = flip phase", u="all")
doc("DRAWCLAW", ["Move the claw: when PLANE differs from the drawn lane PDLANE,",
                 "erase the old claw and draw the new one (SC_CLAW at depth 0)."],
    u="all")
doc("COLLIDE", ["Player shots against enemies, then spines. A shot hits an enemy in",
                "its lane whose depth is between (shot - 20) and (shot + 4); it",
                "hits a spine when it reaches the spine's top, shortening it by",
                "24 (10 points)."], u="all")
doc("HITENEMY", ["An enemy was shot: carriers split into two bowties (100 points);",
                 "anything else is removed and scored (SCORETYPE)."],
    i="HL -> enemy record", u="all")
doc("SCORETYPE", ["Add the score for enemy type A from SCORETAB."],
    i="A = type", u="all")
doc("ZAPPER", ["SHIFT: the first use on a web destroys every enemy, the second the",
               "one nearest the rim; both flash the picture. Uses up ZAPS."],
    u="all")
doc("FLASH", ["Flash the picture (inverted for 3 frames). INVERT toggles inverse",
              "video on every line buffer NOP."], u="AF, BC, DE, HL")
doc("ZAPONE", ["Remove one enemy and score it."], i="HL -> enemy record", u="all")
doc("DRAWSPINES", ["Redraw spines whose length changed (SPINE vs drawn DSPINE)."],
    u="all")
doc("SPINELINE", ["XOR a spine: the lane centre from depth A to the far end."],
    i="A = top depth step, B = lane", u="all")
doc("PAUSE", ["H: show PAUSED and wait for H again (Q quits to GAMEOVER). Resets",
              "the update timer so the game does not jump on."],
    o="A = 0", u="all")
doc("PAUSETXT", ["Draw or erase (XOR) the PAUSED text."], u="all")
doc("DEMOGO", ["Start the attract-mode demo: DEMO flag, end time DEMOLEN frames",
               "from now, a random web 1-8, one life (the demo never loses it),",
               "no extra lives."], u="all")
doc("ENDDEMO", ["Leave the demo and return to the title."], u="all")

# ---------------------------------------------------------------- colour
doc("COLOURS", ["Chroma81 object colours (nothing in mono). Colour is per 8x8 cell,",
                "so each object paints the cells it covers: when something was",
                "redrawn (COLDIRTY), on every other update, repaint the boxes",
                "painted last time (PAINTL) in the web colour, then paint a box",
                "round each drawn enemy (EBOX, colour from ENEMYCOL) and finally the",
                "claw (CBOX, yellow) so the claw wins overlaps."], u="all")
doc("EBOX", ["Pixel box round lane E from depth D to depth A (capped at 31)."],
    i="D = first depth, A = last depth, E = lane", o="BX0,BY0,BX1,BY1",
    u="all")
doc("CBOX", ["Pixel box round the claw on lane E: its lane to depth 3, widened by",
             "12 pixels each way to take in the parts outside the rim."],
    i="E = lane", o="BX0,BY0,BX1,BY1", u="all")
doc("BOXINIT", ["Start an empty box (min 255, max 0)."], u="AF")
doc("BOX2", ["Add the two points at HL and HL+2 to the box. BOXPT adds the point",
             "(B,C)."], i="HL -> x0,y0,x1,y1  /  B = x, C = y", u="AF, BC, HL")
doc("PAINTBOX", ["Convert the pixel box to cells (never the score band, never past",
                 "the last band), fill it with colour A and remember it in PAINTL",
                 "(up to 9 boxes)."], i="A = colour", u="all")
doc("FILLBOX", ["Fill attribute cells BX0..BX1 x BY0..BY1 with colour A."],
    i="A = colour", u="all")

# ---------------------------------------------------------------- effects
doc("BURST", ["The claw's explosion: 8 lines from the claw (at depth BDEPTH),",
              "flashed 12 times, then a short pause."], u="all")
doc("ADDCL", ["A = A + signed C, clamped to 0-255."], i="A, C", o="A", u="AF")
doc("WARP", ["The dive after a web is cleared: the claw travels down its lane 12",
             "depth units per update while the player can steer. Touching a spine",
             "(dive depth >= SPINE[lane]) explodes the claw."],
    o="carry = caught on a spine", u="all")
doc("DIVEDRAW", ["Draw or erase (XOR) the claw at the dive depth."], u="all")

# ---------------------------------------------------------------- timing / misc
doc("WAITF", ["Wait until at least 2 frames have passed since the last call: one",
              "game update is never shorter than 2 frames (25 per second)."],
    u="AF, B, HL")
doc("DELAYF", ["Wait B frames."], i="B = frames", u="AF, BC")
doc("RND", ["16-bit xorshift random number generator (RSEED)."],
    o="A = random byte", u="AF (HL kept)")
doc("SETCOLTAB", ["Set every 8-line band to the colours in a table."],
    i="HL -> one colour per band (NBANDS bytes)", u="all")

# ---------------------------------------------------------------- wrx.inc
doc("HR", ["THE WRX DISPLAY ROUTINE. Entered from the ROM's NMI handler by",
           "JP (IX) at the end of the top margin. For each of the SCRH lines it",
           "loads I with the bitmap row's high byte and A with its low byte, then",
           "RETs into that band's line buffer (address popped from LTAB):",
           "  LD R,A / 32 x NOP / JP (IX)",
           "executed at +$8000, so the ULA fetches the row's 32 bytes from",
           "I*256+R while the CPU sees NOPs. Every line takes exactly 207",
           "T-states. HRJP jumps into a run of NOPs to set the picture position.",
           "At the end it restores SP, lets the ROM run the bottom margin",
           "(CALL $0292, which sets IX = HRNEXT) and returns to the program."],
    u="all (runs inside the NMI chain)")
doc("HRNEXT", ["Entered by JP (IX) after the bottom margin: runs the ROM's VSYNC,",
               "FRAMES and keyboard code (CALL $0220), points IX back at HR and",
               "returns to the program."], u="all (runs inside the NMI chain)")
doc("WRXINIT", ["Detect a Chroma81 (port $7FEF bit 5 = 0) and if present switch",
                "it to attribute colour mode with a black border. Build the",
                "NBANDS line buffers (NOP bytes $00 with Chroma81, $80 = inverse",
                "video without, for white on black) and the line table LTAB, then",
                "set every band to white."], u="all")
doc("SETALL", ["Set every band to ink colour A (paper black)."], i="A = colour",
    u="all")
doc("SETBANDS", ["Set bands B..B+C-1 to ink colour A. Does nothing without a",
                 "Chroma81 (its attribute area would otherwise overwrite the line",
                 "buffers through the RAM mirror)."],
    i="A = colour, B = first band, C = number of bands", u="AF, BC, DE, HL")
doc("BANDADDR", ["Address of the Chroma81 attribute for column 0 of band A",
                 "(ATTR + A*36)."], i="A = band", o="HL", u="AF, DE, HL")
doc("WRXON", ["Switch the display to WRX hi-res (IX = HR). The ROM's next NMI at",
              "the end of a margin jumps there."], u="IX")


def header(name):
    purpose, i, o, u = D[name]
    out = [RULE, f"; {name} - {purpose[0]}"]
    out += [f";   {p}" for p in purpose[1:]]
    if i != "-":
        out.append(f";   In:   {i}")
    if o != "-":
        out.append(f";   Out:  {o}")
    out.append(f";   Uses: {u}")
    out.append(RULE)
    return out


def process(path):
    lines = open(path).read().split("\n")
    out = []
    used = set()
    for ln in lines:
        m = re.match(r"^([A-Z][A-Z0-9_]*):", ln)
        if m and m.group(1) in D:
            name = m.group(1)
            # drop plain comment lines (and an old generated header) right above
            while out and out[-1].startswith(";") and "=====" not in out[-1]:
                out.pop()
            while out and out[-1].strip() == "" and len(out) > 1 and out[-2].strip() == "":
                out.pop()
            if out and out[-1].strip() != "":
                out.append("")
            out += header(name)
            used.add(name)
        out.append(ln)
    open(path, "w").write("\n".join(out))
    return used


used = process("zempest.asm") | process("wrx.inc")
missing = set(D) - used
if missing:
    sys.exit(f"documented but not found: {sorted(missing)}")
print(f"documented {len(used)} routines")
