# Super Mario Bros (16-bit x86 NASM DOS Engine)

**Course:** EL-2003 Computer Organization and Assembly Language (BCS Fall 2026)  
**Institution:** National University of Computer and Emerging Sciences (FAST-NUCES), Chiniot-Faisalabad Campus   
**Team Members:**
- Muhammad Ans Rizwan (`24F-0779`) - Foundation, Video Mode, Graphics Buffer, Physics, and Scenery Modules
- Hassan Irfan (`24F-0782`) - Keyboard/Timer Interrupts, Collision Engine, and Audio Modules
- Shaheer Hayat (`24F-0785`) - Enemies/Koopas, Collectibles, 32-Page Level, HUD, and UI/State Screens

**Repository:** `https://github.com/Anso-Mian/COAL_Project_BCS_A_24F-0779_24F-0782_24F-0785`

---

## Overview

A 16-bit DOS `.COM` platformer written in pure NASM assembly (`BITS 16`, `CPU 186`, `ORG 100h`) running in VGA Mode 13h (`320x200x256`). Designed to meet the EL-2003 COAL semester project rules across a 32-page (`10,240 px`, `640` tile columns) World 1-1 layout.

### Key Features
- **Custom Interrupts:** `INT 09h` hardware keyboard scancode handler (`E0h`/`E1h` extended-key aware, zero BIOS delay) and `INT 08h` PIT Channel 0 timer reprogrammed to `30.0 Hz` (`PIT_DIVISOR = 39773`), chained to the original `18.2 Hz` BIOS tick.
- **Double-Buffered VGA Rendering:** `64,000`-byte off-screen frame buffer allocated at segment `CS + 1000h` (verified against PSP `[0002h]` top-of-memory), copied to `0A000h` via `REP MOVSW` after vertical retrace sync (`3DAh`).
- **Vibrant 26-Color Palette & 32-Page Scenery:** Blue sky gradient, parallax moving clouds, hills, bushes, brick ground tiles, `21` pipes, `34` indestructible brick walls, `16` stepped brick ramps, `30` breakable bricks, `25` question blocks, `131` world coins, `11` mushroom power-ups, `7`-tile height-scored flagpole (`FLAG_X = 10048`), and end castle (`CASTLE_X = 10112`).
- **State Machine Dispatch Table:** Jump table (`state_table`) dispatching `STATE_TITLE` (0), `STATE_PLAYING` (1), `STATE_PAUSED` (2), `STATE_DYING` (3), `STATE_LIFE_LOST` (4), `STATE_WIN_SEQUENCE` (5), `STATE_LEVEL_COMPLETE` (6), `STATE_GAME_OVER` (7), and `STATE_EXIT` (8).
- **Enemies & Combat:** `75` total enemies (`MAX_ACTIVE_ENEMIES = 8` on screen/distance-awake), including Goombas (`0.5 px/f`, flattened `spr_goomba_flat` stomp pose for 30 frames), fast Dark Creepers (`1.0 px/f`), and Koopa Troopas (`0.75 px/f`, turning at edges/pits, turning into kickable stationary/sliding shells at `3 px/f` that bounce off solid geometry and eliminate walking enemies).
- **Manual-Compliant Scoring & HUD:** 32-bit score (`score_lo` / `score_hi`, clamped at `999,999`) updated via `ADD`/`ADC` in `AddScore` and printed via 32-bit repeated division by 10 (`DrawNumber32Shadow`). Top `16 px` black HUD shows `SCORE`, `COINS` (`100 -> 00` + `1-UP`), `WORLD 1-1`, `TIME` (`300` down to `0` at 1 unit/sec), `LIVES`, and `HEALTH` (two hearts driven by `form`).
- **Audio Engine:** PC Speaker SFX (`jump`, `coin`, `mushroom`, `brick`, `stomp`, `damage`, `death`, `win`) overriding a non-blocking looping Super Mario theme sequencer (`MusicTick`).

---

## Build and Run

### Requirements
- **NASM** (`nasm` 2.x or older lab NASM; all conditional jumps are short `<= 85` bytes or inverted `Jcc` + `jmp near` trampolines, and macro arguments are kept within 1 parameter)
- **DOSBox** (or MS-DOS / FreeDOS compatible environment)

### Commands
Inside DOSBox:
```text
mount c D:\University\Semester4\COAL\Project\COAL_SUPERMARIO_PROJECT
c:
nasm -f bin supermario.asm -o MARIO.COM
MARIO.COM
```

---

## Controls

| Key | Scancode | Action |
|---|---|---|
| `Up` / `Down` | `48h` / `50h` | Move highlight on Title menu (`START GAME` / `EXIT`) |
| `Enter` | `1Ch` | Start / confirm / continue on Title, Life-Lost, Level Complete, Game Over screens |
| `Left` / `Right` | `4Bh` / `4Dh` | Walk left / right (`camera_x` scrolls forward only; left screen wall blocks walking backward off-screen) |
| `Left Shift` | `2Ah` | Hold to sprint (`MAX_RUN_SPEED`) |
| `Space` | `39h` | Jump (variable height: releasing early caps upward velocity at `JUMP_CUTOFF_SPEED`) |
| `P` | `19h` | Pause / Resume gameplay |
| `Esc` | `01h` | On Title: exit to DOS; during gameplay/pause/end screens: return to Title |

### Debug / Demo Verification Keys (Active in `STATE_PLAYING`)
| Key | Scancode | Effect |
|---|---|---|
| `S` | `1Fh` | Toggle Mario form between Small (`form = 0`, 1 filled heart) and Super (`form = 1`, 2 filled hearts) |
| `H` | `23h` | Trigger `DamagePlayer` directly (shrinks Super with 2 s blink invulnerability, or triggers death if Small and not invulnerable) |
| `T` | `14h` | Set `time_left` to `5` seconds (for testing countdown timeout and time bonus) |
| `C` | `2Eh` | Set `coin_count` to `99` (collect one more coin to verify `100 -> 00` wrap + `1-UP`) |

---

## Memory Layout (.COM Model)

```text
CS:0000h - CS:00FFh   DOS PSP (word [0002h] checked for >= CS + 1000h + 0FA0h paragraphs)
CS:0100h              ORG 100h Code + Data (~26.7 KB total; well inside 64 KB segment limit)
CS+1000h:0000h        Off-screen Frame Buffer (320 x 200 = 64,000 bytes = 0FA0h paragraphs)
A000h:0000h           VGA Mode 13h Video RAM
```

*Design note:* Using `CS + 1000h` for the off-screen buffer keeps the code/data footprint inside the `.COM` `64 KB` ceiling cleanly without needing DOS `4Ah`/`48h` MCB resizing boilerplate, while performing a startup PSP `[0002h]` memory check and aborting gracefully with DOS `09h` if insufficient memory is available.

---

## Physics & Design Notes vs. Appendix A.5

This engine uses `8.8` fixed-point kinematics tuned for `30 Hz` frame pacing (`1 tick = 33.3 ms`):
- `GRAVITY = 0080h` (`0.50 px/frame^2`), `JUMP_START_SPEED = 0F7C0h` (`-8.25 px/frame`), `JUMP_CUTOFF_SPEED = 0FD00h` (`-3.0 px/frame`), `MAX_FALL_SPEED = 0600h` (`+6.0 px/frame`).
- Variable jump height, walk/run horizontal inertia (`WALK_ACCEL = 0030h`, `FRICTION = 0018h`, `BRAKE_DECEL = 0060h`), and stomp bounce (`STOMP_BOUNCE_SPEED = 0F900h`, `-7.0 px/frame`) preserve smooth `30 fps` arcade feel rather than rigid integer-only steps.
- Screen scrolling follows the one-way camera rule: `camera_x` only increases when `x_int >= camera_x + 160` (`max(camera_x, x_int - 160)` clamped to `CAMERA_MAX = 9920`), and `PlayerMoveX` clamps `x_int >= camera_x`.

---

## Screenshots

| Title Screen | Gameplay HUD & Question Block |
|---|---|
| ![Title Screen](docs/01_title_screen.png) | ![Gameplay HUD and Question Block](docs/03_gameplay_hud_question_coin.png) |

| Drifting Clouds on Title | Mushroom Power-Up |
|---|---|
| ![Drifting Clouds on Title](docs/02_title_drifting_clouds.png) | ![Mushroom Power-Up](docs/04_mushroom_powerup_spawn.png) |

| Super Mario & Flattened Goomba | Breakable Bricks |
|---|---|
| ![Super Mario and Flattened Goomba](docs/05_super_mario_flattened_goomba.png) | ![Breakable Bricks](docs/06_super_mario_brick_hit.png) |

| Breakable Brick Destroyed (+50) | Koopa Troopa |
|---|---|
| ![Breakable Brick Destroyed](docs/07_breakable_brick_destroyed.png) | ![Koopa Troopa](docs/15_koopa_troopa_and_platforms.png) |

| Koopa Shell & Coins | Multi-Stomp Chain |
|---|---|
| ![Koopa Shell and Coins](docs/13_koopa_shell_and_coins.png) | ![Multi-Stomp Chain](docs/14_stomp_chain_flattened_goombas.png) |

| Pause Screen | Timer Timeout (`000`) |
|---|---|
| ![Pause Screen](docs/12_pause_screen.png) | ![Timer Timeout](docs/11_timer_timeout_zero.png) |

| Death Animation | Life-Lost Screen (`WORLD 1-1`) |
|---|---|
| ![Death Animation](docs/09_small_mario_death_animation.png) | ![Life-Lost Screen](docs/10_life_lost_screen.png) |

| Game Over Screen |
|---|
| ![Game Over Screen](docs/08_game_over_screen.png) |

---

## Directory Contents

- `supermario.asm` - Complete manual-compliant 16-bit NASM source code
- `MARIO.COM` - Assembled 16-bit DOS executable
- `nasm.exe` / `AFD.EXE` - NASM assembler and debugger
- `COAL_Project_BCS_A_24F-0779_24F-0782_24F-0785.docx` - Final formatted course project report
- `docs/` - DOSBox gameplay screenshots displayed above
