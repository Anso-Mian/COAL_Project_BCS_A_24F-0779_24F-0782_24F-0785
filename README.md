# Super Mario Engine in 16-bit NASM

A small side-scrolling platformer in the style of *Super Mario Bros.*, written entirely in **16-bit x86 assembly (NASM)** as a `.COM` program for DOS. It runs in VGA Mode 13h (320x200, 256 colours) and has its own keyboard and timer interrupt handlers, an off-screen frame buffer, fixed-point physics, a scrolling camera, enemies, blocks, collectible coins, pipes, a goal flag, an on-screen HUD, lives and a score.

Course project for **EL2003 Computer Organization and Assembly Language (COAL)**, FAST University.

| Start of the level | Mid-level: pipe, question blocks, bricks, coins | End of the level |
| --- | --- | --- |
| ![Start of the level](docs/screenshot-start.png) | ![Mid-level](docs/screenshot-midlevel.png) | ![End of the level](docs/screenshot-end.png) |

## Features

- **Mario** with Small and Super forms (16x16 and 16x32 sprites), standing, running and jumping poses, and left/right mirroring. Sprite art is pixel-copied from the project manual.
- **Smooth physics** in 8.8 fixed point: acceleration, walking and running speed limits, friction, braking, gravity, variable-height jump, terminal fall speed.
- **Scrolling camera** over a 2400-pixel (150-tile) level, 2.5 times longer than the first version.
- **Eight Goombas** that patrol, can be stomped from above, and hurt Mario on side contact.
- **Six question blocks** (four give a coin, two a mushroom), a **mushroom** that makes Small Mario Super, twelve floating **bricks**, five **pipes** with solid tops and sides, and **30 collectible coins** lying on the track (ground arcs and coin rows above the bricks), +200 each.
- **On-screen HUD**: lives as hearts, `SCORE`, `COIN` and `TIME` counters drawn with a built-in 8x8 font.
- **Goal flag**, **lives** (shown as hearts), **score**, **coins**, a **300-second level timer** with a time bonus, and **Level Complete** and **Game Over** screens.
- Hurt handling: a hit shrinks Super Mario to Small with 2 seconds of blinking invulnerability; a hit on Small Mario, a fall into a pit, or running out of time costs a life.

## Controls

| Key | Action |
| --- | --- |
| Left / Right arrow | Walk |
| Left Shift (hold) | Run |
| Space | Jump (hold for a high jump, tap for a small hop; no double jump) |
| P | Pause / resume |
| Enter | Continue on the Level Complete and Game Over screens |
| Esc | Quit to DOS |

Debug keys (still in the code, remove them for a final build): **S** toggles Small/Super Mario, **H** damages Mario as an enemy hit would.

## Rules

- **Lives:** start with 3. Lose one by touching a Goomba from the side (as Small Mario), falling into a pit, or when the timer reaches 0. After a death the level restarts, coins and score are kept and the collectible coins reappear.
- **Game Over:** at 0 lives. Pressing Enter starts a brand-new game (lives, coins and score reset).
- **Score:** +200 per coin (collected from the track or from a coin block), +1000 for a mushroom collected while already Super, plus a **time bonus of 50 points per second left** when you reach the flag.
- **Goal:** touch the flag pole at the end of the level.

## Build and run

Requirements: [NASM](https://www.nasm.us/) and [DOSBox](https://www.dosbox.com/) (or any DOS / VGA-capable environment).

```
nasm -f bin mario.asm -o MARIO.COM
```

On Windows you can also run `build.bat`. Then start DOSBox, mount the folder and run the program:

```
mount c C:\path\to\this\folder
c:
MARIO.COM
```

The program restores the original keyboard and timer interrupts and the text screen when you press Esc.

## How it works

The code is a single file organised into modules. The main loop runs once per timer tick (30 per second), so game speed does not depend on the CPU speed.

| Module | What it does |
| --- | --- |
| Keyboard (`KeyboardISR`) | Replaces INT 09h. Keeps a 128-entry table of held keys so several keys work at once. Handles the E0 prefix and ignores the fake-shift codes some keyboards send. |
| Timer (`TimerISR`) | Replaces INT 08h and reprograms the PIT to 30 Hz. Counts ticks for the game loop and chains to the original handler at about 18.2 Hz so the DOS clock stays correct. |
| Video | Switches to Mode 13h, loads a custom 11-colour palette, draws everything into an off-screen buffer (a second 64 KB segment) and copies it to the screen once per frame with `rep movsw`. |
| Sprites (`DrawSprite`) | Draws 16x16 or 16x32 bitmaps with transparency, mirroring, blinking and clipping on all four screen edges. |
| Player (`PlayerHandleInput`, `PlayerMoveX/Y`, ...) | Walk, run, friction, braking, jump, gravity, landing, level edges. Position is stored as whole pixels plus a fraction byte; velocity is a signed 8.8 word. |
| Camera (`CameraUpdate`) | Follows Mario once he passes screen x = 160, never scrolls backwards, stops at the end of the level, and acts as an invisible left wall. |
| World objects | Goombas, question blocks, mushroom, coin-block animation, collectible track coins (`WorldCoinUpdate/Draw`), bricks, pipes, flag, Level Complete and Game Over screens. |
| HUD (`DrawHUD`) | Hearts for lives plus SCORE, COIN and TIME read-outs, drawn into the frame buffer with `DrawGlyph` / `DrawHudNumber`. |

### Physics constants (8.8 fixed point, per frame at 30 fps)

| Constant | Value | Meaning |
| --- | --- | --- |
| `WALK_ACCEL` | 0.125 px | Speed gained per frame while a direction key is held |
| `FRICTION` | 0.0625 px | Speed lost per frame with no key held |
| `BRAKE_DECEL` | 0.25 px | Speed lost per frame when pressing the opposite direction |
| `MAX_WALK_SPEED` / `MAX_RUN_SPEED` | 1.5 / 2.5 px | Speed limits |
| `GRAVITY` | 0.25 px | Added to vertical speed every frame |
| `JUMP_START_SPEED` | -5.5 px | Initial upward speed |
| `JUMP_CUTOFF_SPEED` | -2.0 px | Upward speed is cut to this when Space is released early |
| `MAX_FALL_SPEED` | 4.0 px | Terminal fall speed |

### Level layout

The level is 150 tiles (2400 px) wide with seven pits, eight Goombas, six question blocks, twelve bricks (three floating bridges), five pipes, 30 coins and the goal flag at x = 2368. The ground is a one-byte-per-column table (`demo_ground_row`, 1 = ground, 0 = pit); every object is defined by a small data table at the end of `mario.asm` (`enemy_start_*`, `question_start_*`, `brick_*`, `pipe_*`, `wcoin_x/y`), so the level can be edited without touching the code. Keep question blocks out of the take-off and landing zone of pits: a jump that hits a block from below loses its height.

### Memory

The program is a `.COM` file (one 64 KB segment, loaded at offset 100h). The frame buffer is the 64 000-byte block in the segment right after it (`CS + 1000h`), and the program checks at start-up that enough memory is free.

## Notes for developers

- The source uses `CPU 186`, so only 8086/186 instructions are allowed. On that CPU a conditional jump reaches only 127 bytes. Where a target is further away, the code uses the pattern below (labels named `.far_skip_N`):

  ```nasm
  je      .far_skip_177        ; inverted condition
  jmp     near exit_game       ; long jump
  .far_skip_177:
  ```

  If a new routine makes NASM report `short jump is out of range`, apply the same pattern to that line.
- Every procedure preserves the registers it does not return, and parameters are passed on the stack (`push` the arguments, `call`, and the callee ends with `ret N`).
- Single-letter names (`_ r s b n y`) are palette aliases used only to draw the sprite bitmaps in the data section.

## Known limitations

- One hard-coded level; no title screen, no sound, no high-score table.
- Goombas walk only on the ground, and stomping one gives no score.
- Tested in an emulator only: a scripted run with Goombas removed reaches the flag, and the win and game-over flows work. The level has not been play-tested against all eight Goombas, and not on real DOSBox hardware timing.
- Bricks are solid platforms but cannot be broken.
- Collision uses simple box tests, so Mario can overlap pit walls when he falls into a pit.
- A key tapped and released within a single frame (under 33 ms) can be missed.

## Credits

- Course: EL2003 COAL, FAST University.
- Sprite art follows Figure 14 of the course project manual.
- Developed with assistance from Claude (Anthropic).