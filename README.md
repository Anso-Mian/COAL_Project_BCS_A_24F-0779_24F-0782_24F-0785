# Super Mario Engine in 16-bit NASM — 32-Page Retro Edition

A side-scrolling platformer in the style of *Super Mario Bros.*, written entirely in **16-bit x86 assembly (NASM)** as a DOS `.COM` program. It runs in VGA Mode 13h (320x200, 256 colours) and has its own keyboard and timer interrupt handlers, an off-screen frame buffer, fixed-point physics, a parallax-scrolling camera, PC-speaker sound with the Super Mario theme, and a title, death, game-over and victory screen.

Course project for **EL2003 Computer Organization and Assembly Language (COAL)**, FAST University.

| Title screen | Ramps, coins, pipes |
| --- | --- |
| ![Title screen](docs/01-title.png) | ![Brick ramp, coins and pipes](docs/02-ramp-and-coins.png) |

| Goombas, a Dark Creeper and floating bricks | Death screen |
| --- | --- |
| ![Enemies and floating bricks](docs/03-goombas-and-creeper.png) | ![Death screen](docs/04-death-screen.png) |

| Game over | Victory |
| --- | --- |
| ![Game over screen](docs/05-game-over.png) | ![Victory screen](docs/06-victory.png) |

## What is new in this version

This release turns the earlier 60-tile demo into a full game. Compared with the first version:

| Area | Before | Now |
| --- | --- | --- |
| Level length | 960 px (3 screens), later 2400 px | **10,240 px = 32 pages** (one page = one 320 px screen, 640 tiles), with a `PAGE nn/32` read-out |
| Look and colours | 11 flat colours | **26-colour vibrant palette**, brick-textured ground with grass strip, brick-pattern floating platforms, shaded pipes with rims, a two-tone sky |
| Background | none | **Moving clouds** (parallax at half camera speed, plus a slow wind drift that keeps them moving even when Mario stands still), green hills and bushes |
| Obstacles | pipes, 5 floating bricks | **21 pipes**, **34 brick walls / floating brick platforms**, **16 brick staircase ramps**, **15 pits** |
| Enemies | 3 Goombas | **75 enemies**: 30 Goombas and 45 faster purple **Dark Creepers**, increasing as you advance (see below) |
| Mushrooms | 1 | **11 mushroom blocks** (up to 4 mushrooms on screen at once) |
| Coins | coin blocks only | **131 coins lying on the track** plus 14 coin blocks; **100 coins give an extra life** |
| Sound | none | **PC speaker**: jump and coin beeps, stomp, power-up, hurt, game-over and victory jingles, and the **Super Mario theme** playing during the game |
| Screens | none (instant restart) | **Start screen** (ENTER to start), **death screen** (remaining lives and score), **game-over screen**, **victory screen** |
| Jump | slow, floaty | **Faster jump** (launch -8.25 px/frame, gravity 0.5) |
| End of level | flag only | Flag pole and a **castle** |

### The 32 pages

DOS and Mode 13h have only one 64 KB video page, so "32 pages" here means **32 screen-widths of level**. Page `n` covers world x from `(n-1) x 320` to `n x 320`. The HUD shows the page you are on, and the death, game-over and victory screens report the page you reached. The level is 640 tile columns, stored as one byte per column (`demo_ground_row`: 1 = ground, 0 = pit).

### Obstacles and structures

- **Pipes:** 21, in three heights (2, 3 or 4 tiles). Solid from the top and the sides.
- **Brick walls and platforms:** 34 structures, 1 to 8 tiles wide and 1 to 4 tiles high. Some are walls you must jump over, others are floating bridges at different heights. The two 11-tile-wide pits are crossed on floating brick stepping stones.
- **Brick ramps:** 16 staircases of 3, 4 or 5 steps (9 going up, 7 going down), drawn with a bevelled brick tile. Each step is solid.
- **Pits:** 15, from 2 to 11 tiles wide.
- **Question blocks:** 25 (11 mushrooms, 14 coins), placed at several heights.
- **Goal:** a flag pole at x = 10048 and a castle behind it.

### Enemies that scale with progress

| Type | Speed | Count | Where |
| --- | --- | --- | --- |
| Goomba (brown) | 1 step every 2nd frame | 30 | from page 1 |
| Dark Creeper (purple) | 1 step **every** frame (twice as fast) | 45 | first appear on page 9, 5 on page 30 |

The number of enemies per page grows from 1 on page 1 to 5 on page 30, and the share of fast Creepers grows with it, so the game keeps getting harder. Two enemies patrol on raised platforms instead of on the ground. Stomping an enemy gives **+100** and a bounce; touching it from the side hurts Mario.

### Mushrooms and coins

- A mushroom block spawns a mushroom that walks, bounces off walls, pipes and ramps, and falls under gravity. Collecting one makes Small Mario Super (16x32) and gives **+1000**. Up to **4** mushrooms can be active at once.
- Coins give **+200** each, whether they lie on the track or come out of a block.
- Every **100 coins** award an **extra life** (maximum 5 lives). A collected coin stays collected after a death, so 145 coins exist in the level (131 on the track and 14 in blocks).

### Sound

Sound uses the PC speaker through PIT channel 2. Nothing blocks the game: the timer interrupt (30 Hz) steps both the sound effects and the music, and a sound effect takes priority over the music while it plays, after which the theme carries on.

| Sound | When |
| --- | --- |
| Jump beep (rising C5, G5, C6) | Mario jumps |
| Coin beep (B5, E6) | any coin; the same sound with the power-up jingle marks an extra life |
| Stomp | an enemy is stomped |
| Power-up jingle | mushroom collected |
| Hurt | Super Mario is hit and shrinks |
| Game-over jingle | Mario dies |
| Victory fanfare | the flag is reached |
| **Super Mario theme** | plays during the game; silent on the title, death, game-over and victory screens and while paused |

The theme is the melody from the supplied snippet (intro riff plus the main phrase twice). The original snippet waits with BIOS delays, which would freeze the game, so its durations (in 55 ms BIOS ticks) are converted to 30 Hz frames with `DUR(n) = (n*30+9)/18` and played note by note from the timer interrupt.

### Screens

- **Start screen:** scenic background with moving clouds, a hill and bush, a question block with bricks, a coin, a Goomba, a pipe and Mario, the "SUPER MARIO / 32-PAGE RETRO EDITION" logo and a prompt. **ENTER** starts the game, **Esc** quits.
- **Death screen** ("MARIO DOWN!"): **remaining lives** (number and hearts), **score achieved**, coins collected and the page reached. ENTER continues after a short lock so a key press cannot skip it by accident.
- **Game-over screen:** shown at 0 lives, with the final score, coins and page reached. ENTER returns to the title screen.
- **Victory screen:** "ALL 32 PAGES CLEARED!" with base score, coins, **time bonus (50 points per second left)**, final score and remaining lives. ENTER returns to the title screen.

## Controls

| Key | Action |
| --- | --- |
| Left / Right arrow | Walk |
| Left Shift (hold) | Run |
| Space | Jump (hold for a high jump, tap for a small hop; no double jump) |
| P | Pause / resume (the music stops while paused) |
| Enter | Start the game, continue on the death screen, return to the title from the end screens |
| Esc | Quit to DOS from anywhere |

Debug keys that are still in the code: **S** toggles Small/Super Mario and **H** damages Mario as an enemy hit would. Remove them for a final build.

## Rules

- **Lives:** start with 3, maximum 5. You lose one by touching an enemy as Small Mario, falling into a pit, or when the 400-second timer reaches 0. A hit on Super Mario only shrinks him and gives 2 seconds of blinking invulnerability.
- **After a death:** the death screen appears, then the level restarts from the beginning with the clock reset to 400 s. Enemies and question blocks are reset; score, coins already collected and the coin counter are kept.
- **Game over:** at 0 lives. The next game starts with 3 lives, no coins and score 0.
- **Score:** +200 per coin, +100 per stomp, +1000 per mushroom, and a time bonus of 50 points per second left at the flag.
- **Goal:** reach the flag pole at the end of page 32.

## Build and run

Requirements: [NASM](https://www.nasm.us/) and [DOSBox](https://www.dosbox.com/) (or any DOS machine with VGA).

```
nasm -f bin mario.asm -o MARIO.COM
```

On Windows you can also run `build.bat`. Then start DOSBox, mount the folder and run the program:

```
mount c C:\path\to\this\folder
c:
MARIO.COM
```

The PC-speaker sound needs DOSBox's speaker emulation (on by default). The program restores the original keyboard and timer interrupts, switches the speaker off and restores the text screen when you quit with Esc.

## How it works

The code is a single file organised into modules. The main loop runs once per timer tick (30 per second), so the game speed does not depend on the CPU speed. The title, death, game-over and victory screens run from a top-level `new_session` loop, so the stack is always clean when a new game starts.

| Module | What it does |
| --- | --- |
| Keyboard (`KeyboardISR`) | Replaces INT 09h. Keeps a 128-entry table of held keys so several keys work together. Handles the E0 prefix and ignores the fake-shift codes some keyboards send. |
| Timer and audio (`TimerISR`) | Replaces INT 08h, reprograms the PIT to 30 Hz, counts game ticks, steps the sound effect (`SfxTick`) and the music (`MusicTick`), and chains to the original handler at about 18.2 Hz so the DOS clock stays correct. |
| Video | Mode 13h, a custom 26-colour palette, an off-screen buffer in the segment after the program, one `rep movsw` copy to the screen per frame. |
| Drawing | `DrawSprite` (transparency, mirroring, 16x32 sprites, clipping), `DrawTile16` (fast opaque tile), `FillRect`, an 8x8 font (`DrawTextShadow`, `DrawBigTextShadow`, `DrawNumberShadow`) and `DrawPanelBox` for the framed screens. |
| Scenery | `DrawClouds` (parallax plus drift), `DrawHillWorld` and `DrawBushWorld` (only drawn where the ground below them is solid), brick `DrawGround`. |
| Player | Walk, run, friction, braking, jump, gravity, landing, level edges, Small/Super forms, invulnerability blink. |
| Solid objects | Pipes, walls, ramps and question blocks each have a side check and a vertical check (land on top, bump the underside). |
| Enemies | Table-driven Goombas and Dark Creepers with patrol limits, per-type speed, stomp test and side-contact test. |
| Items | Question blocks, up to 4 mushrooms with their own physics, world coins and coin pop-ups, the 100-coin extra life. |
| HUD | Score, lives (hearts), coins, `PAGE n/32` and time. |
| Screens | `StartScreen`, `DeathScreen`, `GameOverScreen`, `LevelCompleteScreen`. |

### Physics (8.8 fixed point, per frame at 30 fps)

| Constant | Value | Meaning |
| --- | --- | --- |
| `WALK_ACCEL` | 0.1875 px | Speed gained per frame while a direction key is held |
| `FRICTION` | 0.09375 px | Speed lost per frame with no key held |
| `BRAKE_DECEL` | 0.375 px | Speed lost per frame when pressing the opposite direction |
| `MAX_WALK_SPEED` / `MAX_RUN_SPEED` | 2.0 / 3.125 px | Speed limits |
| `GRAVITY` | 0.5 px | Added to vertical speed every frame |
| `JUMP_START_SPEED` | -8.25 px | Launch speed (about 70 px high, roughly 1.1 s in the air) |
| `JUMP_CUTOFF_SPEED` | -3.0 px | Upward speed is cut to this when Space is released early |
| `MAX_FALL_SPEED` | 6.0 px | Terminal fall speed |
| `STOMP_BOUNCE_SPEED` | -7.0 px | Bounce after stomping an enemy |

The jump is higher and faster than in the first version; walking and running were sped up as well.

### Editing the level

All level data sits in tables at the end of `mario.asm`, so you can change the level without touching the code:

| Table | Contents |
| --- | --- |
| `demo_ground_row` | 640 bytes, one per tile column: 1 = ground, 0 = pit |
| `pipe_x`, `pipe_y`, `pipe_height` | 21 pipes (x and top y in pixels, height in pixels) |
| `wall_x`, `wall_y`, `wall_w_tiles`, `wall_h_tiles` | 34 brick structures |
| `ramp_x`, `ramp_y`, `ramp_steps`, `ramp_dir` | 16 staircases (`ramp_dir` 1 = rising to the right, 0 = falling) |
| `question_start_x`, `_y`, `_content` | 25 question blocks (0 = coin, 1 = mushroom) |
| `enemy_start_x`, `_y`, `_left`, `_right`, `_type` | 75 enemies (type 0 = Goomba, 1 = Dark Creeper) |
| `wcoin_x`, `wcoin_y` | 131 coins on the track |

If you change a count, update the matching constant at the top (`PIPE_COUNT`, `WALL_COUNT`, `RAMP_COUNT`, `QUESTION_COUNT`, `ENEMY_COUNT`, `WCOIN_COUNT`).

### Memory

The program is a `.COM` file (one 64 KB segment, loaded at offset 100h) of about 21 KB. The frame buffer is the 64,000-byte block in the segment right after it (`CS + 1000h`), and the program checks at start-up that enough memory is free.

## Notes for developers

- The source uses `CPU 186`, so only 8086/186 instructions are allowed. A conditional jump reaches only 127 bytes, so far branches are written as an inverted condition over a `jmp near`. A build with an older NASM that reports `short jump is out of range` needs the same pattern on the reported line.
- Every procedure preserves the registers it does not return, and parameters are passed on the stack (`push` the arguments, `call`, and the callee ends with `ret N`).
- Death is signalled with the `pending_death` flag and handled once per frame in the main loop, not inside the physics code, so the screens never run in the middle of a collision routine.
- Single-letter names (`_ r s b n y w k c d l o a g e p m z q`) are palette aliases used only to draw the sprite bitmaps in the data section.

## Known limitations

- After a death the level restarts from page 1 (no checkpoints), which is long on a 32-page level.
- The score is a 16-bit value. A near-perfect run (all coins, all mushrooms, all stomps and a large time bonus) can exceed 65,535 and wrap around.
- Every death plays the game-over jingle, not only the last one.
- Stomping or touching enemies uses simple box tests; Mario can overlap pit walls while falling into a pit.
- A key tapped and released within a single frame (under 33 ms) can be missed.
- Tested in an emulator only, on a 2.16 NASM build. The screenshots above come from that run. A full playthrough of all 32 pages and real DOSBox timing and sound have not been verified.

## Credits

- Course: EL2003 COAL, FAST University.
- Sprite art for Mario follows Figure 14 of the course project manual.
- Theme melody from the supplied PIT-divisor snippet.
- Developed with assistance from Claude (Anthropic).
