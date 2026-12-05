; ============================================================================
;  SUPER MARIO ENGINE  -  32-PAGE RETRO EDITION (16-bit NASM, DOS)
;  Mode 13h graphics (320x200x256), custom INT 09h keyboard & INT 08h 30 Hz
;  timer handlers, off-screen frame buffer, fixed-point physics, 32-page
;  scrolling camera (10,240 px), moving parallax clouds, hills & bushes,
;  brick-textured ground, brick walls & floating bridges, brick staircase
;  ramps, green pipes, question blocks, mushrooms, coins, escalating Goombas &
;  Dark Creepers, goal flagpole & castle, PC speaker SFX + Mario theme song,
;  Start Screen, Death Screen, Game Over End Screen, and Victory End Screen.
;
;  Build :  nasm -f bin mario.asm -o MARIO.COM
;  Run   :  DOSBox  ->  MARIO.COM
;
;  CONTROLS
;      Left / Right arrow ... walk            Left Shift ... run (hold)
;      Space ................ jump (hold = higher, tap = small hop)
;      P .................... pause / resume   Esc ........... exit to DOS
;      Enter ................ start game / continue on Death & End screens
;      S .................... TEST KEY: toggle Small <-> Super Mario
;      H .................... TEST KEY: hurt (as an enemy hit)
; ============================================================================

BITS 16
CPU 186                         ; 8086 + 186 extras (shift by imm, push imm)
ORG 100h                        ; .COM program: code starts at offset 100h

; ----------------------------------------------------------------------------
;  CONSTANTS
; ----------------------------------------------------------------------------
SCREEN_W            EQU 320     ; Mode 13h width in pixels
SCREEN_H            EQU 200     ; Mode 13h height in pixels
SKY_BAND_H          EQU 48      ; deeper upper sky band height
PLAYFIELD_H         EQU 192     ; 12 tile rows x 16; bottom 8 px black strip
TILE_SIZE           EQU 16      ; tile and small sprite size in pixels
VIDEO_SEG           EQU 0A000h  ; VGA graphics memory segment
FB_PARAGRAPHS       EQU 0FA0h   ; 64000 bytes / 16 = 4000 paragraphs
FB_WORDS            EQU 32000   ; 64000 bytes / 2 (REP STOSW / MOVSW)

START_LIVES         EQU 3
MAX_LIVES           EQU 5
CONTENT_COIN        EQU 0       ; question block holds a coin
CONTENT_MUSHROOM    EQU 1       ; question block holds a mushroom

; --- 32-page level geometry (32 * 320 = 10240 px = 640 columns) -----------
PAGES_TOTAL         EQU 32
LEVEL_COLS          EQU 640
LEVEL_WIDTH_PX      EQU LEVEL_COLS*TILE_SIZE    ; 10240 pixels (32 pages)
CAMERA_MAX          EQU LEVEL_WIDTH_PX-SCREEN_W ; 9920 = last camera position
CAMERA_FOLLOW_X     EQU 160                     ; center camera around Mario
MARIO_MAX_X         EQU LEVEL_WIDTH_PX-TILE_SIZE ; 10224
GROUND_TOP          EQU 160                     ; y of ground surface = Mario feet
START_X             EQU 32
PIT_Y               EQU 192

PIPE_COUNT          EQU 21
PIPE_WIDTH          EQU 32
PIPE_TOP_WIDTH      EQU 40
PIPE_TOP_HEIGHT     EQU 8

WALL_COUNT          EQU 34
RAMP_COUNT          EQU 16
QUESTION_COUNT      EQU 25
ENEMY_COUNT         EQU 75
WCOIN_COUNT         EQU 131
MUSHROOM_MAX        EQU 4

FLAG_X              EQU 10048
FLAG_Y              EQU 48
CASTLE_X            EQU 10112
CASTLE_Y            EQU 96

START_TIME          EQU 400
COIN_SCORE          EQU 200
STOMP_SCORE         EQU 100
MUSH_SCORE          EQU 1000

; --- scan codes -------------------------------------------------------------
SC_ESC              EQU 01h
SC_LEFT             EQU 4Bh
SC_RIGHT            EQU 4Dh
SC_SPACE            EQU 39h
SC_LSHIFT           EQU 2Ah
SC_P                EQU 19h
SC_S                EQU 1Fh
SC_H                EQU 23h
SC_ENTER            EQU 1Ch

; --- snappy 8.8 fixed-point physics (30 fps) --------------------------------
WALK_ACCEL          EQU 0030h   ;  0.1875 px/f^2
FRICTION            EQU 0018h   ;  0.09375 px/f^2
BRAKE_DECEL         EQU 0060h   ;  0.375 px/f^2
MAX_WALK_SPEED      EQU 0200h   ;  2.0 px/f
MAX_RUN_SPEED       EQU 0320h   ;  3.125 px/f
GRAVITY             EQU 0080h   ;  0.50 px/f^2 (fast & punchy)
JUMP_START_SPEED    EQU 0F7C0h  ; -8.25 px/f (fast launch, ~72 px peak)
JUMP_CUTOFF_SPEED   EQU 0FD00h  ; -3.0 px/f (short hop cutoff)
MAX_FALL_SPEED      EQU 0600h   ;  6.0 px/f
STOMP_BOUNCE_SPEED  EQU 0F900h  ; -7.0 px/f bounce on stomp

; --- timing -----------------------------------------------------------------
PIT_DIVISOR         EQU 39773   ; 1193182 Hz / 39773 = 30.0 Hz
INVULN_FRAMES       EQU 60      ; 2 seconds
ANIM_FRAMES_SHIFT   EQU 2       ; toggle walk pose every 4 frames

; --- music (30 Hz timer conversion from 18.2 Hz ticks) ----------------------
%define DUR(n)  (((n)*30+9)/18)
MUSIC_END_MARKER    EQU 0FFFFh

; --- PIT note divisors (1193180 / Hz) ---------------------------------------
N_C4                EQU 4560
N_D4                EQU 4063
N_E4                EQU 3619
N_F4                EQU 3416
N_G4                EQU 3043
N_A4                EQU 2711
N_AS4               EQU 2559
N_B4                EQU 2415
N_C5                EQU 2280
N_D5                EQU 2031
N_E5                EQU 1809
N_F5                EQU 1708
N_G5                EQU 1521
N_A5                EQU 1355
N_B5                EQU 1207
N_C6                EQU 1140
N_E6                EQU 905
N_RST               EQU 0

; --- sprite flags -----------------------------------------------------------
SPR_MIRROR          EQU 1
SPR_HIDE            EQU 2
SPR_TALL            EQU 4

; --- poses & facing ---------------------------------------------------------
POSE_STAND          EQU 0
POSE_RUN            EQU 1
POSE_JUMP           EQU 2
FACING_RIGHT        EQU 0
FACING_LEFT         EQU 1

; --- vibrant 26-color VGA palette -------------------------------------------
C_BLACK             EQU 0       ; transparent inside DrawSprite
C_SKY               EQU 1
C_RED               EQU 2
C_SKIN              EQU 3
C_BLUE              EQU 4
C_BROWN             EQU 5
C_YELLOW            EQU 6
C_GRASS             EQU 7
C_DIRT              EQU 8
C_WHITE             EQU 9
C_LGREEN            EQU 10
C_OUTLINE           EQU 11      ; solid near-black outline inside sprites
C_CLOUD_SHADE       EQU 12      ; cool cyan cloud shadow
C_DGREEN            EQU 13      ; deep hill & pipe shadow green
C_HILL_DOT          EQU 14      ; dark hill spot green
C_BRICK_LT          EQU 15      ; bright brick bevel highlight
C_BRICK_DK          EQU 16      ; deep brick mortar & shadow
C_GOLD_DK           EQU 17      ; warm amber shadow
C_DARK_BG           EQU 18      ; rich midnight navy panel background
C_CRIMSON           EQU 19      ; deep crimson accent
C_PURPLE            EQU 20      ; fast dark creeper body
C_MAGENTA           EQU 21      ; fast dark creeper highlight
C_CYAN              EQU 22      ; electric cyan UI highlight
C_SKY_TOP           EQU 23      ; deeper upper sky band
C_GRAY              EQU 24      ; castle stone gray
C_DGRAY             EQU 25      ; castle mortar / used block dark gray

PALETTE_COUNT       EQU 26

; --- short names for pixel art readability ----------------------------------
_                   EQU C_BLACK
r                   EQU C_RED
s                   EQU C_SKIN
b                   EQU C_BLUE
n                   EQU C_BROWN
y                   EQU C_YELLOW
w                   EQU C_WHITE
k                   EQU C_OUTLINE
c                   EQU C_CLOUD_SHADE
d                   EQU C_BRICK_DK
l                   EQU C_BRICK_LT
o                   EQU C_DIRT
a                   EQU C_GOLD_DK
g                   EQU C_GRASS
e                   EQU C_LGREEN
p                   EQU C_PURPLE
m                   EQU C_MAGENTA
z                   EQU C_GRAY
q                   EQU C_DGRAY

; ============================================================================
;  PROGRAM ENTRY
; ============================================================================
start:
        cld

        ; Reserve 64 KB off-screen frame buffer directly after .COM segment
        mov     ax,cs
        add     ax,1000h
        mov     [fb_seg],ax
        add     ax,FB_PARAGRAPHS
        cmp     ax,[2]
        jbe     .memory_ok
        mov     dx,msg_no_memory
        mov     ah,09h
        int     21h
        mov     ax,4C01h
        int     21h
.memory_ok:
        call    InstallKeyboard
        call    InstallTimer
        call    SetVideoMode13

; ----------------------------------------------------------------------------
;  Title -> Game -> Death/End loop (clean stack at top level!)
; ----------------------------------------------------------------------------
new_session:
        mov     byte [music_enabled],0
        mov     byte [sfx_active],0
        call    StopSpeaker

        call    StartScreen             ; AL = 1 if ESC pressed, 0 if ENTER
        test    al,al
        jz      .begin_game
        jmp     near exit_game

.begin_game:
        call    RestartGame
        mov     word [note_index],0
        mov     word [note_timer],0
        mov     byte [music_enabled],1
        mov     ax,[tick_count]
        mov     [last_tick],ax

; ============================================================================
;  MAIN GAME LOOP (30 Hz)
; ============================================================================
main_loop:
.wait_for_tick:
        hlt
        mov     ax,[tick_count]
        cmp     ax,[last_tick]
        je      .wait_for_tick
        mov     [last_tick],ax

        ; ---- ESC exits cleanly to DOS --------------------------------------
        cmp     byte [key_state+SC_ESC],0
        je      .no_esc
        jmp     near exit_game
.no_esc:

        ; ---- P toggles pause -----------------------------------------------
        push    word SC_P
        push    word p_latch
        call    KeyPressedOnce
        test    al,al
        jz      .pause_checked
        xor     byte [paused],1
.pause_checked:
        cmp     byte [paused],0
        je      .do_update
        jmp     near .draw_frame

.do_update:
        ; ---- TEST KEY S: toggle Small / Super Mario ------------------------
        push    word SC_S
        push    word s_latch
        call    KeyPressedOnce
        test    al,al
        jz      .s_done
        xor     byte [form],1
        mov     al,[form]
        inc     al
        mov     [hp],al
.s_done:

        ; ---- TEST KEY H: simulate enemy hit --------------------------------
        push    word SC_H
        push    word h_latch
        call    KeyPressedOnce
        test    al,al
        jz      .h_done
        call    PlayerHurt
.h_done:

        ; ---- Horizontal movement & horizontal solid collisions -------------
        call    PlayerApplyGravity
        call    PlayerHandleInput
        call    PlayerMoveX
        call    PipeCollisionSide
        call    WallCollisionSide
        call    RampCollisionSide
        call    QuestionCollisionSide

        ; ---- Check flag finish ---------------------------------------------
        call    CheckFlag
        cmp     byte [level_complete],1
        jne     .continue_y
        jmp     near .handle_victory

.continue_y:
        ; ---- Vertical movement & vertical solid collisions -----------------
        call    PlayerMoveY
        cmp     byte [pending_death],0
        je      .not_pit_dead
        jmp     near .handle_death

.not_pit_dead:
        call    PipeCollisionVert
        call    WallCollisionVert
        call    RampCollisionVert
        call    QuestionCollisionVert

        ; ---- Entities, coins, camera, timers, enemies ----------------------
        call    CoinUpdate
        call    WorldCoinUpdate
        call    MushroomUpdate
        call    CameraUpdate
        call    PlayerUpdateTimers
        call    UpdateLevelTime
        cmp     byte [pending_death],0
        je      .not_time_dead
        jmp     near .handle_death

.not_time_dead:
        call    EnemyUpdate
        cmp     byte [pending_death],0
        jne     .handle_death
        jmp     near .draw_frame

.handle_death:
        mov     byte [pending_death],0
        mov     byte [music_enabled],0
        call    StopSpeaker
        mov     si,sfx_gameover
        call    PlaySfx

        dec     byte [lives]
        jnz     .show_death_screen

        ; All lives lost -> Game Over End Screen -> Title Screen
        call    GameOverScreen
        test    al,al
        jz      .back_to_title
        jmp     near exit_game
.back_to_title:
        jmp     near new_session

.show_death_screen:
        call    DeathScreen
        test    al,al
        jz      .respawn_now
        jmp     near exit_game
.respawn_now:
        call    RespawnLevel
        mov     word [note_index],0
        mov     word [note_timer],0
        mov     byte [music_enabled],1
        mov     ax,[tick_count]
        mov     [last_tick],ax
        jmp     near .draw_frame

.handle_victory:
        mov     byte [music_enabled],0
        call    StopSpeaker
        mov     si,sfx_win
        call    PlaySfx
        call    LevelCompleteScreen
        test    al,al
        jz      .victory_to_title
        jmp     near exit_game
.victory_to_title:
        jmp     near new_session

.draw_frame:
        call    ClearFrame
        call    DrawClouds
        call    DrawScenery
        call    DrawGround
        call    DrawGoalCastle
        call    PipeDraw
        call    WallDraw
        call    RampDraw
        call    QuestionBlockDraw
        call    CoinDraw
        call    WorldCoinDraw
        call    MushroomDraw
        call    EnemyDraw
        call    DrawPlayer
        call    DrawLives
        call    DrawHUD
        cmp     byte [paused],0
        je      .present_now
        call    DrawPauseBanner
.present_now:
        call    PresentFrame
        jmp     near main_loop

; ----------------------------------------------------------------------------
;  Single clean exit path to DOS
; ----------------------------------------------------------------------------
exit_game:
        call    RemoveTimer
        call    StopSpeaker
        call    RemoveKeyboard
        mov     ax,0003h
        int     10h
        mov     ax,4C00h
        int     21h

; ============================================================================
;                       KEYBOARD HANDLER (INT 09h)
; ============================================================================
KeyboardISR:
        push    ax
        push    bx
        push    ds
        push    cs
        pop     ds

        in      al,60h
        cmp     al,0E0h
        je      .got_prefix
        cmp     al,0E1h
        je      .got_prefix

        mov     ah,[ext_pending]
        mov     byte [ext_pending],0
        mov     bl,al
        and     bl,7Fh
        xor     bh,bh

        test    ah,ah
        jz      .real_key
        cmp     bl,2Ah
        je      .send_eoi
        cmp     bl,36h
        je      .send_eoi
.real_key:
        test    al,80h
        jnz     .key_released

        mov     byte [key_state+bx],1
        cmp     bl,SC_LEFT
        jne     .check_right
        mov     byte [last_dir],FACING_LEFT
        jmp     .send_eoi
.check_right:
        cmp     bl,SC_RIGHT
        jne     .send_eoi
        mov     byte [last_dir],FACING_RIGHT
        jmp     .send_eoi

.key_released:
        mov     byte [key_state+bx],0
        jmp     .send_eoi

.got_prefix:
        mov     byte [ext_pending],1

.send_eoi:
        mov     al,20h
        out     20h,al
        pop     ds
        pop     bx
        pop     ax
        iret

InstallKeyboard:
        push    ax
        push    bx
        push    dx
        push    es
        mov     ax,3509h
        int     21h
        mov     [old_kb_off],bx
        mov     [old_kb_seg],es
        mov     dx,KeyboardISR
        mov     ax,2509h
        int     21h
        pop     es
        pop     dx
        pop     bx
        pop     ax
        ret

RemoveKeyboard:
        push    ax
        push    dx
        push    ds
        mov     dx,[old_kb_off]
        mov     ds,[old_kb_seg]
        mov     ax,2509h
        int     21h
        pop     ds
        pop     dx
        pop     ax
        ret

; KeyPressedOnce(scancode, latch_addr) -> AL = 1 on rising edge
KeyPressedOnce:
        push    bp
        mov     bp,sp
        push    bx
        push    si
        mov     bx,[bp+6]
        mov     si,[bp+4]
        xor     al,al
        cmp     byte [key_state+bx],0
        je      .not_held
        cmp     byte [si],0
        jne     .done
        mov     byte [si],1
        mov     al,1
        jmp     .done
.not_held:
        mov     byte [si],0
.done:
        pop     si
        pop     bx
        pop     bp
        ret     4

; ============================================================================
;                       TIMER (INT 08h, 30 Hz) & AUDIO
; ============================================================================
TimerISR:
        push    ax
        push    ds
        push    cs
        pop     ds
        inc     word [tick_count]
        inc     word [anim_global]
        call    SfxTick
        call    MusicTick

        mov     ax,[bios_acc]
        add     ax,PIT_DIVISOR
        mov     [bios_acc],ax
        jnc     .only_eoi
        pop     ds
        pop     ax
        jmp     far [cs:old_timer]
.only_eoi:
        mov     al,20h
        out     20h,al
        pop     ds
        pop     ax
        iret

InstallTimer:
        push    ax
        push    bx
        push    dx
        push    es
        mov     ax,3508h
        int     21h
        mov     [old_timer],bx
        mov     [old_timer+2],es
        mov     dx,TimerISR
        mov     ax,2508h
        int     21h
        cli
        mov     al,36h
        out     43h,al
        mov     ax,PIT_DIVISOR
        out     40h,al
        mov     al,ah
        out     40h,al
        sti
        pop     es
        pop     dx
        pop     bx
        pop     ax
        ret

RemoveTimer:
        push    ax
        push    dx
        push    ds
        mov     dx,[old_timer]
        mov     ds,[old_timer+2]
        mov     ax,2508h
        int     21h
        pop     ds
        cli
        mov     al,36h
        out     43h,al
        xor     al,al
        out     40h,al
        out     40h,al
        sti
        pop     dx
        pop     ax
        ret

; ----------------------------------------------------------------------------
;  PlaySfx - Start a priority PC speaker sound effect (SI = table address)
; ----------------------------------------------------------------------------
PlaySfx:
        push    ax
        push    bx
        push    si
        pushf
        cli
        mov     ax,[si]                 ; first divisor
        cmp     ax,MUSIC_END_MARKER
        je      .empty
        mov     bx,[si+2]               ; first duration
        add     si,4
        mov     [sfx_ptr],si
        dec     bx
        mov     [sfx_timer],bx
        mov     byte [sfx_active],1
        test    ax,ax
        jz      .rest
        call    PlayFrequency
        jmp     .out
.rest:
        call    StopSpeaker
        jmp     .out
.empty:
        mov     byte [sfx_active],0
.out:
        popf
        pop     si
        pop     bx
        pop     ax
        ret

; ----------------------------------------------------------------------------
;  SfxTick - Step active SFX inside TimerISR
; ----------------------------------------------------------------------------
SfxTick:
        push    ax
        push    bx
        push    si
        cmp     byte [sfx_active],0
        je      .done
        cmp     word [sfx_timer],0
        jle     .next_step
        dec     word [sfx_timer]
        jmp     .done
.next_step:
        mov     si,[sfx_ptr]
        mov     ax,[si]
        cmp     ax,MUSIC_END_MARKER
        je      .finished
        mov     bx,[si+2]
        add     si,4
        mov     [sfx_ptr],si
        dec     bx
        mov     [sfx_timer],bx
        test    ax,ax
        jz      .rest
        call    PlayFrequency
        jmp     .done
.rest:
        call    StopSpeaker
        jmp     .done
.finished:
        mov     byte [sfx_active],0
        call    StopSpeaker
.done:
        pop     si
        pop     bx
        pop     ax
        ret

; ----------------------------------------------------------------------------
;  MusicTick - Step Super Mario theme inside TimerISR (yields to SFX)
; ----------------------------------------------------------------------------
MusicTick:
        push    ax
        push    bx
        push    si
        cmp     byte [music_enabled],0
        je      .muted
        cmp     byte [paused],0
        jne     .muted

        cmp     word [note_timer],0
        jle     .load_next
        dec     word [note_timer]
        jmp     .done

.load_next:
        mov     si,[note_index]
        shl     si,2
        mov     ax,[music_melody+si]
        mov     bx,[music_melody+si+2]
        cmp     ax,MUSIC_END_MARKER
        jne     .play_note
        mov     word [note_index],0
        jmp     .done

.play_note:
        dec     bx
        mov     [note_timer],bx
        inc     word [note_index]
        cmp     byte [sfx_active],0
        jne     .done                   ; let active SFX own the speaker
        test    ax,ax
        jz      .rest
        call    PlayFrequency
        jmp     .done
.rest:
        call    StopSpeaker
        jmp     .done

.muted:
        cmp     byte [sfx_active],0
        jne     .done
        call    StopSpeaker
.done:
        pop     si
        pop     bx
        pop     ax
        ret

PlayFrequency:
        push    ax
        mov     al,0B6h
        out     43h,al
        pop     ax
        out     42h,al
        mov     al,ah
        out     42h,al
        in      al,61h
        or      al,03h
        out     61h,al
        ret

StopSpeaker:
        in      al,61h
        and     al,0FCh
        out     61h,al
        ret

; ============================================================================
;                       VIDEO, FRAME BUFFER & DRAWING PRIMITIVES
; ============================================================================
SetVideoMode13:
        push    ax
        push    bx
        push    cx
        push    dx
        push    es
        mov     ax,0013h
        int     10h
        push    cs
        pop     es
        mov     ax,1012h
        xor     bx,bx
        mov     cx,PALETTE_COUNT
        mov     dx,palette_table
        int     10h
        pop     es
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; ClearFrame: two-tone sky + bottom black HUD strip
ClearFrame:
        push    ax
        push    cx
        push    di
        push    es
        mov     es,[fb_seg]
        xor     di,di
        mov     ax,(C_SKY_TOP<<8)|C_SKY_TOP
        mov     cx,(SKY_BAND_H*SCREEN_W)/2
        rep     stosw
        mov     ax,(C_SKY<<8)|C_SKY
        mov     cx,((PLAYFIELD_H-SKY_BAND_H)*SCREEN_W)/2
        rep     stosw
        xor     ax,ax
        mov     cx,((SCREEN_H-PLAYFIELD_H)*SCREEN_W)/2
        rep     stosw
        pop     es
        pop     di
        pop     cx
        pop     ax
        ret

; ClearBufferColor(AL = color index) - fill entire 320x200 frame buffer
ClearBufferColor:
        push    ax
        push    cx
        push    di
        push    es
        mov     ah,al
        mov     es,[fb_seg]
        xor     di,di
        mov     cx,FB_WORDS
        rep     stosw
        pop     es
        pop     di
        pop     cx
        pop     ax
        ret

PresentFrame:
        push    ax
        push    cx
        push    si
        push    di
        push    ds
        push    es
        mov     ax,[fb_seg]
        mov     ds,ax
        mov     ax,VIDEO_SEG
        mov     es,ax
        xor     si,si
        xor     di,di
        mov     cx,FB_WORDS
        rep     movsw
        pop     es
        pop     ds
        pop     di
        pop     si
        pop     cx
        pop     ax
        ret

; FillRect(x, y, w, h, colour)
FillRect:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    es
        mov     ax,[bp+12]
        mov     bx,[bp+10]
        mov     cx,[bp+8]
        mov     dx,[bp+6]

        test    ax,ax
        jns     .left_ok
        add     cx,ax
        xor     ax,ax
.left_ok:
        mov     si,ax
        add     si,cx
        cmp     si,SCREEN_W
        jle     .right_ok
        mov     cx,SCREEN_W
        sub     cx,ax
.right_ok:
        test    cx,cx
        jle     .done

        test    bx,bx
        jns     .top_ok
        add     dx,bx
        xor     bx,bx
.top_ok:
        mov     si,bx
        add     si,dx
        cmp     si,SCREEN_H
        jle     .bottom_ok
        mov     dx,SCREEN_H
        sub     dx,bx
.bottom_ok:
        test    dx,dx
        jle     .done

        mov     di,bx
        shl     di,8
        shl     bx,6
        add     di,bx
        add     di,ax
        mov     al,[bp+4]
        mov     es,[fb_seg]
.row_loop:
        push    di
        push    cx
        rep     stosb
        pop     cx
        pop     di
        add     di,SCREEN_W
        dec     dx
        jnz     .row_loop
.done:
        pop     es
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     10

; DrawPanelBox(x, y, w, h, bg_col, border_outer, border_inner)
; Draws a double-framed retro UI panel cleanly into fb_seg
DrawPanelBox:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        ; outer border
        push    word [bp+16]
        push    word [bp+14]
        push    word [bp+12]
        push    word [bp+10]
        push    word [bp+6]
        call    FillRect
        ; inner highlight rim (+2, +2, w-4, h-4)
        mov     ax,[bp+16]
        add     ax,2
        push    ax
        mov     ax,[bp+14]
        add     ax,2
        push    ax
        mov     ax,[bp+12]
        sub     ax,4
        push    ax
        mov     ax,[bp+10]
        sub     ax,4
        push    ax
        push    word [bp+4]
        call    FillRect
        ; inner panel fill (+4, +4, w-8, h-8)
        mov     ax,[bp+16]
        add     ax,4
        push    ax
        mov     ax,[bp+14]
        add     ax,4
        push    ax
        mov     ax,[bp+12]
        sub     ax,8
        push    ax
        mov     ax,[bp+10]
        sub     ax,8
        push    ax
        push    word [bp+8]
        call    FillRect
        pop     bx
        pop     ax
        pop     bp
        ret     14

; DrawTile16(x, y, tile_ptr) - fast clipped opaque 16x16 blitter
DrawTile16:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    es

        mov     ax,[bp+8]               ; x
        mov     bx,[bp+6]               ; y
        cmp     ax,SCREEN_W
        jl      .x_not_right
        jmp     near .done
.x_not_right:
        cmp     ax,-TILE_SIZE
        jg      .x_not_left
        jmp     near .done
.x_not_left:
        cmp     bx,SCREEN_H
        jl      .y_not_bot
        jmp     near .done
.y_not_bot:
        cmp     bx,-TILE_SIZE
        jg      .y_not_top
        jmp     near .done
.y_not_top:

        mov     si,[bp+4]               ; tile_ptr
        mov     cx,TILE_SIZE            ; draw_w
        test    ax,ax
        jns     .x_left_ok
        add     cx,ax                   ; lose -x cols on left
        sub     si,ax                   ; advance tile_ptr by -x
        xor     ax,ax
.x_left_ok:
        mov     dx,ax
        add     dx,cx
        cmp     dx,SCREEN_W
        jle     .x_right_ok
        mov     cx,SCREEN_W
        sub     cx,ax
.x_right_ok:
        test    cx,cx
        jg      .w_ok
        jmp     near .done
.w_ok:

        mov     dx,TILE_SIZE            ; draw_h
        test    bx,bx
        jns     .y_top_ok
        add     dx,bx
        push    ax
        mov     ax,bx
        neg     ax
        shl     ax,4                    ; skip_top * 16
        add     si,ax
        pop     ax
        xor     bx,bx
.y_top_ok:
        push    ax
        mov     ax,bx
        add     ax,dx
        cmp     ax,SCREEN_H
        jle     .y_bot_ok
        mov     dx,SCREEN_H
        sub     dx,bx
.y_bot_ok:
        pop     ax
        test    dx,dx
        jg      .h_ok
        jmp     near .done
.h_ok:

        mov     di,bx
        shl     di,8
        shl     bx,6
        add     di,bx
        add     di,ax                   ; DI = draw_y*320 + draw_x
        mov     es,[fb_seg]
        mov     bx,TILE_SIZE
        sub     bx,cx                   ; SI row stride = 16 - draw_w
        mov     ax,SCREEN_W
        sub     ax,cx                   ; DI row stride = 320 - draw_w

.row_loop:
        push    cx
        rep     movsb
        pop     cx
        add     si,bx
        add     di,ax
        dec     dx
        jnz     .row_loop
.done:
        pop     es
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     6

; DrawSprite(x, y, address, flags) - transparent 0, optional mirror/tall/hide
DrawSprite:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    es

        test    word [bp+4],SPR_HIDE
        jz      .not_hidden
        jmp     near .done
.not_hidden:
        mov     dl,TILE_SIZE
        test    word [bp+4],SPR_TALL
        jz      .height_set
        mov     dl,TILE_SIZE*2
.height_set:
        mov     si,[bp+6]
        mov     bx,[bp+8]
        mov     es,[fb_seg]

.row_loop:
        cmp     bx,0
        jge     .row_y1
        jmp     near .skip_row
.row_y1:
        cmp     bx,SCREEN_H
        jl      .row_y2
        jmp     near .skip_row
.row_y2:
        mov     di,bx
        shl     di,8
        mov     ax,bx
        shl     ax,6
        add     di,ax
        xor     dh,dh

.col_loop:
        lodsb
        test    al,al
        jz      .next_col
        mov     cl,dh
        xor     ch,ch
        test    word [bp+4],SPR_MIRROR
        jz      .no_mirror
        neg     cx
        add     cx,TILE_SIZE-1
.no_mirror:
        add     cx,[bp+10]
        cmp     cx,0
        jl      .next_col
        cmp     cx,SCREEN_W
        jge     .next_col
        push    di
        add     di,cx
        mov     [es:di],al
        pop     di
.next_col:
        inc     dh
        cmp     dh,TILE_SIZE
        jb      .col_loop
        jmp     .row_done

.skip_row:
        add     si,TILE_SIZE
.row_done:
        inc     bx
        dec     dl
        jz      .done
        jmp     near .row_loop
.done:
        pop     es
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     8

; ============================================================================
;                       MOVING CLOUDS & BACKGROUND SCENERY
; ============================================================================
; DrawClouds: parallax clouds that scroll at camera_x/2 + slow wind drift
DrawClouds:
        push    ax
        push    bx
        push    cx
        push    dx

        ; offset = ((camera_x >> 1) + (anim_global >> 1)) & 511
        mov     ax,[camera_x]
        shr     ax,1
        mov     bx,[anim_global]
        shr     bx,1
        add     ax,bx
        and     ax,511
        neg     ax                      ; AX = base_x in [-511..0]

        mov     cx,2                    ; draw two 512px bands to cover 320px
.band_loop:
        ; Cloud 1: 48x16 at (base + 24, 28)
        mov     dx,ax
        add     dx,24
        push    dx
        push    word 28
        call    DrawBigCloud

        ; Cloud 2: 32x16 at (base + 168, 46)
        mov     dx,ax
        add     dx,168
        push    dx
        push    word 46
        call    DrawSmallCloud

        ; Cloud 3: 48x16 at (base + 296, 32)
        mov     dx,ax
        add     dx,296
        push    dx
        push    word 32
        call    DrawBigCloud

        ; Cloud 4: 32x16 at (base + 424, 52)
        mov     dx,ax
        add     dx,424
        push    dx
        push    word 52
        call    DrawSmallCloud

        add     ax,512
        loop    .band_loop

        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

DrawBigCloud:                           ; (x, y) on stack (48x16)
        push    bp
        mov     bp,sp
        push    ax
        mov     ax,[bp+6]
        cmp     ax,-48
        jle     .skip
        cmp     ax,SCREEN_W
        jge     .skip
        push    ax
        push    word [bp+4]
        push    word spr_cloud_l
        push    word 0
        call    DrawSprite
        add     ax,16
        push    ax
        push    word [bp+4]
        push    word spr_cloud_m
        push    word 0
        call    DrawSprite
        add     ax,16
        push    ax
        push    word [bp+4]
        push    word spr_cloud_r
        push    word 0
        call    DrawSprite
.skip:
        pop     ax
        pop     bp
        ret     4

DrawSmallCloud:                         ; (x, y) on stack (32x16)
        push    bp
        mov     bp,sp
        push    ax
        mov     ax,[bp+6]
        cmp     ax,-32
        jle     .skip
        cmp     ax,SCREEN_W
        jge     .skip
        push    ax
        push    word [bp+4]
        push    word spr_cloud_l
        push    word 0
        call    DrawSprite
        add     ax,16
        push    ax
        push    word [bp+4]
        push    word spr_cloud_r
        push    word 0
        call    DrawSprite
.skip:
        pop     ax
        pop     bp
        ret     4

; DrawScenery: world-anchored green rolling hills & bushes (skips pits!)
DrawScenery:
        push    ax
        push    bx
        push    cx
        push    dx

        mov     ax,[camera_x]
        and     ax,0FE00h               ; align down to 512px chunk
        mov     cx,2
.chunk_loop:
        ; Large Hill at chunk + 16 (width 80)
        mov     dx,ax
        add     dx,16
        push    dx
        call    DrawHillWorld

        ; Bush at chunk + 144 (width 48)
        mov     dx,ax
        add     dx,144
        push    dx
        call    DrawBushWorld

        ; Small Hill at chunk + 272 (width 80)
        mov     dx,ax
        add     dx,272
        push    dx
        call    DrawHillWorld

        ; Bush at chunk + 400 (width 48)
        mov     dx,ax
        add     dx,400
        push    dx
        call    DrawBushWorld

        add     ax,512
        loop    .chunk_loop

        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; GroundRangeSolid(AX = world_x, CX = width_px) -> CF = 1 if all cols solid
GroundRangeSolid:
        push    ax
        push    bx
        push    cx
        push    dx
        mov     bx,ax
        shr     bx,4                    ; start col
        add     ax,cx
        dec     ax
        shr     ax,4                    ; end col
        cmp     ax,LEVEL_COLS
        jae     .not_solid
.chk:
        cmp     byte [demo_ground_row+bx],0
        je      .not_solid
        inc     bx
        cmp     bx,ax
        jbe     .chk
        stc
        jmp     .out
.not_solid:
        clc
.out:
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; DrawHillWorld(world_x) - green Mario hill sitting at GROUND_TOP (80x36)
DrawHillWorld:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx

        mov     ax,[bp+4]               ; world_x
        mov     bx,ax
        sub     bx,[camera_x]           ; screen_x
        cmp     bx,-80
        jg      .x_ok1
        jmp     near .skip
.x_ok1:
        cmp     bx,SCREEN_W
        jl      .x_ok2
        jmp     near .skip
.x_ok2:
        mov     cx,80
        call    GroundRangeSolid
        jc      .solid_ok
        jmp     near .skip
.solid_ok:

        ; Stepped arch layers with dark outline & bright rim
        push    bx
        push    word GROUND_TOP-12
        push    word 80
        push    word 12
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        inc     ax
        push    ax
        push    word GROUND_TOP-11
        push    word 78
        push    word 11
        push    word C_DGREEN
        call    FillRect

        mov     ax,bx
        add     ax,10
        push    ax
        push    word GROUND_TOP-22
        push    word 60
        push    word 12
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        add     ax,11
        push    ax
        push    word GROUND_TOP-21
        push    word 58
        push    word 12
        push    word C_GRASS
        call    FillRect

        mov     ax,bx
        add     ax,22
        push    ax
        push    word GROUND_TOP-30
        push    word 36
        push    word 10
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        add     ax,23
        push    ax
        push    word GROUND_TOP-29
        push    word 34
        push    word 10
        push    word C_GRASS
        call    FillRect

        mov     ax,bx
        add     ax,30
        push    ax
        push    word GROUND_TOP-35
        push    word 20
        push    word 6
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        add     ax,31
        push    ax
        push    word GROUND_TOP-34
        push    word 18
        push    word 6
        push    word C_LGREEN
        call    FillRect

        ; Characteristic dark spots on the hill
        mov     ax,bx
        add     ax,28
        push    ax
        push    word GROUND_TOP-22
        push    word 4
        push    word 6
        push    word C_HILL_DOT
        call    FillRect
        mov     ax,bx
        add     ax,48
        push    ax
        push    word GROUND_TOP-18
        push    word 4
        push    word 6
        push    word C_HILL_DOT
        call    FillRect
        mov     ax,bx
        add     ax,18
        push    ax
        push    word GROUND_TOP-10
        push    word 4
        push    word 5
        push    word C_HILL_DOT
        call    FillRect
.skip:
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     2

; DrawBushWorld(world_x) - fluffy 48x16 green bush on GROUND_TOP
DrawBushWorld:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx

        mov     ax,[bp+4]
        mov     bx,ax
        sub     bx,[camera_x]
        cmp     bx,-48
        jle     .skip
        cmp     bx,SCREEN_W
        jge     .skip
        mov     cx,48
        call    GroundRangeSolid
        jnc     .skip

        push    bx
        push    word GROUND_TOP-16
        push    word spr_bush_l
        push    word 0
        call    DrawSprite
        add     bx,16
        push    bx
        push    word GROUND_TOP-16
        push    word spr_bush_m
        push    word 0
        call    DrawSprite
        add     bx,16
        push    bx
        push    word GROUND_TOP-16
        push    word spr_bush_r
        push    word 0
        call    DrawSprite
.skip:
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     2

; ============================================================================
;                       PLAYER MOVEMENT & PHYSICS
; ============================================================================
PlayerReset:
        mov     word [x_int],START_X
        mov     byte [x_frac],0
        mov     word [y_int],GROUND_TOP
        mov     byte [y_frac],0
        mov     word [vel_x],0
        mov     word [vel_y],0
        mov     byte [on_ground],1
        mov     byte [form],0
        mov     byte [hp],1
        mov     byte [invuln_timer],0
        mov     byte [stomp_chain],0
        mov     byte [facing],FACING_RIGHT
        mov     byte [last_dir],FACING_RIGHT
        mov     byte [anim_counter],0
        mov     byte [run_frame],0
        mov     word [camera_x],0
        mov     byte [pending_death],0
        ret

PlayerHurt:
        cmp     byte [invuln_timer],0
        jne     .done
        cmp     byte [form],0
        je      .dead
        mov     byte [form],0
        mov     byte [hp],1
        mov     byte [invuln_timer],INVULN_FRAMES
        push    si
        mov     si,sfx_hurt
        call    PlaySfx
        pop     si
        ret
.dead:
        call    PlayerDie
.done:
        ret

PlayerDie:
        mov     byte [pending_death],1
        ret

RespawnLevel:
        call    PlayerReset
        call    EnemyInit
        call    QuestionBlockInit
        mov     word [time_left],START_TIME
        mov     byte [time_tick],0
        mov     byte [level_complete],0
        ret

RestartGame:
        mov     byte [lives],START_LIVES
        mov     word [coin_count],0
        mov     byte [coin_life_acc],0
        mov     word [score_value],0
        call    WorldCoinInit
        call    RespawnLevel
        ret

PlayerApplyGravity:
        add     word [vel_y],GRAVITY
        cmp     word [vel_y],MAX_FALL_SPEED
        jle     .done
        mov     word [vel_y],MAX_FALL_SPEED
.done:
        ret

PlayerHandleInput:
        push    ax
        push    dx

        mov     dx,MAX_WALK_SPEED
        cmp     byte [key_state+SC_LSHIFT],0
        je      .limit_chosen
        mov     dx,MAX_RUN_SPEED
.limit_chosen:

        mov     al,[key_state+SC_LEFT]
        mov     ah,[key_state+SC_RIGHT]
        cmp     al,ah
        je      .none_or_both
        test    ah,ah
        jnz     .pressing_right

        mov     byte [facing],FACING_LEFT
        mov     ax,[vel_x]
        neg     ax
        call    AccelerateAxis
        neg     ax
        mov     [vel_x],ax
        jmp     .horizontal_done

.pressing_right:
        mov     byte [facing],FACING_RIGHT
        mov     ax,[vel_x]
        call    AccelerateAxis
        mov     [vel_x],ax
        jmp     .horizontal_done

.none_or_both:
        test    al,al
        jz      .friction
        mov     al,[last_dir]
        mov     [facing],al
.friction:
        call    ApplyFriction
.horizontal_done:

        push    word SC_SPACE
        push    word jump_latch
        call    KeyPressedOnce
        test    al,al
        jz      .no_new_press
        cmp     byte [on_ground],0
        je      .no_new_press
        mov     word [vel_y],JUMP_START_SPEED
        mov     byte [on_ground],0
        push    si
        mov     si,sfx_jump
        call    PlaySfx
        pop     si
        jmp     .jump_done

.no_new_press:
        cmp     byte [key_state+SC_SPACE],0
        jne     .jump_done
        cmp     byte [on_ground],0
        jne     .jump_done
        cmp     word [vel_y],JUMP_CUTOFF_SPEED
        jge     .jump_done
        mov     word [vel_y],JUMP_CUTOFF_SPEED
.jump_done:
        pop     dx
        pop     ax
        ret

AccelerateAxis:
        test    ax,ax
        jns     .not_against
        add     ax,BRAKE_DECEL
        ret
.not_against:
        cmp     ax,dx
        jl      .below_limit
        je      .done
        sub     ax,FRICTION
        cmp     ax,dx
        jge     .done
        mov     ax,dx
        ret
.below_limit:
        add     ax,WALK_ACCEL
        cmp     ax,dx
        jle     .done
        mov     ax,dx
.done:
        ret

ApplyFriction:
        push    ax
        mov     ax,[vel_x]
        test    ax,ax
        jz      .done
        js      .moving_left
        sub     ax,FRICTION
        jns     .store
        xor     ax,ax
        jmp     .store
.moving_left:
        add     ax,FRICTION
        js      .store
        xor     ax,ax
.store:
        mov     [vel_x],ax
.done:
        pop     ax
        ret

PlayerMoveX:
        push    ax
        mov     ax,[vel_x]
        add     [x_frac],al
        mov     al,ah
        cbw
        adc     [x_int],ax

        cmp     word [x_int],MARIO_MAX_X
        jle     .check_left
        mov     word [x_int],MARIO_MAX_X
        mov     byte [x_frac],0
        mov     word [vel_x],0
        jmp     .done

.check_left:
        cmp     word [x_int],0
        jge     .done
        mov     word [x_int],0
        mov     byte [x_frac],0
        mov     word [vel_x],0
.done:
        pop     ax
        ret

PlayerMoveY:
        push    ax
        push    bx
        push    cx
        mov     ax,[y_int]
        mov     [player_prev_y],ax
        mov     ax,[vel_y]
        mov     [player_prev_vy],ax
        mov     cx,[y_int]
        mov     bx,[vel_y]
        add     [y_frac],bl
        mov     al,bh
        cbw
        adc     [y_int],ax
        mov     byte [on_ground],0

        cmp     word [vel_y],0
        jl      .check_pit
        cmp     cx,GROUND_TOP
        jg      .check_pit
        cmp     word [y_int],GROUND_TOP
        jl      .check_pit
        call    FeetOnGround
        jnc     .check_pit
        mov     word [y_int],GROUND_TOP
        mov     byte [y_frac],0
        mov     word [vel_y],0
        mov     byte [on_ground],1

.check_pit:
        mov     ax,[y_int]
        sub     ax,TILE_SIZE
        cmp     byte [form],0
        je      .have_top
        sub     ax,TILE_SIZE
.have_top:
        cmp     ax,PIT_Y
        jl      .done
        call    PlayerDie
.done:
        pop     cx
        pop     bx
        pop     ax
        ret

FeetOnGround:
        push    ax
        push    bx
        push    si
        xor     si,si
.probe_loop:
        mov     al,[foot_probe_offsets+si]
        xor     ah,ah
        add     ax,[x_int]
        shr     ax,4
        cmp     ax,LEVEL_COLS
        jae     .next_probe
        mov     bx,ax
        cmp     byte [demo_ground_row+bx],0
        jne     .found
.next_probe:
        inc     si
        cmp     si,2
        jb      .probe_loop
        clc
        jmp     .out
.found:
        stc
.out:
        pop     si
        pop     bx
        pop     ax
        ret

UpdateLevelTime:
        inc     byte [time_tick]
        cmp     byte [time_tick],30
        jb      .done
        mov     byte [time_tick],0
        dec     word [time_left]
        jnz     .done
        call    PlayerDie
.done:
        ret

CameraUpdate:
        push    ax
        mov     ax,[x_int]
        sub     ax,CAMERA_FOLLOW_X
        jns     .not_negative
        xor     ax,ax
.not_negative:
        cmp     ax,CAMERA_MAX
        jle     .store
        mov     ax,CAMERA_MAX
.store:
        mov     [camera_x],ax
        pop     ax
        ret

PlayerUpdateTimers:
        push    ax
        cmp     byte [invuln_timer],0
        je      .anim
        dec     byte [invuln_timer]
.anim:
        cmp     byte [on_ground],0
        je      .reset_anim
        cmp     word [vel_x],0
        je      .reset_anim
        inc     byte [anim_counter]
        mov     al,[anim_counter]
        shr     al,ANIM_FRAMES_SHIFT
        and     al,1
        mov     [run_frame],al
        jmp     .done
.reset_anim:
        mov     byte [anim_counter],0
        mov     byte [run_frame],0
.done:
        pop     ax
        ret

DrawPlayer:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si

        mov     bx,POSE_JUMP
        cmp     byte [on_ground],0
        je      .pose_chosen
        mov     bx,POSE_STAND
        cmp     byte [run_frame],0
        je      .pose_chosen
        mov     bx,POSE_RUN
.pose_chosen:

        xor     dx,dx
        mov     cx,TILE_SIZE
        mov     al,[form]
        xor     ah,ah
        mov     si,ax
        shl     si,1
        add     si,ax
        cmp     byte [form],0
        je      .height_set
        mov     cx,TILE_SIZE*2
        or      dx,SPR_TALL
.height_set:
        add     si,bx
        shl     si,1
        mov     si,[sprite_table+si]

        cmp     byte [facing],FACING_LEFT
        jne     .no_mirror
        or      dx,SPR_MIRROR
.no_mirror:
        cmp     byte [invuln_timer],0
        je      .flags_done
        test    byte [invuln_timer],4
        jz      .flags_done
        or      dx,SPR_HIDE
.flags_done:
        mov     ax,[x_int]
        sub     ax,[camera_x]
        mov     bx,[y_int]
        sub     bx,cx
        push    ax
        push    bx
        push    si
        push    dx
        call    DrawSprite

        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; ============================================================================
;                       SHARED SOLID BOX COLLISION HELPERS
; ============================================================================
; SolidBoxSideCheck(AX=box_x, BX=box_y, CX=box_w, DX=box_h)
SolidBoxSideCheck:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di

        mov     si,ax
        add     si,cx                   ; SI = box_right
        mov     di,[x_int]
        add     di,14                   ; Mario right
        cmp     di,ax
        jg      .sx_1
        jmp     near .done
.sx_1:
        sub     di,12                   ; Mario left = x_int + 2
        cmp     di,si
        jl      .sx_2
        jmp     near .done
.sx_2:

        mov     di,[y_int]              ; Mario bottom
        cmp     di,bx
        jg      .sy_1
        jmp     near .done
.sy_1:
        sub     di,TILE_SIZE
        cmp     byte [form],0
        je      .h_ok
        sub     di,TILE_SIZE
.h_ok:
        add     bx,dx                   ; BX = box_bottom
        cmp     di,bx
        jge     .done

        cmp     word [vel_x],0
        jg      .push_left
        jl      .push_right
        mov     di,[x_int]
        add     di,8
        mov     bx,ax
        add     bx,si
        shr     bx,1
        cmp     di,bx
        jge     .push_right
.push_left:
        sub     ax,14
        mov     [x_int],ax
        jmp     .zero_vx
.push_right:
        sub     si,2
        mov     [x_int],si
.zero_vx:
        mov     byte [x_frac],0
        mov     word [vel_x],0
.done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; SolidBoxVertCheck(AX=box_x, BX=box_y, CX=box_w, DX=box_h) -> AL = 0/1/2
SolidBoxVertCheck:
        push    bx
        push    cx
        push    dx
        push    si
        push    di

        mov     si,ax
        add     si,cx
        mov     di,[x_int]
        add     di,14
        cmp     di,ax
        jg      .h_ok1
        jmp     near .no_hit
.h_ok1:
        sub     di,12
        cmp     di,si
        jl      .h_ok2
        jmp     near .no_hit
.h_ok2:

        ; 1) Landing on top
        cmp     word [player_prev_vy],0
        jl      .check_bottom
        cmp     [player_prev_y],bx
        jg      .check_bottom
        cmp     [y_int],bx
        jl      .check_bottom
        mov     [y_int],bx
        mov     byte [y_frac],0
        mov     word [vel_y],0
        mov     byte [on_ground],1
        mov     al,2
        jmp     .done

.check_bottom:
        ; 2) Bumping bottom
        cmp     word [player_prev_vy],0
        jge     .no_hit
        cmp     word [vel_y],0
        jge     .no_hit
        mov     cx,TILE_SIZE
        cmp     byte [form],0
        je      .h_ok
        mov     cx,TILE_SIZE*2
.h_ok:
        add     bx,dx                   ; box_bottom
        mov     di,[player_prev_y]
        sub     di,cx
        cmp     di,bx
        jl      .no_hit
        mov     di,[y_int]
        sub     di,cx
        cmp     di,bx
        jg      .no_hit
        mov     ax,bx
        add     ax,cx
        mov     [y_int],ax
        mov     byte [y_frac],0
        mov     word [vel_y],0
        mov     al,1
        jmp     .done

.no_hit:
        xor     al,al
.done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        ret

; ============================================================================
;                       WORLD OBSTACLES & RENDERING
; ============================================================================
DrawGround:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        mov     si,[camera_x]
        shr     si,4
        mov     bx,[camera_x]
        and     bx,15
        xor     cx,cx
.column_loop:
        mov     di,si
        add     di,cx
        cmp     di,LEVEL_COLS
        jae     .next_column
        cmp     byte [demo_ground_row+di],0
        je      .next_column
        mov     ax,cx
        shl     ax,4
        sub     ax,bx
        mov     dx,ax
        push    dx
        push    word GROUND_TOP
        push    word tile_ground_top
        call    DrawTile16
        push    dx
        push    word GROUND_TOP+TILE_SIZE
        push    word tile_ground_brick
        call    DrawTile16
.next_column:
        inc     cx
        cmp     cx,21
        jb      .column_loop
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; ---- Pipes -----------------------------------------------------------------
PipeCollisionSide:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
        mov     di,PIPE_COUNT
.loop:
        mov     ax,[pipe_x+si]
        mov     bx,[pipe_y+si]
        mov     cx,PIPE_WIDTH
        mov     dx,[pipe_height+si]
        call    SolidBoxSideCheck
        add     si,2
        dec     di
        jnz     .loop
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

PipeCollisionVert:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
        mov     di,PIPE_COUNT
.loop:
        mov     ax,[pipe_x+si]
        mov     bx,[pipe_y+si]
        mov     cx,PIPE_WIDTH
        mov     dx,[pipe_height+si]
        call    SolidBoxVertCheck
        add     si,2
        dec     di
        jnz     .loop
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

PipeDraw:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        xor     si,si
        mov     cx,PIPE_COUNT
.loop:
        mov     ax,[pipe_x+si]
        sub     ax,[camera_x]
        cmp     ax,-48
        jg      .px_ok1
        jmp     near .next
.px_ok1:
        cmp     ax,SCREEN_W+16
        jl      .px_ok2
        jmp     near .next
.px_ok2:
        mov     dx,ax

        ; Outer dark outline around pipe shaft
        push    dx
        mov     ax,[pipe_y+si]
        add     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word PIPE_WIDTH
        mov     ax,[pipe_height+si]
        sub     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word C_OUTLINE
        call    FillRect

        ; Green body inside outline
        mov     ax,dx
        inc     ax
        push    ax
        mov     ax,[pipe_y+si]
        add     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word PIPE_WIDTH-2
        mov     ax,[pipe_height+si]
        sub     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word C_GRASS
        call    FillRect

        ; Bright lime specular highlight
        mov     ax,dx
        add     ax,4
        push    ax
        mov     ax,[pipe_y+si]
        add     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word 5
        mov     ax,[pipe_height+si]
        sub     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word C_LGREEN
        call    FillRect

        ; Deep shadow stripe on right side
        mov     ax,dx
        add     ax,PIPE_WIDTH-5
        push    ax
        mov     ax,[pipe_y+si]
        add     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word 4
        mov     ax,[pipe_height+si]
        sub     ax,PIPE_TOP_HEIGHT
        push    ax
        push    word C_DGREEN
        call    FillRect

        ; Rim outline
        mov     ax,dx
        sub     ax,4
        push    ax
        push    word [pipe_y+si]
        push    word PIPE_TOP_WIDTH
        push    word PIPE_TOP_HEIGHT
        push    word C_OUTLINE
        call    FillRect

        ; Rim vibrant fill
        mov     ax,dx
        sub     ax,3
        push    ax
        mov     ax,[pipe_y+si]
        inc     ax
        push    ax
        push    word PIPE_TOP_WIDTH-2
        push    word PIPE_TOP_HEIGHT-2
        push    word C_GRASS
        call    FillRect

        ; Rim bright shine
        mov     ax,dx
        inc     ax
        push    ax
        mov     ax,[pipe_y+si]
        inc     ax
        push    ax
        push    word 7
        push    word PIPE_TOP_HEIGHT-2
        push    word C_LGREEN
        call    FillRect
.next:
        add     si,2
        dec     cx
        jz      .done
        jmp     near .loop
.done:
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; ---- Brick Walls & Floating Bridges ----------------------------------------
WallCollisionSide:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     bx,bx
.loop:
        mov     si,bx
        shl     si,1
        mov     al,[wall_w_tiles+bx]
        xor     ah,ah
        shl     ax,4
        mov     cx,ax
        mov     al,[wall_h_tiles+bx]
        xor     ah,ah
        shl     ax,4
        mov     dx,ax
        mov     ax,[wall_x+si]
        mov     di,[wall_y+si]
        push    bx
        mov     bx,di
        call    SolidBoxSideCheck
        pop     bx
        inc     bx
        cmp     bx,WALL_COUNT
        jb      .loop
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

WallCollisionVert:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     bx,bx
.loop:
        mov     si,bx
        shl     si,1
        mov     al,[wall_w_tiles+bx]
        xor     ah,ah
        shl     ax,4
        mov     cx,ax
        mov     al,[wall_h_tiles+bx]
        xor     ah,ah
        shl     ax,4
        mov     dx,ax
        mov     ax,[wall_x+si]
        mov     di,[wall_y+si]
        push    bx
        mov     bx,di
        call    SolidBoxVertCheck
        pop     bx
        inc     bx
        cmp     bx,WALL_COUNT
        jb      .loop
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

WallDraw:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     bx,bx
.wall_loop:
        mov     si,bx
        shl     si,1
        mov     ax,[wall_x+si]
        sub     ax,[camera_x]
        mov     cl,[wall_w_tiles+bx]
        xor     ch,ch
        mov     dx,cx
        shl     dx,4
        mov     di,ax
        add     di,dx
        cmp     di,0
        jle     .next_wall
        cmp     ax,SCREEN_W
        jge     .next_wall

        mov     dl,[wall_h_tiles+bx]
        xor     dh,dh                   ; DH = row counter, DL = total rows
        mov     di,[wall_y+si]          ; DI = current Y
.row_loop:
        push    ax                      ; save base screen X
        push    cx                      ; save col count
.col_loop:
        push    ax
        push    di
        push    word tile_brick_wall
        call    DrawTile16
        add     ax,TILE_SIZE
        loop    .col_loop
        pop     cx
        pop     ax
        add     di,TILE_SIZE
        dec     dl
        jnz     .row_loop

.next_wall:
        inc     bx
        cmp     bx,WALL_COUNT
        jae     .wall_done
        jmp     near .wall_loop
.wall_done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; ---- Brick-Structured Ramps / Staircases -----------------------------------
RampCollisionSide:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si                   ; SI = ramp index
.ramp_loop:
        mov     di,si
        shl     di,1
        mov     cl,[ramp_steps+si]
        xor     ch,ch                   ; total steps
        mov     ax,[ramp_x+di]          ; start X of ramp
        xor     bx,bx                   ; step col c = 0..steps-1
.step_loop:
        ; compute step height in tiles: (dir==1) ? (c+1) : (steps-c)
        cmp     byte [ramp_dir+si],1
        je      .asc
        mov     dl,cl
        sub     dl,bl
        jmp     .got_h
.asc:
        mov     dl,bl
        inc     dl
.got_h:
        xor     dh,dh
        shl     dx,4                    ; DX = box_h = h_tiles * 16
        push    bx
        mov     bx,[ramp_y+di]
        sub     bx,dx                   ; BX = box_y = ramp_y - box_h
        push    cx
        mov     cx,TILE_SIZE            ; box_w = 16
        call    SolidBoxSideCheck
        pop     cx
        pop     bx
        add     ax,TILE_SIZE
        inc     bx
        cmp     bx,cx
        jb      .step_loop

        inc     si
        cmp     si,RAMP_COUNT
        jae     .rc_s_done
        jmp     near .ramp_loop
.rc_s_done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

RampCollisionVert:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
.ramp_loop:
        mov     di,si
        shl     di,1
        mov     cl,[ramp_steps+si]
        xor     ch,ch
        mov     ax,[ramp_x+di]
        xor     bx,bx
.step_loop:
        cmp     byte [ramp_dir+si],1
        je      .asc
        mov     dl,cl
        sub     dl,bl
        jmp     .got_h
.asc:
        mov     dl,bl
        inc     dl
.got_h:
        xor     dh,dh
        shl     dx,4
        push    bx
        mov     bx,[ramp_y+di]
        sub     bx,dx
        push    cx
        mov     cx,TILE_SIZE
        push    ax
        call    SolidBoxVertCheck
        pop     ax
        pop     cx
        pop     bx
        add     ax,TILE_SIZE
        inc     bx
        cmp     bx,cx
        jb      .step_loop

        inc     si
        cmp     si,RAMP_COUNT
        jae     .rc_v_done
        jmp     near .ramp_loop
.rc_v_done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

RampDraw:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
.ramp_loop:
        mov     di,si
        shl     di,1
        mov     ax,[ramp_x+di]
        sub     ax,[camera_x]
        mov     cl,[ramp_steps+si]
        xor     ch,ch
        mov     dx,cx
        shl     dx,4
        add     dx,ax
        cmp     dx,0
        jle     .next_ramp
        cmp     ax,SCREEN_W
        jge     .next_ramp

        xor     bx,bx                   ; step col c
.step_loop:
        cmp     byte [ramp_dir+si],1
        je      .asc
        mov     dl,cl
        sub     dl,bl
        jmp     .got_h
.asc:
        mov     dl,bl
        inc     dl
.got_h:
        xor     dh,dh                   ; DL = number of vertical blocks
        push    bx
        mov     bx,[ramp_y+di]
        sub     bx,TILE_SIZE            ; start at bottom block Y
.v_loop:
        push    ax
        push    bx
        push    word tile_ramp_brick
        call    DrawTile16
        sub     bx,TILE_SIZE
        dec     dl
        jnz     .v_loop
        pop     bx

        add     ax,TILE_SIZE
        inc     bx
        cmp     bx,cx
        jb      .step_loop

.next_ramp:
        inc     si
        cmp     si,RAMP_COUNT
        jae     .ramp_done
        jmp     near .ramp_loop
.ramp_done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; ---- Flagpole & Grand Finale Castle (Page 32) ------------------------------
DrawGoalCastle:
        push    ax
        push    bx
        push    cx
        push    dx

        ; Flagpole
        mov     bx,FLAG_X
        sub     bx,[camera_x]
        cmp     bx,-32
        jg      .f_ok1
        jmp     near .check_castle
.f_ok1:
        cmp     bx,SCREEN_W+16
        jl      .f_ok2
        jmp     near .check_castle
.f_ok2:

        push    bx
        push    word FLAG_Y
        push    word 4
        push    word GROUND_TOP-FLAG_Y
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        inc     ax
        push    ax
        push    word FLAG_Y+1
        push    word 2
        push    word GROUND_TOP-FLAG_Y-1
        push    word C_WHITE
        call    FillRect

        ; Golden ball finial at top of pole
        mov     ax,bx
        sub     ax,2
        push    ax
        push    word FLAG_Y-6
        push    word 8
        push    word 8
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        dec     ax
        push    ax
        push    word FLAG_Y-5
        push    word 6
        push    word 6
        push    word C_YELLOW
        call    FillRect

        ; Vibrant waving flag
        mov     ax,bx
        add     ax,4
        push    ax
        push    word FLAG_Y+4
        push    word 26
        push    word 18
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        add     ax,5
        push    ax
        push    word FLAG_Y+5
        push    word 24
        push    word 16
        push    word C_RED
        call    FillRect
        mov     ax,bx
        add     ax,5
        push    ax
        push    word FLAG_Y+17
        push    word 20
        push    word 4
        push    word C_YELLOW
        call    FillRect

.check_castle:
        mov     bx,CASTLE_X
        sub     bx,[camera_x]
        cmp     bx,-80
        jg      .c_ok1
        jmp     near .done
.c_ok1:
        cmp     bx,SCREEN_W+16
        jl      .c_ok2
        jmp     near .done
.c_ok2:

        ; 4x4 castle stone body
        mov     dx,4
        mov     cx,CASTLE_Y
.c_row:
        push    bx
        push    dx
        mov     dx,4
.c_col:
        push    bx
        push    cx
        push    word tile_castle
        call    DrawTile16
        add     bx,TILE_SIZE
        dec     dx
        jnz     .c_col
        pop     dx
        pop     bx
        add     cx,TILE_SIZE
        dec     dx
        jnz     .c_row

        ; Battlements across top (3 crenellations)
        mov     ax,bx
        push    ax
        push    word CASTLE_Y-12
        push    word 14
        push    word 12
        push    word C_GRAY
        call    FillRect
        add     ax,25
        push    ax
        push    word CASTLE_Y-12
        push    word 14
        push    word 12
        push    word C_GRAY
        call    FillRect
        add     ax,25
        push    ax
        push    word CASTLE_Y-12
        push    word 14
        push    word 12
        push    word C_GRAY
        call    FillRect

        ; Dark arched doorway at center bottom
        mov     ax,bx
        add     ax,22
        push    ax
        push    word GROUND_TOP-32
        push    word 20
        push    word 32
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        add     ax,24
        push    ax
        push    word GROUND_TOP-28
        push    word 16
        push    word 28
        push    word C_BLACK
        call    FillRect
.done:
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

CheckFlag:
        cmp     word [x_int],FLAG_X-14
        jb      .done
        mov     byte [level_complete],1
.done:
        ret

; ============================================================================
;                       QUESTION BLOCKS, COINS & MUSHROOMS
; ============================================================================
QuestionBlockInit:
        push    ax
        push    bx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        mov     ax,[question_start_x+si]
        mov     [question_x+si],ax
        mov     ax,[question_start_y+si]
        mov     [question_y+si],ax
        mov     al,[question_start_content+bx]
        mov     [question_content+bx],al
        mov     byte [question_used+bx],0
        add     si,2
        inc     bx
        cmp     bx,QUESTION_COUNT
        jb      .loop

        mov     byte [coin_active],0
        mov     byte [coin_timer],0
        xor     bx,bx
.m_clr:
        mov     byte [mush_active+bx],0
        inc     bx
        cmp     bx,MUSHROOM_MAX
        jb      .m_clr

        pop     si
        pop     bx
        pop     ax
        ret

QuestionCollisionSide:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
        mov     di,QUESTION_COUNT
.loop:
        mov     ax,[question_x+si]
        mov     bx,[question_y+si]
        mov     cx,TILE_SIZE
        mov     dx,TILE_SIZE
        call    SolidBoxSideCheck
        add     si,2
        dec     di
        jnz     .loop
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

QuestionCollisionVert:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
        xor     di,di
.loop:
        mov     ax,[question_x+si]
        mov     bx,[question_y+si]
        mov     cx,TILE_SIZE
        mov     dx,TILE_SIZE
        call    SolidBoxVertCheck
        cmp     al,1                    ; 1 = Mario bumped underside!
        jne     .next
        cmp     byte [question_used+di],0
        jne     .next
        mov     byte [question_used+di],1

        cmp     byte [question_content+di],CONTENT_COIN
        jne     .spawn_mushroom

        call    AwardCoin
        mov     ax,[question_x+si]
        mov     [coin_x],ax
        mov     ax,[question_y+si]
        sub     ax,TILE_SIZE
        mov     [coin_y],ax
        mov     byte [coin_active],1
        mov     byte [coin_timer],18
        jmp     .next

.spawn_mushroom:
        mov     ax,[question_x+si]
        mov     bx,[question_y+si]
        sub     bx,TILE_SIZE
        call    SpawnMushroom
        push    si
        mov     si,sfx_powerup
        call    PlaySfx
        pop     si

.next:
        add     si,2
        inc     di
        cmp     di,QUESTION_COUNT
        jae     .q_done
        jmp     near .loop
.q_done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

QuestionBlockDraw:
        push    ax
        push    bx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        mov     ax,[question_x+si]
        sub     ax,[camera_x]
        cmp     ax,-TILE_SIZE
        jle     .next
        cmp     ax,SCREEN_W
        jge     .next
        push    ax
        push    word [question_y+si]
        cmp     byte [question_used+bx],0
        jne     .used
        push    word spr_question
        jmp     .draw
.used:
        push    word spr_used
.draw:
        call    DrawTile16
.next:
        add     si,2
        inc     bx
        cmp     bx,QUESTION_COUNT
        jb      .loop
        pop     si
        pop     bx
        pop     ax
        ret

; SpawnMushroom(AX = world_x, BX = world_y)
SpawnMushroom:
        push    cx
        push    di
        push    si
        xor     cx,cx
        xor     di,di
.find_slot:
        cmp     byte [mush_active+di],0
        je      .found
        inc     di
        cmp     di,MUSHROOM_MAX
        jb      .find_slot
        xor     di,di                   ; reuse slot 0 if full
.found:
        mov     si,di
        shl     si,1
        mov     [mush_x+si],ax
        mov     [mush_y+si],bx
        mov     byte [mush_dir+di],1
        mov     byte [mush_active+di],1
        pop     si
        pop     di
        pop     cx
        ret

; MushCheckSolidAt(AX = x, BX = y) -> AL = 1 if overlapping any pipe/wall/ramp
MushCheckSolidAt:
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        ; Check pipes
        xor     si,si
        mov     cx,PIPE_COUNT
.p_loop:
        mov     dx,[pipe_x+si]
        add     dx,PIPE_WIDTH
        cmp     ax,dx
        jge     .p_next
        mov     dx,ax
        add     dx,TILE_SIZE
        cmp     dx,[pipe_x+si]
        jle     .p_next
        mov     dx,bx
        add     dx,TILE_SIZE
        cmp     dx,[pipe_y+si]
        jle     .p_next
        mov     dx,[pipe_y+si]
        add     dx,[pipe_height+si]
        cmp     bx,dx
        jge     .p_next
        mov     al,1
        jmp     .done
.p_next:
        add     si,2
        loop    .p_loop

        ; Check walls
        xor     di,di
.w_loop:
        mov     si,di
        shl     si,1
        mov     dl,[wall_w_tiles+di]
        xor     dh,dh
        shl     dx,4
        add     dx,[wall_x+si]
        cmp     ax,dx
        jge     .w_next
        mov     dx,ax
        add     dx,TILE_SIZE
        cmp     dx,[wall_x+si]
        jle     .w_next
        mov     dx,bx
        add     dx,TILE_SIZE
        cmp     dx,[wall_y+si]
        jle     .w_next
        mov     dl,[wall_h_tiles+di]
        xor     dh,dh
        shl     dx,4
        add     dx,[wall_y+si]
        cmp     bx,dx
        jge     .w_next
        mov     al,1
        jmp     .done
.w_next:
        inc     di
        cmp     di,WALL_COUNT
        jae     .mw_done
        jmp     near .w_loop
.mw_done:

        ; Check ramps
        xor     di,di
.r_loop:
        mov     si,di
        shl     si,1
        mov     cl,[ramp_steps+di]
        xor     ch,ch
        shl     cx,4
        mov     dx,[ramp_x+si]
        add     dx,cx
        cmp     ax,dx
        jl      .r_ok1
        jmp     near .r_next
.r_ok1:
        mov     dx,ax
        add     dx,TILE_SIZE
        cmp     dx,[ramp_x+si]
        jg      .r_ok2
        jmp     near .r_next
.r_ok2:
        ; overlap X with ramp span; check step at center (ax + 8)
        mov     dx,ax
        add     dx,8
        sub     dx,[ramp_x+si]
        js      .r_col0
        shr     dx,4
        mov     cl,[ramp_steps+di]
        xor     ch,ch
        cmp     dx,cx
        jb      .r_gotc
        mov     dx,cx
        dec     dx
        jmp     .r_gotc
.r_col0:
        xor     dx,dx
.r_gotc:
        cmp     byte [ramp_dir+di],1
        je      .r_asc
        mov     cl,[ramp_steps+di]
        sub     cl,dl
        jmp     .r_top
.r_asc:
        mov     cl,dl
        inc     cl
.r_top:
        xor     ch,ch
        shl     cx,4
        mov     dx,[ramp_y+si]
        sub     dx,cx                   ; step top
        mov     cx,bx
        add     cx,TILE_SIZE
        cmp     cx,dx
        jle     .r_next
        cmp     bx,[ramp_y+si]
        jge     .r_next
        mov     al,1
        jmp     .done
.r_next:
        inc     di
        cmp     di,RAMP_COUNT
        jae     .r_done
        jmp     near .r_loop
.r_done:

        ; Check question blocks
        xor     si,si
        mov     cx,QUESTION_COUNT
.q_loop:
        mov     dx,[question_x+si]
        add     dx,TILE_SIZE
        cmp     ax,dx
        jge     .q_next
        mov     dx,ax
        add     dx,TILE_SIZE
        cmp     dx,[question_x+si]
        jle     .q_next
        mov     dx,bx
        add     dx,TILE_SIZE
        cmp     dx,[question_y+si]
        jle     .q_next
        mov     dx,[question_y+si]
        add     dx,TILE_SIZE
        cmp     bx,dx
        jge     .q_next
        mov     al,1
        jmp     .done
.q_next:
        add     si,2
        loop    .q_loop

        xor     al,al
.done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        ret

MushroomUpdate:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di

        xor     di,di                   ; mushroom slot 0..3
.loop:
        cmp     byte [mush_active+di],0
        jne     .active
        jmp     near .next
.active:
        mov     si,di
        shl     si,1

        ; 1) Horizontal step & wall/pipe bounce
        mov     cx,[mush_x+si]          ; save old X
        cmp     byte [mush_dir+di],1
        jne     .move_left
        inc     word [mush_x+si]
        cmp     word [mush_x+si],MARIO_MAX_X
        jb      .chk_x_hit
        mov     word [mush_x+si],MARIO_MAX_X
        mov     byte [mush_dir+di],0
        jmp     .chk_x_hit
.move_left:
        cmp     word [mush_x+si],0
        je      .turn_r
        dec     word [mush_x+si]
        jmp     .chk_x_hit
.turn_r:
        mov     byte [mush_dir+di],1
.chk_x_hit:
        mov     ax,[mush_x+si]
        mov     bx,[mush_y+si]
        call    MushCheckSolidAt
        test    al,al
        jz      .move_y
        mov     [mush_x+si],cx
        xor     byte [mush_dir+di],1

        ; 2) Vertical gravity & solid landing
.move_y:
        mov     cx,[mush_y+si]          ; old Y
        add     word [mush_y+si],2
        mov     ax,[mush_x+si]
        mov     bx,[mush_y+si]
        call    MushCheckSolidAt
        test    al,al
        jz      .chk_ground
        mov     [mush_y+si],cx
        jmp     .chk_pit
.chk_ground:
        mov     ax,[mush_y+si]
        add     ax,TILE_SIZE
        cmp     ax,GROUND_TOP
        jl      .chk_pit
        mov     ax,cx
        add     ax,TILE_SIZE
        cmp     ax,GROUND_TOP
        jg      .chk_pit
        mov     bx,[mush_x+si]
        add     bx,8
        shr     bx,4
        cmp     bx,LEVEL_COLS
        jae     .chk_pit
        cmp     byte [demo_ground_row+bx],0
        je      .chk_pit
        mov     word [mush_y+si],GROUND_TOP-TILE_SIZE

.chk_pit:
        cmp     word [mush_y+si],PIT_Y
        jl      .chk_mario
        mov     byte [mush_active+di],0
        jmp     near .next

        ; 3) Mario collection check
.chk_mario:
        mov     ax,[x_int]
        add     ax,14
        mov     bx,[mush_x+si]
        add     bx,2
        cmp     ax,bx
        jge     .mc_1
        jmp     near .next
.mc_1:
        mov     ax,[x_int]
        add     ax,2
        mov     bx,[mush_x+si]
        add     bx,14
        cmp     ax,bx
        jg      .next

        mov     dx,TILE_SIZE
        cmp     byte [form],0
        je      .h_ok
        mov     dx,TILE_SIZE*2
.h_ok:
        mov     ax,[y_int]
        sub     ax,dx                   ; Mario top
        mov     bx,[mush_y+si]
        add     bx,TILE_SIZE            ; Mushroom bottom
        cmp     ax,bx
        jge     .next
        mov     bx,[mush_y+si]
        cmp     [y_int],bx
        jle     .next

        ; Collected!
        mov     byte [mush_active+di],0
        add     word [score_value],MUSH_SCORE
        cmp     byte [form],0
        jne     .sfx_only
        mov     byte [form],1
        mov     byte [hp],2
.sfx_only:
        push    si
        mov     si,sfx_powerup
        call    PlaySfx
        pop     si

.next:
        inc     di
        cmp     di,MUSHROOM_MAX
        jae     .done
        jmp     near .loop
.done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

MushroomDraw:
        push    ax
        push    bx
        push    si
        xor     bx,bx
.loop:
        cmp     byte [mush_active+bx],0
        je      .next
        mov     si,bx
        shl     si,1
        mov     ax,[mush_x+si]
        sub     ax,[camera_x]
        cmp     ax,-TILE_SIZE
        jle     .next
        cmp     ax,SCREEN_W
        jge     .next
        push    ax
        push    word [mush_y+si]
        push    word spr_mushroom
        push    word 0
        call    DrawSprite
.next:
        inc     bx
        cmp     bx,MUSHROOM_MAX
        jb      .loop
        pop     si
        pop     bx
        pop     ax
        ret

; AwardCoin: +1 coin, +200 score, 100 coins -> +1 UP, plays coin/1up beep!
AwardCoin:
        push    si
        inc     word [coin_count]
        add     word [score_value],COIN_SCORE
        inc     byte [coin_life_acc]
        cmp     byte [coin_life_acc],100
        jb      .normal_coin
        mov     byte [coin_life_acc],0
        cmp     byte [lives],MAX_LIVES
        jae     .play_1up
        inc     byte [lives]
.play_1up:
        mov     si,sfx_powerup
        call    PlaySfx
        pop     si
        ret
.normal_coin:
        mov     si,sfx_coin
        call    PlaySfx
        pop     si
        ret

CoinUpdate:
        push    ax
        cmp     byte [coin_active],0
        je      .done
        sub     word [coin_y],2
        dec     byte [coin_timer]
        jnz     .done
        mov     byte [coin_active],0
.done:
        pop     ax
        ret

CoinDraw:
        push    ax
        cmp     byte [coin_active],0
        je      .done
        mov     ax,[coin_x]
        sub     ax,[camera_x]
        push    ax
        push    word [coin_y]
        push    word spr_coin
        push    word 0
        call    DrawSprite
.done:
        pop     ax
        ret

WorldCoinInit:
        push    ax
        push    cx
        push    di
        push    es
        push    cs
        pop     es
        mov     di,wcoin_taken
        mov     cx,WCOIN_COUNT
        xor     al,al
        rep     stosb
        pop     es
        pop     di
        pop     cx
        pop     ax
        ret

WorldCoinUpdate:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        mov     dx,[y_int]
        mov     di,dx
        sub     di,TILE_SIZE
        cmp     byte [form],0
        je      .height_ready
        sub     di,TILE_SIZE
.height_ready:
        xor     si,si
        xor     bx,bx
.loop:
        cmp     byte [wcoin_taken+bx],0
        jne     .next
        mov     ax,[x_int]
        add     ax,13
        mov     cx,[wcoin_x+si]
        add     cx,2
        cmp     ax,cx
        jl      .next
        mov     ax,[x_int]
        add     ax,2
        mov     cx,[wcoin_x+si]
        add     cx,14
        cmp     ax,cx
        jg      .next
        mov     cx,[wcoin_y+si]
        add     cx,14
        cmp     di,cx
        jg      .next
        mov     cx,[wcoin_y+si]
        add     cx,2
        cmp     dx,cx
        jl      .next

        mov     byte [wcoin_taken+bx],1
        call    AwardCoin
.next:
        add     si,2
        inc     bx
        cmp     bx,WCOIN_COUNT
        jae     .wc_done
        jmp     near .loop
.wc_done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

WorldCoinDraw:
        push    ax
        push    bx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        cmp     byte [wcoin_taken+bx],0
        jne     .next
        mov     ax,[wcoin_x+si]
        sub     ax,[camera_x]
        cmp     ax,-TILE_SIZE
        jle     .next
        cmp     ax,SCREEN_W
        jge     .next
        push    ax
        push    word [wcoin_y+si]
        push    word spr_coin
        push    word 0
        call    DrawSprite
.next:
        add     si,2
        inc     bx
        cmp     bx,WCOIN_COUNT
        jae     .wc_done
        jmp     near .loop
.wc_done:
        pop     si
        pop     bx
        pop     ax
        ret

; ============================================================================
;                       ENEMIES (GOOMBAS & DARK CREEPERS)
; ============================================================================
EnemyInit:
        push    ax
        push    bx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        mov     ax,[enemy_start_x+si]
        mov     [enemy_x+si],ax
        mov     ax,[enemy_start_y+si]
        mov     [enemy_y+si],ax
        mov     ax,[enemy_start_left+si]
        mov     [enemy_left+si],ax
        mov     ax,[enemy_start_right+si]
        mov     [enemy_right+si],ax
        mov     al,[enemy_start_type+bx]
        mov     [enemy_type+bx],al
        mov     byte [enemy_dir+bx],1
        mov     byte [enemy_active+bx],1
        mov     byte [enemy_anim+bx],0
        add     si,2
        inc     bx
        cmp     bx,ENEMY_COUNT
        jb      .loop
        pop     si
        pop     bx
        pop     ax
        ret

EnemyUpdate:
        push    ax
        push    bx
        push    dx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        cmp     byte [enemy_active+bx],0
        jne     .active
        jmp     near .next_enemy
.active:
        inc     byte [enemy_anim+bx]
        ; Type 0 (Goomba) moves every 2nd frame; Type 1 (Creeper) moves every frame!
        cmp     byte [enemy_type+bx],1
        je      .do_move
        test    byte [enemy_anim+bx],1
        jnz     .check_collision
.do_move:
        cmp     byte [enemy_dir+bx],0
        je      .move_left
        inc     word [enemy_x+si]
        mov     ax,[enemy_x+si]
        cmp     ax,[enemy_right+si]
        jb      .check_collision
        mov     byte [enemy_dir+bx],0
        jmp     .check_collision
.move_left:
        dec     word [enemy_x+si]
        mov     ax,[enemy_x+si]
        cmp     ax,[enemy_left+si]
        ja      .check_collision
        mov     byte [enemy_dir+bx],1

.check_collision:
        ; Horizontal overlap
        mov     ax,[x_int]
        add     ax,13
        cmp     ax,[enemy_x+si]
        jg      .ec_ok1
        jmp     near .next_enemy
.ec_ok1:
        mov     ax,[enemy_x+si]
        add     ax,14
        cmp     [x_int],ax
        jl      .ec_ok2
        jmp     near .next_enemy
.ec_ok2:

        ; Vertical overlap against [enemy_y - 16 .. enemy_y]
        mov     dx,[enemy_y+si]
        sub     dx,TILE_SIZE            ; DX = enemy top
        mov     ax,[y_int]
        cmp     ax,dx
        jg      .ec_y1
        jmp     near .next_enemy
.ec_y1:
        cmp     byte [form],0
        je      .small_h
        sub     ax,TILE_SIZE*2
        jmp     .h_ready
.small_h:
        sub     ax,TILE_SIZE
.h_ready:
        cmp     ax,[enemy_y+si]
        jge     .next_enemy

        ; Stomp check: falling + previous feet near/above enemy head
        cmp     word [player_prev_vy],0
        jle     .side_contact
        mov     ax,dx
        add     ax,4                    ; 4px generous stomp window
        cmp     [player_prev_y],ax
        jg      .side_contact
        cmp     [y_int],dx
        jl      .side_contact

        ; Stomped!
        mov     byte [enemy_active+bx],0
        mov     word [vel_y],STOMP_BOUNCE_SPEED
        mov     byte [on_ground],0
        inc     byte [stomp_chain]
        add     word [score_value],STOMP_SCORE
        push    si
        mov     si,sfx_stomp
        call    PlaySfx
        pop     si
        jmp     .next_enemy

.side_contact:
        call    PlayerHurt
        cmp     byte [pending_death],0
        jne     .done

.next_enemy:
        add     si,2
        inc     bx
        cmp     bx,ENEMY_COUNT
        jae     .done
        jmp     near .loop
.done:
        pop     si
        pop     dx
        pop     bx
        pop     ax
        ret

EnemyDraw:
        push    ax
        push    bx
        push    dx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        cmp     byte [enemy_active+bx],0
        je      .next_enemy
        mov     ax,[enemy_x+si]
        sub     ax,[camera_x]
        cmp     ax,-TILE_SIZE
        jle     .next_enemy
        cmp     ax,SCREEN_W
        jge     .next_enemy

        mov     dx,[enemy_y+si]
        sub     dx,TILE_SIZE
        push    ax
        push    dx
        ; Select sprite & walking animation frame
        cmp     byte [enemy_type+bx],1
        je      .creeper_spr
        test    byte [enemy_anim+bx],8
        jnz     .g2
        push    word spr_goomba_1
        jmp     .draw
.g2:
        push    word spr_goomba_2
        jmp     .draw
.creeper_spr:
        test    byte [enemy_anim+bx],4
        jnz     .c2
        push    word spr_creeper_1
        jmp     .draw
.c2:
        push    word spr_creeper_2
.draw:
        push    word 0
        call    DrawSprite
.next_enemy:
        add     si,2
        inc     bx
        cmp     bx,ENEMY_COUNT
        jae     .ed_done
        jmp     near .loop
.ed_done:
        pop     si
        pop     dx
        pop     bx
        pop     ax
        ret

; ============================================================================
;                       HUD & OFFSCREEN TEXT RENDERER
; ============================================================================
; DrawCharXY(x, y, char, color, scale) - fast direct framebuffer glyph plot
DrawCharXY:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    es

        ; Bounds check (fast reject if clipped)
        mov     cx,[bp+4]               ; scale (1 or 2)
        mov     ax,8
        cmp     cx,2
        jne     .dim_ok
        mov     ax,16
.dim_ok:
        mov     bx,[bp+12]              ; x
        test    bx,bx
        jns     .cx_ok1
        jmp     near .done
.cx_ok1:
        mov     dx,SCREEN_W
        sub     dx,ax
        cmp     bx,dx
        jle     .cx_ok2
        jmp     near .done
.cx_ok2:

        mov     bx,[bp+10]              ; y
        test    bx,bx
        jns     .cy_ok1
        jmp     near .done
.cy_ok1:
        mov     dx,SCREEN_H
        sub     dx,ax
        cmp     bx,dx
        jle     .cy_ok2
        jmp     near .done
.cy_ok2:

        mov     al,[bp+8]               ; ASCII char
        cmp     al,'a'
        jb      .no_upper
        cmp     al,'z'
        ja      .no_upper
        sub     al,32
.no_upper:
        cmp     al,' '
        jb      .space
        cmp     al,'Z'
        jbe     .in_range
.space:
        mov     al,' '
.in_range:
        sub     al,' '
        xor     ah,ah
        shl     ax,3
        mov     si,ax
        add     si,font_glyphs

        ; DI = y * 320 + x
        mov     di,bx
        shl     di,8
        shl     bx,6
        add     di,bx
        add     di,[bp+12]
        mov     es,[fb_seg]

        mov     dl,[bp+6]               ; color
        mov     dh,dl                   ; DX = color:color for 2x2 word writes
        mov     bl,8                    ; 8 glyph rows
        cmp     word [bp+4],2
        je      .row_2x

.row_1x:
        mov     al,[si]
        inc     si
        mov     cx,8
.bit_1x:
        shl     al,1
        jnc     .skip_1x
        mov     [es:di],dl
.skip_1x:
        inc     di
        loop    .bit_1x
        add     di,SCREEN_W-8
        dec     bl
        jnz     .row_1x
        jmp     .done

.row_2x:
        mov     al,[si]
        inc     si
        mov     cx,8
.bit_2x:
        shl     al,1
        jnc     .skip_2x
        mov     [es:di],dx
        mov     [es:di+SCREEN_W],dx
.skip_2x:
        add     di,2
        loop    .bit_2x
        add     di,(SCREEN_W*2)-16
        dec     bl
        jnz     .row_2x

.done:
        pop     es
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     10

; DrawTextShadow(x, y, str_ptr, color) - crisp 8x8 text with black drop shadow
DrawTextShadow:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        mov     ax,[bp+10]              ; x
        mov     bx,[bp+8]               ; y
        mov     si,[bp+6]               ; str
.loop:
        mov     cl,[si]
        test    cl,cl
        jz      .done
        inc     si
        cmp     cl,' '
        je      .adv
        xor     ch,ch
        ; shadow
        mov     dx,ax
        inc     dx
        push    dx
        mov     dx,bx
        inc     dx
        push    dx
        push    cx
        push    word C_BLACK
        push    word 1
        call    DrawCharXY
        ; foreground
        push    ax
        push    bx
        push    cx
        push    word [bp+4]
        push    word 1
        call    DrawCharXY
.adv:
        add     ax,8
        jmp     .loop
.done:
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     8

; DrawBigTextShadow(x, y, str_ptr, color) - 16x16 chunky banner text
DrawBigTextShadow:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        mov     ax,[bp+10]
        mov     bx,[bp+8]
        mov     si,[bp+6]
.loop:
        mov     cl,[si]
        test    cl,cl
        jz      .done
        inc     si
        cmp     cl,' '
        je      .adv
        xor     ch,ch
        mov     dx,ax
        add     dx,2
        push    dx
        mov     dx,bx
        add     dx,2
        push    dx
        push    cx
        push    word C_BLACK
        push    word 2
        call    DrawCharXY

        push    ax
        push    bx
        push    cx
        push    word [bp+4]
        push    word 2
        call    DrawCharXY
.adv:
        add     ax,16
        jmp     .loop
.done:
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     8

; DrawNumberShadow(x, y, value, digits, color)
DrawNumberShadow:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        mov     ax,[bp+8]               ; value
        mov     cx,[bp+6]               ; digits
        mov     di,cx
        mov     bx,10
.split:
        xor     dx,dx
        div     bx
        push    dx
        loop    .split
        mov     cx,di
        mov     ax,[bp+12]              ; x
        mov     bx,[bp+10]              ; y
.show:
        pop     dx
        add     dx,'0'
        mov     si,ax
        inc     si
        push    si
        mov     si,bx
        inc     si
        push    si
        push    dx
        push    word C_BLACK
        push    word 1
        call    DrawCharXY

        push    ax
        push    bx
        push    dx
        push    word [bp+4]
        push    word 1
        call    DrawCharXY
        add     ax,8
        loop    .show
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     10

DrawLives:
        push    ax
        push    bx
        push    cx
        xor     cx,cx
        mov     cl,[lives]
        test    cl,cl
        jnz     .has_lives
        jmp     near .done
.has_lives:
        cmp     cl,3
        jbe     .draw_icons
        ; >3 lives: draw 1 heart + 'xN'
        push    word 74
        push    word 10
        push    word spr_heart
        push    word 0
        call    DrawSprite
        push    word 92
        push    word 13
        push    word str_x_prefix
        push    word C_WHITE
        call    DrawTextShadow
        mov     al,[lives]
        xor     ah,ah
        push    word 100
        push    word 13
        push    ax
        push    word 1
        push    word C_YELLOW
        call    DrawNumberShadow
        jmp     .done
.draw_icons:
        mov     bx,72
.draw:
        push    bx
        push    word 10
        push    word spr_heart
        push    word 0
        call    DrawSprite
        add     bx,15
        loop    .draw
.done:
        pop     cx
        pop     bx
        pop     ax
        ret

; ComputeCurrentPage -> AX = 1..32
ComputeCurrentPage:
        push    bx
        push    dx
        mov     ax,[x_int]
        xor     dx,dx
        mov     bx,SCREEN_W
        div     bx
        inc     ax
        cmp     ax,PAGES_TOTAL
        jbe     .ok
        mov     ax,PAGES_TOTAL
.ok:
        pop     dx
        pop     bx
        ret

DrawHUD:
        push    ax
        ; Col 1: SCORE
        push    word 8
        push    word 4
        push    word str_hud_score
        push    word C_WHITE
        call    DrawTextShadow
        push    word 8
        push    word 13
        push    word [score_value]
        push    word 6
        push    word C_YELLOW
        call    DrawNumberShadow

        ; Col 2: LIVES label (icons drawn by DrawLives)
        push    word 74
        push    word 4
        push    word str_hud_lives
        push    word C_WHITE
        call    DrawTextShadow

        ; Col 3: COINS
        push    word 140
        push    word 4
        push    word str_hud_coins
        push    word C_WHITE
        call    DrawTextShadow
        push    word 140
        push    word 13
        push    word str_x_prefix
        push    word C_YELLOW
        call    DrawTextShadow
        push    word 148
        push    word 13
        push    word [coin_count]
        push    word 3
        push    word C_YELLOW
        call    DrawNumberShadow

        ; Col 4: PAGE XX/32
        push    word 198
        push    word 4
        push    word str_hud_page
        push    word C_WHITE
        call    DrawTextShadow
        call    ComputeCurrentPage
        push    word 198
        push    word 13
        push    ax
        push    word 2
        push    word C_CYAN
        call    DrawNumberShadow
        push    word 214
        push    word 13
        push    word str_slash_32
        push    word C_WHITE
        call    DrawTextShadow

        ; Col 5: TIME
        push    word 268
        push    word 4
        push    word str_hud_time
        push    word C_WHITE
        call    DrawTextShadow
        push    word 276
        push    word 13
        push    word [time_left]
        push    word 3
        push    word C_LGREEN
        call    DrawNumberShadow
        pop     ax
        ret

DrawPauseBanner:
        push    word 104
        push    word 82
        push    word 112
        push    word 34
        push    word C_DARK_BG
        push    word C_OUTLINE
        push    word C_YELLOW
        call    DrawPanelBox
        push    word 112
        push    word 91
        push    word str_paused
        push    word C_YELLOW
        call    DrawBigTextShadow
        ret

; ============================================================================
;                       START, DEATH & END SCREENS
; ============================================================================
; WaitScreenEnterOrEsc(min_lock_ticks) -> AL = 0 (ENTER) or 1 (ESC)
WaitTickAndCheckKeys:
        push    bx
.wait:
        hlt
        mov     ax,[tick_count]
        cmp     ax,[last_tick]
        je      .wait
        mov     [last_tick],ax
        pop     bx
        ret

; StartScreen: vibrant animated title card -> ENTER starts, ESC exits
StartScreen:
        push    bx
        push    cx
        push    dx
        mov     word [camera_x],0
        mov     ax,[tick_count]
        mov     [last_tick],ax

.loop:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ESC],0
        je      .chk_enter
        mov     al,1
        jmp     near .out
.chk_enter:
        cmp     byte [key_state+SC_ENTER],0
        je      .draw_start
        jmp     near .wait_release

.draw_start:
        ; Draw scenic Mario backdrop
        call    ClearFrame
        call    DrawClouds
        push    word 12
        call    DrawHillWorld
        push    word 210
        call    DrawBushWorld
        call    DrawGround

        ; Decorative green pipe on right
        push    word 256
        push    word 128
        push    word 32
        push    word 32
        push    word C_OUTLINE
        call    FillRect
        push    word 257
        push    word 128
        push    word 30
        push    word 32
        push    word C_GRASS
        call    FillRect
        push    word 260
        push    word 128
        push    word 5
        push    word 32
        push    word C_LGREEN
        call    FillRect
        push    word 252
        push    word 120
        push    word 40
        push    word 8
        push    word C_OUTLINE
        call    FillRect
        push    word 253
        push    word 121
        push    word 38
        push    word 6
        push    word C_GRASS
        call    FillRect
        push    word 256
        push    word 121
        push    word 7
        push    word 6
        push    word C_LGREEN
        call    FillRect

        ; Decorative bricks, ? block, coins, Mario, Goomba
        push    word 112
        push    word 100
        push    word tile_brick_wall
        call    DrawTile16
        push    word 128
        push    word 100
        push    word spr_question
        call    DrawTile16
        push    word 144
        push    word 100
        push    word tile_brick_wall
        call    DrawTile16
        push    word 128
        push    word 80
        push    word spr_coin
        push    word 0
        call    DrawSprite

        push    word 52
        push    word 144
        push    word spr_small_run
        push    word 0
        call    DrawSprite
        push    word 186
        push    word 144
        push    word spr_goomba_1
        push    word 0
        call    DrawSprite

        ; Title Banner Box
        push    word 22
        push    word 14
        push    word 276
        push    word 58
        push    word C_DARK_BG
        push    word C_OUTLINE
        push    word C_YELLOW
        call    DrawPanelBox

        push    word 72
        push    word 24
        push    word str_title_main
        push    word C_RED
        call    DrawBigTextShadow
        push    word 76
        push    word 50
        push    word str_title_sub
        push    word C_CYAN
        call    DrawTextShadow

        ; Blinking "PRESS ENTER TO START"
        test    word [anim_global],16
        jnz     .skip_blink
        push    word 80
        push    word 78
        push    word str_press_enter_start
        push    word C_YELLOW
        call    DrawTextShadow
.skip_blink:
        ; Controls card in bottom strip
        push    word 24
        push    word 192
        push    word str_controls_bar
        push    word C_WHITE
        call    DrawTextShadow

        call    PresentFrame
        jmp     near .loop

.wait_release:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ENTER],0
        jne     .wait_release
        xor     al,al
.out:
        pop     dx
        pop     cx
        pop     bx
        ret

; DeathScreen: shown when Mario loses a life (lives > 0)
; Displays remaining lives, score achieved, coins & page reached
DeathScreen:
        push    bx
        push    cx
        push    dx
        mov     byte [screen_lock],15
        mov     ax,[tick_count]
        mov     [last_tick],ax

.loop:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ESC],0
        je      .chk_lock
        mov     al,1
        jmp     near .out
.chk_lock:
        cmp     byte [screen_lock],0
        je      .chk_enter
        dec     byte [screen_lock]
        jmp     .draw
.chk_enter:
        cmp     byte [key_state+SC_ENTER],0
        je      .draw
        jmp     near .wait_release

.draw:
        mov     al,C_BLACK
        call    ClearBufferColor

        ; Crimson & Gold framed panel
        push    word 24
        push    word 20
        push    word 272
        push    word 160
        push    word C_DARK_BG
        push    word C_RED
        push    word C_YELLOW
        call    DrawPanelBox

        push    word 72
        push    word 32
        push    word str_you_died
        push    word C_RED
        call    DrawBigTextShadow

        ; Draw Remaining Lives label + heart icons + digit
        push    word 52
        push    word 68
        push    word str_lives_rem
        push    word C_WHITE
        call    DrawTextShadow
        mov     al,[lives]
        xor     ah,ah
        push    word 204
        push    word 68
        push    ax
        push    word 1
        push    word C_YELLOW
        call    DrawNumberShadow

        xor     cx,cx
        mov     cl,[lives]
        mov     bx,222
.heart_loop:
        push    bx
        push    word 65
        push    word spr_heart
        push    word 0
        call    DrawSprite
        add     bx,15
        loop    .heart_loop

        ; Score Achieved
        push    word 52
        push    word 92
        push    word str_score_ach
        push    word C_WHITE
        call    DrawTextShadow
        push    word 204
        push    word 92
        push    word [score_value]
        push    word 6
        push    word C_CYAN
        call    DrawNumberShadow

        ; Coins & Page Reached
        push    word 52
        push    word 114
        push    word str_coins_col
        push    word C_WHITE
        call    DrawTextShadow
        push    word 204
        push    word 114
        push    word [coin_count]
        push    word 3
        push    word C_YELLOW
        call    DrawNumberShadow

        push    word 52
        push    word 134
        push    word str_page_reach
        push    word C_WHITE
        call    DrawTextShadow
        call    ComputeCurrentPage
        push    word 204
        push    word 134
        push    ax
        push    word 2
        push    word C_LGREEN
        call    DrawNumberShadow
        push    word 220
        push    word 134
        push    word str_slash_32
        push    word C_WHITE
        call    DrawTextShadow

        test    word [anim_global],16
        jnz     .skip_prompt
        push    word 68
        push    word 158
        push    word str_press_enter_cont
        push    word C_LGREEN
        call    DrawTextShadow
.skip_prompt:
        call    PresentFrame
        jmp     near .loop

.wait_release:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ENTER],0
        jne     .wait_release
        xor     al,al
.out:
        pop     dx
        pop     cx
        pop     bx
        ret

; GameOverScreen: End Screen when all lives are gone (lives == 0)
GameOverScreen:
        push    bx
        push    cx
        push    dx
        mov     byte [screen_lock],15
        mov     ax,[tick_count]
        mov     [last_tick],ax

.loop:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ESC],0
        je      .chk_lock
        mov     al,1
        jmp     near .out
.chk_lock:
        cmp     byte [screen_lock],0
        je      .chk_enter
        dec     byte [screen_lock]
        jmp     .draw
.chk_enter:
        cmp     byte [key_state+SC_ENTER],0
        je      .draw
        jmp     near .wait_release

.draw:
        mov     al,C_BLACK
        call    ClearBufferColor

        push    word 20
        push    word 16
        push    word 280
        push    word 168
        push    word C_DARK_BG
        push    word C_CRIMSON
        push    word C_RED
        call    DrawPanelBox

        ; Flanking Goomba & Creeper sprites
        push    word 38
        push    word 32
        push    word spr_goomba_1
        push    word 0
        call    DrawSprite
        push    word 266
        push    word 32
        push    word spr_creeper_1
        push    word 0
        call    DrawSprite

        push    word 88
        push    word 30
        push    word str_gameover_big
        push    word C_RED
        call    DrawBigTextShadow

        push    word 48
        push    word 68
        push    word str_lives_rem
        push    word C_WHITE
        call    DrawTextShadow
        push    word 208
        push    word 68
        push    word 0
        push    word 1
        push    word C_RED
        call    DrawNumberShadow

        push    word 48
        push    word 90
        push    word str_score_ach
        push    word C_WHITE
        call    DrawTextShadow
        push    word 208
        push    word 90
        push    word [score_value]
        push    word 6
        push    word C_YELLOW
        call    DrawNumberShadow

        push    word 48
        push    word 112
        push    word str_coins_col
        push    word C_WHITE
        call    DrawTextShadow
        push    word 208
        push    word 112
        push    word [coin_count]
        push    word 3
        push    word C_YELLOW
        call    DrawNumberShadow

        push    word 48
        push    word 134
        push    word str_page_reach
        push    word C_WHITE
        call    DrawTextShadow
        call    ComputeCurrentPage
        push    word 208
        push    word 134
        push    ax
        push    word 2
        push    word C_CYAN
        call    DrawNumberShadow
        push    word 224
        push    word 134
        push    word str_slash_32
        push    word C_WHITE
        call    DrawTextShadow

        test    word [anim_global],16
        jnz     .skip_prompt
        push    word 76
        push    word 160
        push    word str_press_enter_title
        push    word C_LGREEN
        call    DrawTextShadow
.skip_prompt:
        call    PresentFrame
        jmp     near .loop

.wait_release:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ENTER],0
        jne     .wait_release
        xor     al,al
.out:
        pop     dx
        pop     cx
        pop     bx
        ret

; LevelCompleteScreen: Victory End Screen on clearing all 32 pages
LevelCompleteScreen:
        push    bx
        push    cx
        push    dx

        ; Compute time bonus = time_left * 50 (add once)
        mov     ax,[time_left]
        mov     bx,50
        mul     bx
        mov     [time_bonus],ax
        mov     ax,[score_value]
        mov     [base_score_tmp],ax
        mov     ax,[time_bonus]
        add     [score_value],ax

        mov     byte [screen_lock],15
        mov     ax,[tick_count]
        mov     [last_tick],ax

.loop:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ESC],0
        je      .chk_lock
        mov     al,1
        jmp     near .out
.chk_lock:
        cmp     byte [screen_lock],0
        je      .chk_enter
        dec     byte [screen_lock]
        jmp     .draw
.chk_enter:
        cmp     byte [key_state+SC_ENTER],0
        je      .draw
        jmp     near .wait_release

.draw:
        mov     al,C_BLACK
        call    ClearBufferColor

        push    word 16
        push    word 12
        push    word 288
        push    word 176
        push    word C_DARK_BG
        push    word C_YELLOW
        push    word C_LGREEN
        call    DrawPanelBox

        ; Decorative icons
        push    word 32
        push    word 26
        push    word spr_mushroom
        push    word 0
        call    DrawSprite
        push    word 272
        push    word 26
        push    word spr_coin
        push    word 0
        call    DrawSprite
        push    word 32
        push    word 154
        push    word spr_small_jump
        push    word 0
        call    DrawSprite

        push    word 96
        push    word 22
        push    word str_victory_big
        push    word C_YELLOW
        call    DrawBigTextShadow
        push    word 76
        push    word 46
        push    word str_all_32_clear
        push    word C_LGREEN
        call    DrawTextShadow

        push    word 44
        push    word 68
        push    word str_base_score
        push    word C_WHITE
        call    DrawTextShadow
        push    word 206
        push    word 68
        push    word [base_score_tmp]
        push    word 6
        push    word C_WHITE
        call    DrawNumberShadow

        push    word 44
        push    word 86
        push    word str_coins_col
        push    word C_WHITE
        call    DrawTextShadow
        push    word 206
        push    word 86
        push    word [coin_count]
        push    word 3
        push    word C_YELLOW
        call    DrawNumberShadow

        push    word 44
        push    word 104
        push    word str_time_bonus_lbl
        push    word C_WHITE
        call    DrawTextShadow
        push    word 206
        push    word 104
        push    word [time_bonus]
        push    word 5
        push    word C_CYAN
        call    DrawNumberShadow

        push    word 44
        push    word 122
        push    word str_final_score_lbl
        push    word C_YELLOW
        call    DrawTextShadow
        push    word 206
        push    word 122
        push    word [score_value]
        push    word 6
        push    word C_YELLOW
        call    DrawNumberShadow

        push    word 44
        push    word 140
        push    word str_lives_rem
        push    word C_WHITE
        call    DrawTextShadow
        mov     al,[lives]
        xor     ah,ah
        push    word 206
        push    word 140
        push    ax
        push    word 1
        push    word C_LGREEN
        call    DrawNumberShadow

        test    word [anim_global],16
        jnz     .skip_prompt
        push    word 76
        push    word 164
        push    word str_press_enter_title
        push    word C_CYAN
        call    DrawTextShadow
.skip_prompt:
        call    PresentFrame
        jmp     near .loop

.wait_release:
        call    WaitTickAndCheckKeys
        cmp     byte [key_state+SC_ENTER],0
        jne     .wait_release
        xor     al,al
.out:
        pop     dx
        pop     cx
        pop     bx
        ret

; ============================================================================
;                                   DATA
; ============================================================================
msg_no_memory   db  'Not enough free memory for the frame buffer.',13,10,'$'

; ---- system / interrupt / screen state -------------------------------------
fb_seg          dw  0
old_kb_off      dw  0
old_kb_seg      dw  0
old_timer       dd  0
tick_count      dw  0
last_tick       dw  0
anim_global     dw  0
bios_acc        dw  0
ext_pending     db  0
paused          db  0
pending_death   db  0
screen_lock     db  0

; ---- audio state -----------------------------------------------------------
music_enabled   db  0
note_index      dw  0
note_timer      dw  0
sfx_active      db  0
sfx_ptr         dw  0
sfx_timer       dw  0

; ---- keyboard table & latches ----------------------------------------------
key_state       times 128 db 0
p_latch         db  0
s_latch         db  0
h_latch         db  0
jump_latch      db  0

; ---- hero state ------------------------------------------------------------
x_int           dw  0
x_frac          db  0
y_int           dw  0
y_frac          db  0
player_prev_y   dw  0
player_prev_vy  dw  0
vel_x           dw  0
vel_y           dw  0
on_ground       db  1
form            db  0
hp              db  1
invuln_timer    db  0
stomp_chain     db  0
facing          db  FACING_RIGHT
last_dir        db  FACING_RIGHT
anim_counter    db  0
run_frame       db  0
camera_x        dw  0
lives           db  START_LIVES

; ---- runtime entity arrays -------------------------------------------------
enemy_x         times ENEMY_COUNT dw 0
enemy_y         times ENEMY_COUNT dw 0
enemy_left      times ENEMY_COUNT dw 0
enemy_right     times ENEMY_COUNT dw 0
enemy_dir       times ENEMY_COUNT db 0
enemy_active    times ENEMY_COUNT db 0
enemy_anim      times ENEMY_COUNT db 0
enemy_type      times ENEMY_COUNT db 0

question_x      times QUESTION_COUNT dw 0
question_y      times QUESTION_COUNT dw 0
question_used   times QUESTION_COUNT db 0
question_content times QUESTION_COUNT db 0

coin_x          dw  0
coin_y          dw  0
coin_active     db  0
coin_timer      db  0

mush_x          times MUSHROOM_MAX dw 0
mush_y          times MUSHROOM_MAX dw 0
mush_dir        times MUSHROOM_MAX db 1
mush_active     times MUSHROOM_MAX db 0

wcoin_taken     times WCOIN_COUNT db 0

score_value     dw  0
base_score_tmp  dw  0
coin_count      dw  0
coin_life_acc   db  0
time_left       dw  0
level_complete  db  0
time_tick       db  0
time_bonus      dw  0

foot_probe_offsets db 2, 13

; ---- UI & screen strings ---------------------------------------------------
str_hud_score         db 'SCORE',0
str_hud_lives         db 'LIVES',0
str_hud_coins         db 'COINS',0
str_hud_page          db 'PAGE',0
str_hud_time          db 'TIME',0
str_x_prefix          db 'X',0
str_slash_32          db '/32',0
str_paused            db 'PAUSED',0

str_title_main        db 'SUPER MARIO',0
str_title_sub         db '32-PAGE RETRO EDITION',0
str_press_enter_start db 'PRESS ENTER TO START',0
str_controls_bar      db 'ARROWS:MOVE  SHIFT:RUN  SPACE:JUMP',0

str_you_died          db 'MARIO DOWN!',0
str_gameover_big      db 'GAME OVER',0
str_victory_big       db 'VICTORY!',0
str_all_32_clear      db 'ALL 32 PAGES CLEARED!',0

str_lives_rem         db 'REMAINING LIVES :',0
str_score_ach         db 'SCORE ACHIEVED  :',0
str_coins_col         db 'COINS COLLECTED :',0
str_page_reach        db 'PAGE REACHED    :',0
str_base_score        db 'BASE SCORE      :',0
str_time_bonus_lbl    db 'TIME BONUS      :',0
str_final_score_lbl   db 'FINAL SCORE     :',0
str_press_enter_cont  db 'PRESS ENTER TO CONTINUE',0
str_press_enter_title db 'PRESS ENTER FOR TITLE',0

; ---- Vibrant 26-color DAC Palette (6-bit R,G,B 0..63) ----------------------
palette_table:
        db   0, 0, 0            ; 0  C_BLACK / transparent
        db  20,40,63            ; 1  C_SKY (vivid electric Mario blue)
        db  63, 6, 4            ; 2  C_RED (bright arcade scarlet)
        db  63,48,36            ; 3  C_SKIN
        db   4,22,63            ; 4  C_BLUE (rich cobalt)
        db  38,18, 2            ; 5  C_BROWN
        db  63,56, 4            ; 6  C_YELLOW (vivid gold)
        db   4,46, 6            ; 7  C_GRASS (emerald green)
        db  52,20, 4            ; 8  C_DIRT (vibrant brick terracotta)
        db  63,63,63            ; 9  C_WHITE
        db  26,63,18            ; 10 C_LGREEN (neon lime highlight)
        db   2, 2, 4            ; 11 C_OUTLINE (solid near-black rim)
        db  44,56,63            ; 12 C_CLOUD_SHADE (crisp ice cyan)
        db   2,28, 4            ; 13 C_DGREEN (deep forest green)
        db   0,18, 2            ; 14 C_HILL_DOT
        db  61,35,14            ; 15 C_BRICK_LT (warm brick bevel highlight)
        db  26, 9, 2            ; 16 C_BRICK_DK (deep brick mortar & shadow)
        db  56,36, 0            ; 17 C_GOLD_DK (amber coin/? shadow)
        db   4, 6,18            ; 18 C_DARK_BG (midnight navy)
        db  44, 2, 4            ; 19 C_CRIMSON
        db  40, 8,56            ; 20 C_PURPLE (fast creeper body)
        db  60,14,48            ; 21 C_MAGENTA (fast creeper glow)
        db  10,58,63            ; 22 C_CYAN (electric UI cyan)
        db  14,32,62            ; 23 C_SKY_TOP (upper sky gradient)
        db  36,38,42            ; 24 C_GRAY (castle stone)
        db  20,22,26            ; 25 C_DGRAY (castle mortar & used block)

; ---- Sound Effects Tables (PIT divisor, duration in 30 Hz ticks) -----------
sfx_jump:
        dw  N_C5, 1, N_G5, 1, N_C6, 2, MUSIC_END_MARKER, 0

sfx_coin:
        dw  N_B5, 2, N_E6, 5, MUSIC_END_MARKER, 0

sfx_stomp:
        dw  N_E4, 1, N_A4, 1, MUSIC_END_MARKER, 0

sfx_powerup:
        dw  N_C5, 1, N_E5, 1, N_G5, 1, N_C6, 1, N_G5, 1, N_E6, 3, MUSIC_END_MARKER, 0

sfx_hurt:
        dw  N_G4, 2, N_E4, 2, N_C4, 3, MUSIC_END_MARKER, 0

sfx_gameover:
        dw  N_B4, 2, N_F5, 2, N_RST, 1, N_F5, 2, N_F5, 2, N_E5, 2
        dw  N_D5, 2, N_C5, 3, N_E4, 2, N_C4, 5, MUSIC_END_MARKER, 0

sfx_win:
        dw  N_G4, 2, N_C5, 2, N_E5, 2, N_G5, 2, N_C6, 2, N_E6, 4
        dw  N_G5, 2, N_C6, 6, MUSIC_END_MARKER, 0

; ---- Retro Super Mario Theme (full intro + main phrase + repeat, staccato) -
music_melody:
        ; Intro riff: E5, E5, RST, E5, RST, C5, E5, G5, RST, G4
        dw  N_E5, DUR(2),  N_RST, 1
        dw  N_E5, DUR(2),  N_RST, DUR(2)
        dw  N_E5, DUR(2),  N_RST, DUR(2)
        dw  N_C5, DUR(2),  N_RST, 1
        dw  N_E5, DUR(3),  N_RST, 1
        dw  N_G5, DUR(4),  N_RST, DUR(4)
        dw  N_G4, DUR(4),  N_RST, DUR(4)

        ; Main phrase 1
        dw  N_C5, DUR(4),  N_RST, DUR(2)
        dw  N_G4, DUR(4),  N_RST, DUR(2)
        dw  N_E4, DUR(4),  N_RST, DUR(2)
        dw  N_A4, DUR(3),  N_RST, 1
        dw  N_B4, DUR(3),  N_RST, 1
        dw  N_AS4,DUR(2),  N_RST, 1
        dw  N_A4, DUR(3),  N_RST, 1
        dw  N_G4, DUR(3),  N_RST, 1
        dw  N_E5, DUR(3),  N_RST, 1
        dw  N_G5, DUR(3),  N_RST, 1
        dw  N_A5, DUR(4),  N_RST, 1
        dw  N_F5, DUR(2),  N_RST, 1
        dw  N_G5, DUR(2),  N_RST, DUR(2)
        dw  N_E5, DUR(3),  N_RST, 1
        dw  N_C5, DUR(2),  N_RST, 1
        dw  N_D5, DUR(2),  N_RST, 1
        dw  N_B4, DUR(4),  N_RST, DUR(2)

        ; Repeat main phrase
        dw  N_C5, DUR(4),  N_RST, DUR(2)
        dw  N_G4, DUR(4),  N_RST, DUR(2)
        dw  N_E4, DUR(4),  N_RST, DUR(2)
        dw  N_A4, DUR(3),  N_RST, 1
        dw  N_B4, DUR(3),  N_RST, 1
        dw  N_AS4,DUR(2),  N_RST, 1
        dw  N_A4, DUR(3),  N_RST, 1
        dw  N_G4, DUR(3),  N_RST, 1
        dw  N_E5, DUR(3),  N_RST, 1
        dw  N_G5, DUR(3),  N_RST, 1
        dw  N_A5, DUR(4),  N_RST, 1
        dw  N_F5, DUR(2),  N_RST, 1
        dw  N_G5, DUR(2),  N_RST, DUR(2)
        dw  N_E5, DUR(3),  N_RST, 1
        dw  N_C5, DUR(2),  N_RST, 1
        dw  N_D5, DUR(2),  N_RST, 1
        dw  N_B4, DUR(4),  N_RST, DUR(4)

        dw  MUSIC_END_MARKER, 0

; ---- 8x8 ASCII Font Glyphs (' ' 32 .. 'Z' 90) ------------------------------
font_glyphs:
        db  000h,000h,000h,000h,000h,000h,000h,000h   ; 32 ' '
        db  020h,020h,020h,020h,020h,000h,020h,000h   ; 33 '!'
        db  000h,000h,000h,000h,000h,000h,000h,000h   ; 34 '"'
        db  050h,0F8h,050h,050h,0F8h,050h,000h,000h   ; 35 '#'
        db  020h,078h,0A0h,070h,028h,0F0h,020h,000h   ; 36 '$'
        db  0C8h,0C8h,010h,020h,040h,098h,098h,000h   ; 37 '%'
        db  040h,0A0h,0A0h,040h,0A8h,090h,068h,000h   ; 38 '&'
        db  020h,020h,040h,000h,000h,000h,000h,000h   ; 39 '''
        db  010h,020h,040h,040h,040h,020h,010h,000h   ; 40 '('
        db  040h,020h,010h,010h,010h,020h,040h,000h   ; 41 ')'
        db  020h,0A8h,070h,020h,070h,0A8h,020h,000h   ; 42 '*'
        db  000h,020h,020h,0F8h,020h,020h,000h,000h   ; 43 '+'
        db  000h,000h,000h,000h,000h,020h,040h,000h   ; 44 ','
        db  000h,000h,000h,0F8h,000h,000h,000h,000h   ; 45 '-'
        db  000h,000h,000h,000h,000h,060h,060h,000h   ; 46 '.'
        db  008h,010h,020h,040h,080h,000h,000h,000h   ; 47 '/'
        db  070h,088h,098h,0A8h,0C8h,088h,070h,000h   ; 48 '0'
        db  020h,060h,020h,020h,020h,020h,070h,000h   ; 49 '1'
        db  070h,088h,008h,010h,020h,040h,0F8h,000h   ; 50 '2'
        db  070h,088h,008h,030h,008h,088h,070h,000h   ; 51 '3'
        db  010h,030h,050h,090h,0F8h,010h,010h,000h   ; 52 '4'
        db  0F8h,080h,0F0h,008h,008h,088h,070h,000h   ; 53 '5'
        db  030h,040h,080h,0F0h,088h,088h,070h,000h   ; 54 '6'
        db  0F8h,008h,010h,020h,040h,040h,040h,000h   ; 55 '7'
        db  070h,088h,088h,070h,088h,088h,070h,000h   ; 56 '8'
        db  070h,088h,088h,078h,008h,010h,060h,000h   ; 57 '9'
        db  000h,060h,060h,000h,060h,060h,000h,000h   ; 58 ':'
        db  000h,060h,060h,000h,060h,020h,040h,000h   ; 59 ';'
        db  010h,020h,040h,080h,040h,020h,010h,000h   ; 60 '<'
        db  000h,000h,0F8h,000h,0F8h,000h,000h,000h   ; 61 '='
        db  040h,020h,010h,008h,010h,020h,040h,000h   ; 62 '>'
        db  070h,088h,008h,010h,020h,000h,020h,000h   ; 63 '?'
        db  070h,088h,0B8h,0A8h,0B8h,080h,070h,000h   ; 64 '@'
        db  070h,088h,088h,0F8h,088h,088h,088h,000h   ; 65 'A'
        db  0F0h,088h,088h,0F0h,088h,088h,0F0h,000h   ; 66 'B'
        db  070h,088h,080h,080h,080h,088h,070h,000h   ; 67 'C'
        db  0E0h,090h,088h,088h,088h,090h,0E0h,000h   ; 68 'D'
        db  0F8h,080h,080h,0F0h,080h,080h,0F8h,000h   ; 69 'E'
        db  0F8h,080h,080h,0F0h,080h,080h,080h,000h   ; 70 'F'
        db  070h,088h,080h,0B8h,088h,088h,078h,000h   ; 71 'G'
        db  088h,088h,088h,0F8h,088h,088h,088h,000h   ; 72 'H'
        db  070h,020h,020h,020h,020h,020h,070h,000h   ; 73 'I'
        db  038h,010h,010h,010h,090h,090h,060h,000h   ; 74 'J'
        db  088h,090h,0A0h,0C0h,0A0h,090h,088h,000h   ; 75 'K'
        db  080h,080h,080h,080h,080h,080h,0F8h,000h   ; 76 'L'
        db  088h,0D8h,0A8h,0A8h,088h,088h,088h,000h   ; 77 'M'
        db  088h,0C8h,0C8h,0A8h,098h,098h,088h,000h   ; 78 'N'
        db  070h,088h,088h,088h,088h,088h,070h,000h   ; 79 'O'
        db  0F0h,088h,088h,0F0h,080h,080h,080h,000h   ; 80 'P'
        db  070h,088h,088h,088h,0A8h,090h,068h,000h   ; 81 'Q'
        db  0F0h,088h,088h,0F0h,0A0h,090h,088h,000h   ; 82 'R'
        db  078h,080h,080h,070h,008h,008h,0F0h,000h   ; 83 'S'
        db  0F8h,020h,020h,020h,020h,020h,020h,000h   ; 84 'T'
        db  088h,088h,088h,088h,088h,088h,070h,000h   ; 85 'U'
        db  088h,088h,088h,088h,050h,050h,020h,000h   ; 86 'V'
        db  088h,088h,088h,0A8h,0A8h,0D8h,088h,000h   ; 87 'W'
        db  088h,088h,050h,020h,050h,088h,088h,000h   ; 88 'X'
        db  088h,088h,050h,020h,020h,020h,020h,000h   ; 89 'Y'
        db  0F8h,008h,010h,020h,040h,080h,0F8h,000h   ; 90 'Z'

; ============================================================================
;                       16x16 OPAQUE TILES & SPRITES
; ============================================================================
; Ground Top Tile (green grass cap + brick texture below)
tile_ground_top:
        db e,e,e,e,e,e,e,e,e,e,e,e,e,e,e,e
        db g,g,g,e,g,g,g,g,e,g,g,g,g,g,e,g
        db k,g,k,k,g,g,k,k,g,k,k,g,k,k,g,k
        db l,l,l,l,l,l,l,d,l,l,l,l,l,l,l,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db d,d,d,d,d,d,d,d,d,d,d,d,d,d,d,d
        db l,l,l,d,l,l,l,l,l,l,l,d,l,l,l,l
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db d,d,d,d,d,d,d,d,d,d,d,d,d,d,d,d

; Ground Sub-layer Brick Tile
tile_ground_brick:
        db l,l,l,l,l,l,l,d,l,l,l,l,l,l,l,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db o,o,o,o,o,o,o,d,o,o,o,o,o,o,o,d
        db d,d,d,d,d,d,d,d,d,d,d,d,d,d,d,d
        db l,l,l,d,l,l,l,l,l,l,l,d,l,l,l,l
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db o,o,o,d,o,o,o,o,o,o,o,d,o,o,o,o
        db d,d,d,d,d,d,d,d,d,d,d,d,d,d,d,d

; Classic Brick Wall & Bridge Tile (like Image 1)
tile_brick_wall:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db l,l,l,l,l,l,l,k,l,l,l,l,l,l,l,k
        db o,o,o,o,o,o,o,k,o,o,o,o,o,o,o,k
        db o,o,o,o,o,o,o,k,o,o,o,o,o,o,o,k
        db o,o,o,o,o,o,o,k,o,o,o,o,o,o,o,k
        db o,o,o,o,o,o,o,k,o,o,o,o,o,o,o,k
        db d,d,d,d,d,d,d,k,d,d,d,d,d,d,d,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db l,l,l,k,l,l,l,l,l,l,l,k,l,l,l,l
        db o,o,o,k,o,o,o,o,o,o,o,k,o,o,o,o
        db o,o,o,k,o,o,o,o,o,o,o,k,o,o,o,o
        db o,o,o,k,o,o,o,o,o,o,o,k,o,o,o,o
        db o,o,o,k,o,o,o,o,o,o,o,k,o,o,o,o
        db d,d,d,k,d,d,d,d,d,d,d,k,d,d,d,d
        db d,d,d,k,d,d,d,d,d,d,d,k,d,d,d,d
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

; Beveled Staircase / Ramp Brick Tile (like Image 2)
tile_ramp_brick:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db k,l,l,l,l,l,l,l,l,l,l,l,l,l,d,k
        db k,l,l,l,l,l,l,l,l,l,l,l,l,d,d,k
        db k,l,l,o,o,o,o,o,o,o,o,o,o,d,d,k
        db k,l,l,o,l,l,l,l,l,l,l,d,o,d,d,k
        db k,l,l,o,l,o,o,o,o,o,o,d,o,d,d,k
        db k,l,l,o,l,o,o,o,o,o,o,d,o,d,d,k
        db k,l,l,o,l,o,o,o,o,o,o,d,o,d,d,k
        db k,l,l,o,l,o,o,o,o,o,o,d,o,d,d,k
        db k,l,l,o,l,o,o,o,o,o,o,d,o,d,d,k
        db k,l,l,o,l,o,o,o,o,o,o,d,o,d,d,k
        db k,l,l,o,l,d,d,d,d,d,d,d,o,d,d,k
        db k,l,l,o,o,o,o,o,o,o,o,o,o,d,d,k
        db k,l,d,d,d,d,d,d,d,d,d,d,d,d,d,k
        db k,d,d,d,d,d,d,d,d,d,d,d,d,d,d,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

; Castle Stone Brick Tile
tile_castle:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db w,w,w,w,w,w,w,k,w,w,w,w,w,w,w,k
        db z,z,z,z,z,z,z,k,z,z,z,z,z,z,z,k
        db z,z,z,z,z,z,z,k,z,z,z,z,z,z,z,k
        db z,z,z,z,z,z,z,k,z,z,z,z,z,z,z,k
        db z,z,z,z,z,z,z,k,z,z,z,z,z,z,z,k
        db q,q,q,q,q,q,q,k,q,q,q,q,q,q,q,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db w,w,w,k,w,w,w,w,w,w,w,k,w,w,w,w
        db z,z,z,k,z,z,z,z,z,z,z,k,z,z,z,z
        db z,z,z,k,z,z,z,z,z,z,z,k,z,z,z,z
        db z,z,z,k,z,z,z,z,z,z,z,k,z,z,z,z
        db z,z,z,k,z,z,z,z,z,z,z,k,z,z,z,z
        db q,q,q,k,q,q,q,q,q,q,q,k,q,q,q,q
        db q,q,q,k,q,q,q,q,q,q,q,k,q,q,q,q
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

; Question & Used Blocks (opaque 16x16 with C_OUTLINE border)
spr_question:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db k,w,y,y,y,y,y,y,y,y,y,y,y,y,a,k
        db k,y,k,y,y,y,y,y,y,y,y,y,y,k,a,k
        db k,y,y,y,y,k,k,k,k,k,y,y,y,y,a,k
        db k,y,y,y,k,w,y,y,y,k,k,y,y,y,a,k
        db k,y,y,y,k,k,y,y,y,k,k,y,y,y,a,k
        db k,y,y,y,y,y,y,y,k,k,y,y,y,y,a,k
        db k,y,y,y,y,y,y,k,k,y,y,y,y,y,a,k
        db k,y,y,y,y,y,k,k,y,y,y,y,y,y,a,k
        db k,y,y,y,y,y,k,k,y,y,y,y,y,y,a,k
        db k,y,y,y,y,y,y,y,y,y,y,y,y,y,a,k
        db k,y,y,y,y,y,k,k,y,y,y,y,y,y,a,k
        db k,y,y,y,y,y,k,k,y,y,y,y,y,y,a,k
        db k,y,k,y,y,y,y,y,y,y,y,y,y,k,a,k
        db k,a,a,a,a,a,a,a,a,a,a,a,a,a,a,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

spr_used:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,k,z,z,z,z,z,z,z,z,z,z,k,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,k,z,z,z,z,z,z,z,z,z,z,k,q,k
        db k,q,q,q,q,q,q,q,q,q,q,q,q,q,q,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

; ---- Fluffy Clouds (Left, Middle, Right 16x16 pieces) ----------------------
spr_cloud_l:
        db _,_,_,_,_,_,_,_,_,_,_,k,k,k,k,k
        db _,_,_,_,_,_,_,_,_,k,k,w,w,w,w,w
        db _,_,_,_,_,_,_,_,k,w,w,w,w,w,w,w
        db _,_,_,_,_,_,_,k,w,w,w,w,w,w,w,w
        db _,_,_,_,_,k,k,w,w,w,w,w,w,w,w,w
        db _,_,_,k,k,w,w,w,w,w,w,w,w,w,w,w
        db _,_,k,w,w,w,w,w,w,w,w,w,w,w,w,w
        db _,k,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db k,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db k,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db k,c,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db k,c,c,c,w,w,w,w,w,w,w,w,w,w,w,w
        db _,k,c,c,c,c,w,w,w,c,c,c,w,w,w,c
        db _,_,k,k,c,c,c,c,c,c,c,c,c,c,c,c
        db _,_,_,_,k,k,k,k,k,k,k,k,k,k,k,k
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_cloud_m:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,w
        db c,c,w,w,w,c,c,c,w,w,w,c,c,c,w,w
        db c,c,c,c,c,c,c,c,c,c,c,c,c,c,c,c
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_cloud_r:
        db k,k,k,k,_,_,_,_,_,_,_,_,_,_,_,_
        db w,w,w,w,k,k,_,_,_,_,_,_,_,_,_,_
        db w,w,w,w,w,w,k,_,_,_,_,_,_,_,_,_
        db w,w,w,w,w,w,w,k,_,_,_,_,_,_,_,_
        db w,w,w,w,w,w,w,w,k,k,_,_,_,_,_,_
        db w,w,w,w,w,w,w,w,w,w,k,k,_,_,_,_
        db w,w,w,w,w,w,w,w,w,w,w,w,k,_,_,_
        db w,w,w,w,w,w,w,w,w,w,w,w,w,k,_,_
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,k,_
        db w,w,w,w,w,w,w,w,w,w,w,w,w,w,w,k
        db w,w,w,w,w,w,w,w,w,w,w,w,w,c,c,k
        db w,w,w,w,w,w,w,w,w,w,w,c,c,c,k,_
        db w,w,w,c,c,c,w,w,c,c,c,c,c,k,_,_
        db c,c,c,c,c,c,c,c,c,c,c,k,k,_,_,_
        db k,k,k,k,k,k,k,k,k,k,k,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

; ---- Green Bushes (Left, Middle, Right 16x16 pieces) -----------------------
spr_bush_l:
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,k,k
        db _,_,_,_,_,_,_,_,_,_,_,_,_,k,e,e
        db _,_,_,_,_,_,_,_,_,_,_,_,k,e,e,e
        db _,_,_,_,_,_,_,_,_,_,k,k,e,e,e,e
        db _,_,_,_,_,_,_,_,k,k,e,e,e,e,e,e
        db _,_,_,_,_,_,k,k,e,e,e,e,e,e,e,e
        db _,_,_,_,k,k,e,e,e,e,e,e,e,e,e,e
        db _,_,k,k,e,e,e,e,e,e,e,e,e,e,e,e
        db _,k,e,e,e,e,e,e,e,e,e,e,e,e,g,g
        db k,e,e,e,e,e,e,e,e,e,e,g,g,g,g,g
        db k,e,e,e,e,e,e,e,e,g,g,g,g,g,g,g
        db k,g,g,e,e,e,g,g,g,g,g,g,g,g,g,g
        db k,g,g,g,g,g,g,g,g,g,g,g,g,g,g,g
        db k,g,g,g,g,g,g,g,g,g,g,g,g,g,g,g
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

spr_bush_m:
        db _,_,_,_,_,_,k,k,k,k,_,_,_,_,_,_
        db k,k,k,_,k,k,e,e,e,e,k,k,_,k,k,k
        db e,e,e,k,e,e,e,e,e,e,e,e,k,e,e,e
        db e,e,e,e,e,e,e,e,e,e,e,e,e,e,e,e
        db e,e,e,e,e,e,e,e,e,e,e,e,e,e,e,e
        db e,e,e,e,e,e,e,e,e,e,e,e,e,e,e,e
        db e,e,e,e,e,e,e,e,e,e,e,e,e,e,e,e
        db e,e,e,e,e,e,e,e,e,e,e,e,e,e,e,e
        db e,e,e,e,e,e,e,e,e,e,e,e,e,e,e,e
        db g,g,e,e,e,e,e,e,e,e,e,e,e,e,g,g
        db g,g,g,g,e,e,e,e,e,e,e,e,g,g,g,g
        db g,g,g,g,g,g,g,g,g,g,g,g,g,g,g,g
        db g,g,g,g,g,g,g,g,g,g,g,g,g,g,g,g
        db g,g,g,g,g,g,g,g,g,g,g,g,g,g,g,g
        db g,g,g,g,g,g,g,g,g,g,g,g,g,g,g,g
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

spr_bush_r:
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db k,k,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db e,e,k,_,_,_,_,_,_,_,_,_,_,_,_,_
        db e,e,e,k,_,_,_,_,_,_,_,_,_,_,_,_
        db e,e,e,e,k,k,_,_,_,_,_,_,_,_,_,_
        db e,e,e,e,e,e,k,k,_,_,_,_,_,_,_,_
        db e,e,e,e,e,e,e,e,k,k,_,_,_,_,_,_
        db e,e,e,e,e,e,e,e,e,e,k,k,_,_,_,_
        db e,e,e,e,e,e,e,e,e,e,e,e,k,k,_,_
        db g,g,e,e,e,e,e,e,e,e,e,e,e,e,k,_
        db g,g,g,g,g,e,e,e,e,e,e,e,e,e,e,k
        db g,g,g,g,g,g,g,e,e,e,e,e,e,e,e,k
        db g,g,g,g,g,g,g,g,g,g,e,e,e,g,g,k
        db g,g,g,g,g,g,g,g,g,g,g,g,g,g,g,k
        db g,g,g,g,g,g,g,g,g,g,g,g,g,g,g,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

; ---- Animated Goombas (Type 0) & Fast Dark Creepers (Type 1) -------------
spr_goomba_1:
        db _,_,_,_,_,k,k,k,k,k,k,_,_,_,_,_
        db _,_,_,_,k,n,n,n,n,n,n,k,_,_,_,_
        db _,_,_,k,n,n,n,n,n,n,n,n,k,_,_,_
        db _,_,k,n,n,n,n,n,n,n,n,n,n,k,_,_
        db _,k,n,n,k,k,n,n,n,n,k,k,n,n,k,_
        db k,n,n,n,w,w,k,n,n,k,w,w,n,n,n,k
        db k,n,n,n,w,k,k,n,n,k,k,w,n,n,n,k
        db k,n,n,n,w,k,n,n,n,n,k,w,n,n,n,k
        db k,n,n,n,n,n,n,n,n,n,n,n,n,n,n,k
        db _,k,k,n,n,n,n,n,n,n,n,n,n,k,k,_
        db _,_,_,k,s,s,s,s,s,s,s,s,k,_,_,_
        db _,_,_,k,s,s,s,s,s,s,s,s,k,_,_,_
        db _,_,k,s,s,s,s,s,s,s,s,s,s,k,_,_
        db _,k,k,k,k,k,s,s,s,s,k,k,_,_,_,_
        db k,n,n,n,n,n,k,_,_,_,_,_,_,_,_,_
        db _,k,k,k,k,k,_,_,_,_,_,_,_,_,_,_

spr_goomba_2:
        db _,_,_,_,_,k,k,k,k,k,k,_,_,_,_,_
        db _,_,_,_,k,n,n,n,n,n,n,k,_,_,_,_
        db _,_,_,k,n,n,n,n,n,n,n,n,k,_,_,_
        db _,_,k,n,n,n,n,n,n,n,n,n,n,k,_,_
        db _,k,n,n,k,k,n,n,n,n,k,k,n,n,k,_
        db k,n,n,n,w,w,k,n,n,k,w,w,n,n,n,k
        db k,n,n,n,w,k,k,n,n,k,k,w,n,n,n,k
        db k,n,n,n,w,k,n,n,n,n,k,w,n,n,n,k
        db k,n,n,n,n,n,n,n,n,n,n,n,n,n,n,k
        db _,k,k,n,n,n,n,n,n,n,n,n,n,k,k,_
        db _,_,_,k,s,s,s,s,s,s,s,s,k,_,_,_
        db _,_,_,k,s,s,s,s,s,s,s,s,k,_,_,_
        db _,_,k,s,s,s,s,s,s,s,s,s,s,k,_,_
        db _,_,_,_,_,k,s,s,s,s,k,k,k,k,k,_
        db _,_,_,_,_,_,_,_,_,k,n,n,n,n,n,k
        db _,_,_,_,_,_,_,_,_,_,k,k,k,k,k,_

spr_creeper_1:
        db _,_,_,_,k,_,k,k,k,k,_,k,_,_,_,_
        db _,_,_,k,m,k,p,p,p,p,k,m,k,_,_,_
        db _,_,k,p,p,p,p,m,m,p,p,p,p,k,_,_
        db _,k,p,p,p,p,p,p,p,p,p,p,p,p,k,_
        db k,p,p,k,k,p,p,p,p,p,p,k,k,p,p,k
        db k,p,p,y,y,k,p,p,p,p,k,y,y,p,p,k
        db k,p,p,y,r,k,p,p,p,p,k,r,y,p,p,k
        db k,p,p,p,p,p,p,p,p,p,p,p,p,p,p,k
        db k,p,m,p,w,p,w,p,p,w,p,w,p,m,p,k
        db _,k,k,p,p,p,p,p,p,p,p,p,p,k,k,_
        db _,_,_,k,p,p,m,m,m,m,p,p,k,_,_,_
        db _,_,_,k,p,p,p,p,p,p,p,p,k,_,_,_
        db _,_,k,p,p,p,p,p,p,p,p,p,p,k,_,_
        db _,k,k,k,k,k,p,p,p,p,k,k,_,_,_,_
        db k,m,m,m,m,m,k,_,_,_,_,_,_,_,_,_
        db _,k,k,k,k,k,_,_,_,_,_,_,_,_,_,_

spr_creeper_2:
        db _,_,_,_,k,_,k,k,k,k,_,k,_,_,_,_
        db _,_,_,k,m,k,p,p,p,p,k,m,k,_,_,_
        db _,_,k,p,p,p,p,m,m,p,p,p,p,k,_,_
        db _,k,p,p,p,p,p,p,p,p,p,p,p,p,k,_
        db k,p,p,k,k,p,p,p,p,p,p,k,k,p,p,k
        db k,p,p,y,y,k,p,p,p,p,k,y,y,p,p,k
        db k,p,p,y,r,k,p,p,p,p,k,r,y,p,p,k
        db k,p,p,p,p,p,p,p,p,p,p,p,p,p,p,k
        db k,p,m,p,w,p,w,p,p,w,p,w,p,m,p,k
        db _,k,k,p,p,p,p,p,p,p,p,p,p,k,k,_
        db _,_,_,k,p,p,m,m,m,m,p,p,k,_,_,_
        db _,_,_,k,p,p,p,p,p,p,p,p,k,_,_,_
        db _,_,k,p,p,p,p,p,p,p,p,p,p,k,_,_
        db _,_,_,_,_,k,p,p,p,p,k,k,k,k,k,_
        db _,_,_,_,_,_,_,_,_,k,m,m,m,m,m,k
        db _,_,_,_,_,_,_,_,_,_,k,k,k,k,k,_

; ---- Heart, Mushroom & Coin Sprites ----------------------------------------
spr_heart:
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,k,k,k,_,_,_,k,k,k,_,_,_,_
        db _,_,k,r,w,r,k,_,k,r,r,r,k,_,_,_
        db _,k,r,w,r,r,r,k,r,r,r,r,r,k,_,_
        db _,k,r,r,r,r,r,r,r,r,r,r,r,k,_,_
        db _,k,r,r,r,r,r,r,r,r,r,r,r,k,_,_
        db _,_,k,r,r,r,r,r,r,r,r,r,k,_,_,_
        db _,_,_,k,r,r,r,r,r,r,r,k,_,_,_,_
        db _,_,_,_,k,r,r,r,r,r,k,_,_,_,_,_
        db _,_,_,_,_,k,r,r,r,k,_,_,_,_,_,_
        db _,_,_,_,_,_,k,r,k,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,k,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_mushroom:
        db _,_,_,_,_,k,k,k,k,k,k,_,_,_,_,_
        db _,_,_,k,k,r,r,r,r,r,r,k,k,_,_,_
        db _,_,k,r,r,w,w,r,r,w,w,r,r,k,_,_
        db _,k,r,r,w,w,w,w,r,w,w,w,r,r,k,_
        db _,k,r,r,w,w,w,w,r,r,w,r,r,r,k,_
        db k,r,r,r,r,w,w,r,r,r,r,r,r,w,r,k
        db k,r,r,r,r,r,r,r,r,r,r,r,w,w,r,k
        db k,r,r,r,r,r,r,r,r,r,r,r,r,r,r,k
        db _,k,k,k,k,k,k,k,k,k,k,k,k,k,k,_
        db _,_,_,k,s,s,s,s,s,s,s,s,k,_,_,_
        db _,_,_,k,s,s,k,s,s,k,s,s,k,_,_,_
        db _,_,_,k,s,s,k,s,s,k,s,s,k,_,_,_
        db _,_,_,k,s,s,s,s,s,s,s,s,k,_,_,_
        db _,_,_,k,s,s,s,s,s,s,s,s,k,_,_,_
        db _,_,_,_,k,s,s,s,s,s,s,k,_,_,_,_
        db _,_,_,_,_,k,k,k,k,k,k,_,_,_,_,_

spr_coin:
        db _,_,_,_,_,_,k,k,k,k,_,_,_,_,_,_
        db _,_,_,_,_,k,y,w,w,y,k,_,_,_,_,_
        db _,_,_,_,k,y,w,y,y,y,a,k,_,_,_,_
        db _,_,_,k,y,w,y,a,a,y,y,a,k,_,_,_
        db _,_,_,k,y,w,y,a,y,y,y,a,k,_,_,_
        db _,_,_,k,y,w,y,a,y,y,y,a,k,_,_,_
        db _,_,_,k,y,w,y,a,y,y,y,a,k,_,_,_
        db _,_,_,k,y,w,y,a,y,y,y,a,k,_,_,_
        db _,_,_,k,y,w,y,a,y,y,y,a,k,_,_,_
        db _,_,_,k,y,w,y,a,y,y,y,a,k,_,_,_
        db _,_,_,k,y,y,y,a,a,y,y,a,k,_,_,_
        db _,_,_,_,k,y,y,y,y,y,a,k,_,_,_,_
        db _,_,_,_,_,k,a,y,y,a,k,_,_,_,_,_
        db _,_,_,_,_,_,k,k,k,k,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

; ---- Mario Sprites (Small 16x16 & Super 16x32) ----------------------------
sprite_table:
        dw  spr_small_stand, spr_small_run, spr_small_jump
        dw  spr_super_stand, spr_super_run, spr_super_jump

spr_small_stand:
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,_,b,b,b,_,_,b,b,b,_,_,_,_,_
        db  _,_,n,n,n,_,_,_,_,n,n,n,_,_,_,_
        db  _,n,n,n,n,_,_,_,_,n,n,n,n,_,_,_

spr_small_run:
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,b,b,b,b,_,_,b,b,b,_,_,_,_,_
        db  _,n,n,n,n,_,_,_,_,b,b,b,_,_,_,_
        db  _,n,n,n,_,_,_,_,_,n,n,n,n,_,_,_

spr_small_jump:
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,b,b,b,_,_,_,_,b,b,b,_,_,_,_
        db  _,n,n,n,n,_,_,_,_,_,b,b,n,n,_,_
        db  _,n,n,n,_,_,_,_,_,_,n,n,n,n,_,_

spr_super_stand:
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,_,b,b,b,_,_,b,b,b,_,_,_,_,_
        db  _,_,_,b,b,b,_,_,b,b,b,_,_,_,_,_
        db  _,_,n,n,n,_,_,_,_,n,n,n,_,_,_,_
        db  _,_,n,n,n,_,_,_,_,n,n,n,_,_,_,_
        db  _,n,n,n,n,_,_,_,_,n,n,n,n,_,_,_
        db  _,n,n,n,n,_,_,_,_,n,n,n,n,_,_,_

spr_super_run:
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,b,b,b,b,_,_,b,b,b,_,_,_,_,_
        db  _,_,b,b,b,b,_,_,b,b,b,_,_,_,_,_
        db  _,n,n,n,n,_,_,_,_,b,b,b,_,_,_,_
        db  _,n,n,n,n,_,_,_,_,b,b,b,_,_,_,_
        db  _,n,n,n,_,_,_,_,_,n,n,n,n,_,_,_
        db  _,n,n,n,_,_,_,_,_,n,n,n,n,_,_,_

spr_super_jump:
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,_,r,r,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,r,r,r,r,r,r,r,r,r,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,_,n,n,n,s,s,n,s,_,_,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,s,s,s,n,s,s,s,_,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,s,n,n,s,s,s,n,s,s,s,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,n,n,s,s,s,s,n,n,n,n,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,_,s,s,s,s,s,s,s,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,_,r,r,b,r,r,r,_,_,_,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,_,r,r,r,b,r,r,b,r,r,r,_,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,r,r,r,r,b,b,b,b,r,r,r,r,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,r,b,y,b,b,y,b,r,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,s,s,s,b,b,b,b,b,b,s,s,s,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,s,b,b,b,b,b,b,b,b,s,_,_,_,_
        db  _,_,b,b,b,_,_,_,_,b,b,b,_,_,_,_
        db  _,_,b,b,b,_,_,_,_,b,b,b,_,_,_,_
        db  _,n,n,n,n,_,_,_,_,_,b,b,n,n,_,_
        db  _,n,n,n,n,_,_,_,_,_,b,b,n,n,_,_
        db  _,n,n,n,_,_,_,_,_,_,n,n,n,n,_,_
        db  _,n,n,n,_,_,_,_,_,_,n,n,n,n,_,_

; ============================================================================
;                       32-PAGE LEVEL GEOMETRY DATA
; ============================================================================
demo_ground_row:
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,0,0,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,0,0,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,0,0,0,1,1,1,1,1,1,0,0,0,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,0,0,0,0,0,0,0,0,0,0,0,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,0,0,0,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,0,0,0,1,1,1,1,1,1,0,0,0,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,0,0,0,0,0,0,0,0,0,0,0,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,0,0,0,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
        db  1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1

pipe_x:
        dw  304,528,848,1312,1936,2048,2736,3552,3728,4720,5152,5248,5344,6208,6960,7248
        dw  8032,8272,9008,9104,9200
pipe_y:
        dw  128,112,112,112,128,96,112,112,96,112,128,112,96,112,112,112
        dw  96,112,112,112,96
pipe_height:
        dw  32,48,48,48,32,64,48,48,64,48,32,48,64,48,48,48
        dw  64,48,48,48,64

wall_x:
        dw  384,432,1120,1424,1632,2256,2288,2592,3232,3344,3648,3984,4272,4528,4624,4896
        dw  4976,5600,5792,6512,6768,6832,7104,7488,8128,8176,8400,8464,8528,8672,8736,8800
        dw  9424,9792
wall_y:
        dw  96,96,96,112,104,128,96,128,112,80,112,112,80,128,112,112
        dw  96,112,96,112,112,80,112,128,112,96,112,96,112,128,112,96
        dw  112,112
wall_w_tiles:
        db  2,2,4,1,3,2,2,2,5,4,1,4,3,1,1,3,4,2,8,1
        db  2,5,5,2,1,4,3,3,2,1,1,1,6,1
wall_h_tiles:
        db  1,1,1,3,1,2,4,2,1,1,3,1,1,2,3,1,1,3,1,3
        db  3,1,1,2,3,1,1,1,1,2,3,4,1,3

ramp_x:
        dw  752,960,1728,1792,2896,2992,4192,4320,5456,6288,6400,7712,7824,9600,9664,9936
ramp_y:
        dw  160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160
ramp_steps:
        db  3,3,4,4,3,3,5,5,4,4,4,4,4,4,4,5
ramp_dir:
        db  1,0,1,0,1,0,1,0,1,1,0,1,0,1,0,1

question_start_x:
        dw  176,416,1184,1488,1992,2368,2656,3280,3600,4000,4416,4576,4992,5664,5856,6352
        dw  6576,6928,7136,7792,8208,8864,9056,9456,9856
question_start_y:
        dw  96,96,96,96,80,96,80,64,96,64,96,80,48,64,48,64
        dw  80,96,64,64,48,96,80,64,80
question_start_content:
        db  0,1,0,1,0,1,0,1,0,0,1,0,1,0,1,0,0,1,0,1
        db  0,1,0,0,1

enemy_start_x:
        dw  236,464,896,1130,1360,1520,1872,2100,2180,2384,2640,2800,3064,3136,3240,3340
        dw  3440,3680,3784,3860,4000,4128,4432,4560,4660,4776,4820,5072,5200,5296,5396,5664
        dw  5712,5800,5900,6000,6096,6250,6472,6550,6680,6816,6900,7000,7060,7160,7296,7120
        dw  7376,7532,7628,7904,7956,7784,8076,8160,8228,8340,8576,8700,8764,8836,8910,8972
        dw  9052,9148,9240,9300,9404,9496,9560,9448,9740,9820,9880
enemy_start_y:
        dw  160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160
        dw  160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160
        dw  160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,112
        dw  160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160
        dw  160,160,160,160,160,160,160,112,160,160,160
enemy_start_left:
        dw  208,432,888,1104,1352,1456,1864,2088,2160,2328,2630,2776,3048,3116,3216,3320
        dw  3416,3668,3768,3848,3976,4120,4408,4548,4644,4756,4804,5060,5188,5284,5380,5636
        dw  5636,5776,5880,5980,6084,6244,6468,6532,6676,6804,6880,6996,7048,7136,7284,7104
        dw  7364,7524,7620,7892,7944,7776,8068,8148,8216,8324,8564,8692,8756,8820,8896,8960
        dw  9044,9140,9236,9284,9396,9476,9548,9424,9732,9812,9868
enemy_start_right:
        dw  280,504,944,1248,1400,1584,1904,2156,2224,2432,2716,2864,3112,3184,3312,3400
        dw  3504,3708,3824,3904,4048,4152,4464,4608,4704,4792,4864,5112,5232,5328,5432,5744
        dw  5744,5880,5976,6064,6128,6272,6496,6608,6712,6880,6944,7036,7136,7232,7352,7168
        dw  7408,7552,7672,7944,7992,7808,8112,8216,8256,8368,8632,8720,8784,8896,8952,8992
        dw  9088,9184,9272,9328,9476,9548,9584,9504,9776,9868,9912
enemy_start_type:
        db  0,0,0,0,0,0,0,0,0,0,1,0,0,1,0,0,1,1,1,0
        db  1,0,1,0,1,0,1,1,0,1,1,1,0,0,1,1,0,1,1,1
        db  0,1,0,1,1,1,0,0,1,1,1,1,1,0,1,1,0,1,1,1
        db  1,1,0,0,1,1,1,1,1,1,1,1,1,1,1

wcoin_x:
        dw  96,112,128,384,400,416,432,448,576,592,608,664,680,696,1048,1064
        dw  1080,1120,1136,1152,1168,1424,1632,1648,1664,1768,1784,1800,1984,2000,2016,2288
        dw  2304,2464,2480,2496,2784,2800,2816,2832,2928,2944,2960,2976,2992,3344,3360,3376
        dw  3392,3728,3744,3984,4000,4016,4032,4272,4288,4304,4896,4912,4928,4976,4992,5008
        dw  5024,5152,5168,5248,5264,5344,5360,5536,5552,5568,5792,5808,5824,5840,5872,5888
        dw  5904,6080,6096,6112,6624,6640,6656,6832,6848,6864,6880,6896,7104,7120,7136,7152
        dw  7168,7488,7504,7776,7792,7808,8176,8192,8208,8224,8400,8416,8432,8464,8480,8496
        dw  8528,8544,8800,9200,9216,9424,9440,9456,9472,9488,9504,9640,9656,9672,9936,9952
        dw  9968,9984,10000
wcoin_y:
        dw  144,144,144,72,72,72,72,72,144,144,144,120,112,120,120,112
        dw  120,72,72,72,72,88,80,80,80,76,64,76,144,144,144,72
        dw  72,116,108,116,144,144,144,144,96,88,80,88,96,56,56,56
        dw  56,72,72,88,88,88,88,56,56,56,88,88,88,72,72,72
        dw  72,104,104,88,88,72,72,96,88,96,72,72,72,72,72,72
        dw  72,144,144,144,112,104,112,56,56,56,56,56,88,88,88,88
        dw  88,104,104,144,144,144,72,72,72,72,88,88,88,72,72,72
        dw  88,88,72,72,72,88,88,88,88,88,88,72,64,72,128,112
        dw  96,80,64
