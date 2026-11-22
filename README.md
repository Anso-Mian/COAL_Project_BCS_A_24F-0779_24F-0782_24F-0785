# Super Mario Engine: Player Module (x86 Assembly)

A 16-bit real-mode x86 assembly implementation of the Mario player, camera, input and timing systems, written for the **EL2003 Computer Organization & Assembly Language (COAL)** semester project at FAST NUCES.

It builds into a single DOS `.COM` file and runs in DOSBox using VGA Mode 13h (320x200, 256 colours).

> **Status:** work in progress. This repo covers the player-side modules plus a small test floor. Enemies, mushrooms, the full tile map and level loading are not included yet.

---

## Features

- **Smooth 30 FPS game loop** driven by a reprogrammed hardware timer (INT 08h), not a delay loop
- **Multi-key keyboard handling** through a custom INT 09h handler, so Right + Shift + Space work at the same time
- **Fixed-point physics** (8.8 format): acceleration, friction, braking, gravity, variable-height jumping
- **Scrolling camera** following Mario through a 960 px (60 tile) wide level
- **Flicker-free rendering** using an off-screen frame buffer copied to video memory once per frame
- **Sprite renderer** with transparency, horizontal mirroring, 16x16 / 16x32 sizes and clipping on all four screen edges
- **Small and Super Mario** forms, each with stand / run / jump poses
- **Hurt blink effect**: 2 seconds of invulnerability after Super shrinks to Small
- **Pit detection** with respawn, and an invisible wall on the left edge of the camera
- Restores the original keyboard and timer interrupts, the 18.2 Hz PIT rate, and text mode on exit

---

## Controls

| Key | Action |
|---|---|
| Left / Right arrow | Walk |
| Left Shift (hold) | Run |
| Space | Jump (hold = higher, tap = small hop) |
| P | Pause / resume |
| Esc | Exit to DOS |
| S | *Test key:* toggle Small / Super Mario |
| H | *Test key:* hurt (Super becomes Small, 2 s blinking) |

The **S** and **H** keys exist only to preview both hero forms and the blink effect before the enemy and mushroom modules exist. Remove them later.

---

## Build and Run

**Requirements**
- [NASM](https://www.nasm.us/)
- [DOSBox](https://www.dosbox.com/)

**Assemble**
```bash
nasm -f bin mario_player.asm -o MARIO.COM
```

**Run**
```
DOSBox -> mount the folder containing MARIO.COM -> MARIO.COM
```

Example inside DOSBox:
```
mount c /path/to/project
c:
MARIO.COM
```

---

## How It Works

### Module overview

| Module | Responsibility | Main routines |
|---|---|---|
| 2 | Video mode and palette | `SetVideoMode13` |
| 4 | Sprite drawing | `DrawSprite` |
| 5 | Frame buffer | `ClearFrame`, `PresentFrame`, `FillRect` |
| 6 | Camera | `CameraUpdate` |
| 7 | Keyboard (INT 09h) | `KeyboardISR`, `InstallKeyboard`, `RemoveKeyboard`, `KeyPressedOnce` |
| 8 | Timer (INT 08h) | `TimerISR`, `InstallTimer`, `RemoveTimer` |
| 9 | Player movement and physics | `PlayerApplyGravity`, `PlayerHandleInput`, `PlayerMoveX`, `PlayerMoveY`, `FeetOnGround` |

### Game loop

Each frame follows this order:

1. Wait for the timer ISR to count a new tick (`hlt` until `tick_count` changes)
2. Check Esc (exit) and P (pause)
3. Handle test keys S and H
4. Update the hero: gravity, input, horizontal move, vertical move
5. Update the camera and timers (invulnerability, run animation)
6. Draw the ground and the player into the off-screen buffer
7. Copy the buffer to video memory with one `rep movsw`

### Keyboard

`KeyboardISR` keeps a 128-byte `key_state` table indexed by scan code (1 = held, 0 = released). It ignores the `E0h` prefix byte and the "fake shift" codes (`2Ah` / `36h`) some keyboards send around arrow keys, so they are not mistaken for the real Left Shift. `KeyPressedOnce` uses a one-byte latch per key for edge detection (one toggle per press).

### Timer

The PIT is set to a divisor of `39773`, giving 30 ticks per second. The original INT 08h handler is chained using an accumulator, so it still runs on average 18.2 times per second and the DOS clock stays correct.

### Frame buffer

The buffer is one 64 KB block placed right after the program's own segment (`CS + 1000h`). The program checks the PSP's top-of-memory word first and exits with an error message if there is not enough free memory.

### Physics (8.8 fixed point)

Velocities are signed 8.8 words. Positions are stored as a **whole-pixel word + a fraction byte**, because a true 8.8 word cannot hold an x position up to 960 (960 x 256 > 65535).

| Constant | Value | Meaning |
|---|---|---|
| `WALK_ACCEL` | 0.125 px/frame^2 | Direction key held |
| `FRICTION` | 0.0625 px/frame^2 | No direction key |
| `BRAKE_DECEL` | 0.25 px/frame^2 | Holding the opposite direction |
| `MAX_WALK_SPEED` | 1.5 px/frame | Walking limit |
| `MAX_RUN_SPEED` | 2.5 px/frame | Running limit (Shift) |
| `GRAVITY` | 0.25 px/frame^2 | Added to `vel_y` every frame |
| `JUMP_START_SPEED` | -5.5 px/frame | Initial jump velocity |
| `JUMP_CUTOFF_SPEED` | -2.0 px/frame | Upward speed cap when Space is released early |
| `MAX_FALL_SPEED` | 4.0 px/frame | Terminal velocity |

### Camera rule

1. `screen_x = world_x - camera_x`
2. If `screen_x > 160`, the new camera is `world_x - 160`
3. The camera is clamped to a maximum of 640
4. The camera never moves backwards
5. If Mario would pass the left edge of the camera, he is stopped by an invisible wall

---

## Test Level

The level is a 60-column ground row (`demo_ground_row`). `1` is solid ground and `0` is a pit. Pits are at columns 22-23 and 49-51. In the full game, `FeetOnGround` is meant to be replaced by a proper tile lookup.

---

## Sprites

Sprites are stored as one byte per pixel (16 per row), with palette index 0 as transparent. Single-letter EQUs (`_`, `r`, `s`, `b`, `n`, `y`) are used only to make the bitmaps readable in the source.

| Letter | Colour |
|---|---|
| `_` | Transparent |
| `r` | Red (cap, shirt) |
| `s` | Skin |
| `b` | Blue (dungarees) |
| `n` | Brown (hair, moustache, boots) |
| `y` | Yellow (buttons) |

Super Mario is 16x32, made by doubling every row of the small sprite.

---

## Known Limitations

- Ground is a flat demo row only: no tile map, platforms or blocks yet
- Falling into a pit simply resets the hero (no life counter yet)
- Getting hurt while Small does nothing (death is not implemented)
- `stomp_chain` is reserved for the future enemy module
- Not tested on real DOS hardware, only intended for DOSBox

---

## Planned

- Tile map and `GetTile` collision
- Enemies and stomping
- Mushroom power-up, replacing the S and H test keys
- Lives, score and HUD

---

## Screenshots

<!-- Add screenshots or a GIF here, for example: -->
<!-- ![Gameplay](screenshots/gameplay.png) -->

---

## Author

**Anso**
FAST NUCES, Computer Science
Course: EL2003 Computer Organization & Assembly Language
