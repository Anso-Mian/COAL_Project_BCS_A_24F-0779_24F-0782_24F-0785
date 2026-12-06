; ============================================================================
;  SUPER MARIO ENGINE  -  EL2003 COAL Semester Project (16-bit NASM, DOS)
;  Mode 13h graphics (320x200x256), custom INT 09h keyboard & INT 08h 30 Hz
;  timer handlers, off-screen frame buffer, 8.8 fixed-point physics, 32-page
;  scrolling camera (10,240 px), moving parallax clouds, hills & bushes,
;  brick-textured ground, indestructible walls & ramps, breakable bricks,
;  green pipes, question blocks, mushrooms, coins, Goombas, Dark Creepers,
;  Koopa Troopas & sliding shells, 7-tile height-scored flagpole & castle,
;  PC speaker SFX + Mario theme, 32-bit score, and state-machine screens.
;
;  Build :  nasm -f bin mario.asm -o MARIO.COM
;  Run   :  DOSBox -> MARIO.COM
;
;  CONTROLS
;      Left / Right arrow ... walk            Left Shift ... run (hold)
;      Up / Down arrow ...... menu highlight  Enter ........ select / continue
;      Space ................ jump (hold = higher, tap = small hop)
;      P .................... pause / resume  Esc .......... title / exit DOS
;      S / H / T / C ........ debug keys (Small/Super, Hurt, Time=5, Coins=99)
; ============================================================================

BITS 16
CPU 186
ORG 100h

; ----------------------------------------------------------------------------
;  CONSTANTS
; ----------------------------------------------------------------------------
SCREEN_W            EQU 320
SCREEN_H            EQU 200
SKY_BAND_H          EQU 48
PLAYFIELD_H         EQU 192
TILE_SIZE           EQU 16
VIDEO_SEG           EQU 0A000h
FB_PARAGRAPHS       EQU 0FA0h   ; 64000 / 16
FB_WORDS            EQU 32000

START_LIVES         EQU 3
MAX_LIVES           EQU 99
CONTENT_COIN        EQU 0
CONTENT_MUSHROOM    EQU 1

; --- 32-page level geometry (32 * 320 = 10240 px = 640 cols) ----------------
PAGES_TOTAL         EQU 32
LEVEL_COLS          EQU 640
LEVEL_WIDTH_PX      EQU LEVEL_COLS*TILE_SIZE    ; 10240
CAMERA_MAX          EQU LEVEL_WIDTH_PX-SCREEN_W ; 9920
CAMERA_FOLLOW_X     EQU 160
MARIO_MAX_X         EQU LEVEL_WIDTH_PX-TILE_SIZE ; 10224
GROUND_TOP          EQU 160
START_X             EQU 32
PIT_Y               EQU 192

PIPE_COUNT          EQU 21
PIPE_WIDTH          EQU 32
PIPE_TOP_WIDTH      EQU 40
PIPE_TOP_HEIGHT     EQU 8

WALL_COUNT          EQU 34
RAMP_COUNT          EQU 16
BRICK_COUNT         EQU 30
QUESTION_COUNT      EQU 25
ENEMY_COUNT         EQU 75
WCOIN_COUNT         EQU 131
MUSHROOM_MAX        EQU 4
MAX_ACTIVE_ENEMIES  EQU 8

; Flag pole occupies rows 2..8 (y=32..143, 7 tiles) + base block at row 9 (144..159)
FLAG_X              EQU 10048
FLAG_Y              EQU 32
FLAG_BASE_Y         EQU 144
CASTLE_X            EQU 10112
CASTLE_Y            EQU 96

START_TIME          EQU 300
COIN_SCORE          EQU 200
BRICK_SCORE         EQU 50
MUSH_SCORE          EQU 1000
SHELL_KICK_SCORE    EQU 400
SHELL_KILL_SCORE    EQU 500
MAX_SCORE_HI        EQU 000Fh   ; 999,999 = 000F423Fh
MAX_SCORE_LO        EQU 423Fh

; --- game states (jump table indices) ---------------------------------------
STATE_TITLE         EQU 0
STATE_PLAYING       EQU 1
STATE_PAUSED        EQU 2
STATE_DYING         EQU 3
STATE_LIFE_LOST     EQU 4
STATE_WIN_SEQUENCE  EQU 5
STATE_LEVEL_COMPLETE EQU 6
STATE_GAME_OVER     EQU 7
STATE_EXIT          EQU 8

; --- enemy types & states ---------------------------------------------------
ETYPE_GOOMBA        EQU 0
ETYPE_CREEPER       EQU 1
ETYPE_KOOPA         EQU 2

ESTATE_DEAD         EQU 0
ESTATE_WALK         EQU 1
ESTATE_FLAT         EQU 2
ESTATE_SHELL_IDLE   EQU 3
ESTATE_SHELL_SLIDE  EQU 4

; --- scan codes -------------------------------------------------------------
SC_ESC              EQU 01h
SC_T                EQU 14h
SC_P                EQU 19h
SC_ENTER            EQU 1Ch
SC_S                EQU 1Fh
SC_H                EQU 23h
SC_LSHIFT           EQU 2Ah
SC_C                EQU 2Eh
SC_SPACE            EQU 39h
SC_UP               EQU 48h
SC_LEFT             EQU 4Bh
SC_RIGHT            EQU 4Dh
SC_DOWN             EQU 50h

; --- snappy 8.8 fixed-point physics (30 fps) --------------------------------
WALK_ACCEL          EQU 0030h
FRICTION            EQU 0018h
BRAKE_DECEL         EQU 0060h
MAX_WALK_SPEED      EQU 0200h
MAX_RUN_SPEED       EQU 0320h
GRAVITY             EQU 0080h
JUMP_START_SPEED    EQU 0F7C0h  ; -8.25 px/f
JUMP_CUTOFF_SPEED   EQU 0FD00h  ; -3.0 px/f
MAX_FALL_SPEED      EQU 0600h   ;  6.0 px/f
STOMP_BOUNCE_SPEED  EQU 0F900h  ; -7.0 px/f
DEATH_HOP_SPEED     EQU 0F900h  ; -7.0 px/f (~48 px upward hop)

; --- timing & music ---------------------------------------------------------
PIT_DIVISOR         EQU 39773   ; 30.0 Hz
INVULN_FRAMES       EQU 60      ; 2 s
ANIM_FRAMES_SHIFT   EQU 2
%define DUR(n)  (((n)*30+9)/18)
MUSIC_END_MARKER    EQU 0FFFFh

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

; --- sprite flags, poses & facing -------------------------------------------
SPR_MIRROR          EQU 1
SPR_HIDE            EQU 2
SPR_TALL            EQU 4
POSE_STAND          EQU 0
POSE_RUN            EQU 1
POSE_JUMP           EQU 2
FACING_RIGHT        EQU 0
FACING_LEFT         EQU 1

; --- 26-color VGA palette ---------------------------------------------------
C_BLACK             EQU 0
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
C_OUTLINE           EQU 11
C_CLOUD_SHADE       EQU 12
C_DGREEN            EQU 13
C_HILL_DOT          EQU 14
C_BRICK_LT          EQU 15
C_BRICK_DK          EQU 16
C_GOLD_DK           EQU 17
C_DARK_BG           EQU 18
C_CRIMSON           EQU 19
C_PURPLE            EQU 20
C_MAGENTA           EQU 21
C_CYAN              EQU 22
C_SKY_TOP           EQU 23
C_GRAY              EQU 24
C_DGRAY             EQU 25
PALETTE_COUNT       EQU 26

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
;  PROGRAM ENTRY & STATE MACHINE DISPATCHER
; ============================================================================
; Name    : start
; Purpose : Initialize frame buffer, interrupts, VGA Mode 13h, and run main loop.
; Inputs  : None (DOS .COM entry at 100h)
; Outputs : Exits cleanly to DOS via exit_game
; Changes : All registers during initialization
start:
        cld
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
        mov     byte [game_state],STATE_TITLE
        mov     byte [menu_sel],0
        mov     ax,[tick_count]
        mov     [last_tick],ax

; Name    : main_loop
; Purpose : Wait for 30 Hz timer tick and jump to current state handler.
; Inputs  : game_state, tick_count
; Outputs : None
; Changes : AX, BX
main_loop:
.wait_for_tick:
        hlt
        mov     ax,[tick_count]
        cmp     ax,[last_tick]
        je      .wait_for_tick
        mov     [last_tick],ax

        mov     bl,[game_state]
        xor     bh,bh
        cmp     bl,STATE_EXIT
        jbe     .valid_state
        mov     bl,STATE_TITLE
.valid_state:
        shl     bx,1
        jmp     [state_table+bx]

; ----------------------------------------------------------------------------
; Name    : exit_game
; Purpose : Restore timer, PC speaker, keyboard vector, text mode, and exit.
; Inputs  : old_timer, old_kb_off, old_kb_seg
; Outputs : Returns to DOS with exit code 0
; Changes : AX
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
;                       STATE HANDLERS (JUMP TABLE)
; ============================================================================

; Name    : StateTitle
; Purpose : Render title menu; Up/Down selects START/EXIT; Enter/Esc acts.
; Inputs  : key_state, menu_sel
; Outputs : Updates game_state, menu_sel
; Changes : AX, BX, DX
StateTitle:
        mov     byte [music_enabled],0
        mov     byte [sfx_active],0
        call    StopSpeaker
        mov     word [camera_x],0

        push    word SC_ESC
        push    word esc_latch
        call    KeyPressedOnce
        test    al,al
        jz      .chk_up
        mov     byte [game_state],STATE_EXIT
        jmp     near main_loop

.chk_up:
        push    word SC_UP
        push    word up_latch
        call    KeyPressedOnce
        test    al,al
        jz      .chk_down
        mov     byte [menu_sel],0
.chk_down:
        push    word SC_DOWN
        push    word down_latch
        call    KeyPressedOnce
        test    al,al
        jz      .chk_enter
        mov     byte [menu_sel],1
.chk_enter:
        push    word SC_ENTER
        push    word enter_latch
        call    KeyPressedOnce
        test    al,al
        jz      .draw
        cmp     byte [menu_sel],0
        je      .start_game
        mov     byte [game_state],STATE_EXIT
        jmp     near main_loop
.start_game:
        call    RestartGame
        mov     word [note_index],0
        mov     word [note_timer],0
        mov     byte [music_enabled],1
        mov     byte [game_state],STATE_PLAYING
        jmp     near main_loop

.draw:
        call    DrawTitleFrame
        call    PresentFrame
        jmp     near main_loop

; Name    : StatePlaying
; Purpose : Run one frame of gameplay, physics, collisions, enemies, and draw.
; Inputs  : key_state, hero/world state
; Outputs : Updates world state and game_state
; Changes : AX, SI
StatePlaying:
        push    word SC_ESC
        push    word esc_latch
        call    KeyPressedOnce
        test    al,al
        jz      .chk_pause
        mov     byte [music_enabled],0
        call    StopSpeaker
        mov     byte [game_state],STATE_TITLE
        jmp     near main_loop

.chk_pause:
        push    word SC_P
        push    word p_latch
        call    KeyPressedOnce
        test    al,al
        jz      .chk_debug
        mov     byte [paused],1
        call    StopSpeaker
        mov     byte [game_state],STATE_PAUSED
        jmp     near main_loop

.chk_debug:
        ; Debug S: toggle Small <-> Super Mario
        push    word SC_S
        push    word s_latch
        call    KeyPressedOnce
        test    al,al
        jz      .dbg_h
        xor     byte [form],1
        mov     al,[form]
        inc     al
        mov     [hp],al
.dbg_h:
        ; Debug H: hurt Mario
        push    word SC_H
        push    word h_latch
        call    KeyPressedOnce
        test    al,al
        jz      .dbg_t
        call    PlayerHurt
.dbg_t:
        ; Debug T: set clock to 5 seconds
        push    word SC_T
        push    word t_latch
        call    KeyPressedOnce
        test    al,al
        jz      .dbg_c
        mov     word [time_left],5
.dbg_c:
        ; Debug C: set coins counter to 99
        push    word SC_C
        push    word c_latch
        call    KeyPressedOnce
        test    al,al
        jz      .run_frame
        mov     word [coin_count],99

.run_frame:
        call    PlayerApplyGravity
        call    PlayerHandleInput
        call    PlayerMoveX
        call    PipeCollisionSide
        call    WallCollisionSide
        call    RampCollisionSide
        call    BrickCollisionSide
        call    QuestionCollisionSide

        call    CheckFlag
        cmp     byte [game_state],STATE_PLAYING
        je      .cont_y
        jmp     near .render_only
.cont_y:
        call    PlayerMoveY
        cmp     byte [game_state],STATE_PLAYING
        je      .cont_col
        jmp     near .render_only
.cont_col:
        call    PipeCollisionVert
        call    WallCollisionVert
        call    RampCollisionVert
        call    BrickCollisionVert
        call    QuestionCollisionVert

        call    CoinUpdate
        call    WorldCoinUpdate
        call    MushroomUpdate
        call    UpdateLevelTime
        cmp     byte [game_state],STATE_PLAYING
        je      .cont_en
        jmp     near .render_only
.cont_en:
        call    EnemyUpdate
        cmp     byte [game_state],STATE_PLAYING
        je      .cont_cam
        jmp     near .render_only
.cont_cam:
        call    CameraUpdate
        call    PlayerUpdateTimers

.render_only:
        call    DrawWorldFrame
        call    PresentFrame
        jmp     near main_loop

; Name    : StatePaused
; Purpose : Keep world visible with PAUSED banner; P resumes, Esc returns to Title.
; Inputs  : key_state
; Outputs : Updates game_state, paused
; Changes : AL
StatePaused:
        push    word SC_ESC
        push    word esc_latch
        call    KeyPressedOnce
        test    al,al
        jz      .chk_p
        mov     byte [paused],0
        mov     byte [music_enabled],0
        call    StopSpeaker
        mov     byte [game_state],STATE_TITLE
        jmp     near main_loop
.chk_p:
        push    word SC_P
        push    word p_latch
        call    KeyPressedOnce
        test    al,al
        jz      .draw
        mov     byte [paused],0
        mov     byte [game_state],STATE_PLAYING
        jmp     near main_loop
.draw:
        call    DrawWorldFrame
        call    DrawPauseBanner
        call    PresentFrame
        jmp     near main_loop

; Name    : StateDying
; Purpose : Play ~1.5 s death hop/fall animation with frozen world, then transition.
; Inputs  : death_timer, lives
; Outputs : Updates y_int, vel_y, lives, game_state
; Changes : AX
StateDying:
        call    PlayerApplyGravity
        mov     ax,[vel_y]
        add     [y_frac],al
        mov     al,ah
        cbw
        adc     [y_int],ax

        call    DrawWorldFrame
        call    PresentFrame

        dec     byte [death_timer]
        jnz     .stay
        dec     byte [lives]
        jz      .no_lives
        mov     byte [life_timer],60
        mov     byte [game_state],STATE_LIFE_LOST
        jmp     near main_loop
.no_lives:
        mov     byte [game_state],STATE_GAME_OVER
.stay:
        jmp     near main_loop

; Name    : StateLifeLost
; Purpose : Show Life-Lost screen for ~2 s (or Enter), then respawn level.
; Inputs  : life_timer, lives
; Outputs : Calls RespawnLevel and sets STATE_PLAYING
; Changes : AL
StateLifeLost:
        call    DrawLifeLostFrame
        call    PresentFrame

        push    word SC_ENTER
        push    word enter_latch
        call    KeyPressedOnce
        test    al,al
        jnz     .respawn

        dec     byte [life_timer]
        jnz     .stay
.respawn:
        call    RespawnLevel
        mov     word [note_index],0
        mov     word [note_timer],0
        mov     byte [music_enabled],1
        mov     byte [game_state],STATE_PLAYING
.stay:
        jmp     near main_loop

; Name    : StateWinSequence
; Purpose : Slide Mario down flag pole (~1 s), walk to castle (~1 s), then finish.
; Inputs  : win_timer, y_int, x_int
; Outputs : Updates x_int, y_int, game_state
; Changes : AX, BX
StateWinSequence:
        cmp     byte [win_timer],30
        jbe     .walk_phase
        ; Phase 1: slide down pole to FLAG_BASE_Y
        cmp     word [y_int],FLAG_BASE_Y
        jae     .tick
        add     word [y_int],3
        cmp     word [y_int],FLAG_BASE_Y
        jbe     .tick
        mov     word [y_int],FLAG_BASE_Y
        jmp     .tick
.walk_phase:
        mov     word [y_int],GROUND_TOP
        mov     byte [on_ground],1
        mov     byte [facing],FACING_RIGHT
        inc     byte [anim_counter]
        mov     al,[anim_counter]
        shr     al,2
        and     al,1
        mov     [run_frame],al
        cmp     word [x_int],CASTLE_X+24
        jae     .tick
        add     word [x_int],2
.tick:
        call    CameraUpdate
        call    DrawWorldFrame
        call    PresentFrame
        dec     byte [win_timer]
        jnz     .stay

        ; Add time bonus = time_left * 50 via AddScore
        mov     ax,[score_lo]
        mov     [base_score_lo],ax
        mov     ax,[score_hi]
        mov     [base_score_hi],ax
        mov     ax,[time_left]
        mov     bx,50
        mul     bx
        mov     [time_bonus],ax
        push    ax
        call    AddScore
        mov     byte [game_state],STATE_LEVEL_COMPLETE
.stay:
        jmp     near main_loop

; Name    : StateLevelComplete
; Purpose : Show Level Complete screen with time bonus; Enter/Esc returns to Title.
; Inputs  : key_state, score_lo/hi, coin_count, time_left
; Outputs : Sets game_state = STATE_TITLE
; Changes : AL
StateLevelComplete:
        call    DrawLevelCompleteFrame
        call    PresentFrame
        push    word SC_ENTER
        push    word enter_latch
        call    KeyPressedOnce
        test    al,al
        jnz     .to_title
        push    word SC_ESC
        push    word esc_latch
        call    KeyPressedOnce
        test    al,al
        jz      .stay
.to_title:
        mov     byte [game_state],STATE_TITLE
.stay:
        jmp     near main_loop

; Name    : StateGameOver
; Purpose : Show Game Over screen with final score; Enter/Esc returns to Title.
; Inputs  : key_state, score_lo/hi, coin_count
; Outputs : Sets game_state = STATE_TITLE
; Changes : AL
StateGameOver:
        call    DrawGameOverFrame
        call    PresentFrame
        push    word SC_ENTER
        push    word enter_latch
        call    KeyPressedOnce
        test    al,al
        jnz     .to_title
        push    word SC_ESC
        push    word esc_latch
        call    KeyPressedOnce
        test    al,al
        jz      .stay
.to_title:
        mov     byte [game_state],STATE_TITLE
.stay:
        jmp     near main_loop

; Name    : StateExit
; Purpose : Jump to clean DOS exit.
; Inputs  : None
; Outputs : None
; Changes : None
StateExit:
        jmp     near exit_game

; Name    : DrawWorldFrame
; Purpose : Draw sky, clouds, hills/bushes, ground, castle, obstacles, entities, HUD.
; Inputs  : All world/entity/player variables
; Outputs : Updates off-screen frame buffer
; Changes : None
DrawWorldFrame:
        call    ClearFrame
        call    DrawClouds
        call    DrawScenery
        call    DrawGround
        call    DrawGoalCastle
        call    PipeDraw
        call    WallDraw
        call    RampDraw
        call    BrickDraw
        call    QuestionBlockDraw
        call    CoinDraw
        call    WorldCoinDraw
        call    MushroomDraw
        call    EnemyDraw
        call    DrawPlayer
        call    DrawHUD
        ret

; ============================================================================
;                       KEYBOARD HANDLER (INT 09h)
; ============================================================================

; Name    : KeyboardISR
; Purpose : Hardware IRQ1 handler maintaining 128-byte key_state table.
; Inputs  : Port 60h scan code
; Outputs : key_state, last_dir, ext_pending
; Changes : None (all registers restored, IRET)
KeyboardISR:
        push    ax
        push    bx
        push    ds
        push    cs
        pop     ds

        in      al,60h
        cmp     al,0E0h
        je      .prefix_near
        cmp     al,0E1h
        jne     .no_prefix
.prefix_near:
        jmp     near .got_prefix
.no_prefix:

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

; Name    : InstallKeyboard
; Purpose : Save original INT 09h vector and install KeyboardISR.
; Inputs  : None
; Outputs : old_kb_off, old_kb_seg
; Changes : None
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

; Name    : RemoveKeyboard
; Purpose : Restore original INT 09h vector on exit.
; Inputs  : old_kb_off, old_kb_seg
; Outputs : None
; Changes : None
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

; Name    : KeyPressedOnce
; Purpose : Edge-detect a key press (returns AL=1 only on initial press frame).
; Inputs  : Stack [bp+6]=scancode, [bp+4]=latch address
; Outputs : AL = 1 if newly pressed, else 0
; Changes : AL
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
;                       TIMER (INT 08h, 30 Hz) & PC SPEAKER AUDIO
; ============================================================================

; Name    : TimerISR
; Purpose : 30 Hz IRQ0 handler updating tick_count, SFX, music, and BIOS clock.
; Inputs  : None
; Outputs : tick_count, anim_global, bios_acc
; Changes : None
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

; Name    : InstallTimer
; Purpose : Save old INT 08h vector, install TimerISR, set PIT channel 0 to 30 Hz.
; Inputs  : None
; Outputs : old_timer
; Changes : None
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

; Name    : RemoveTimer
; Purpose : Restore original INT 08h vector and 18.2 Hz PIT rate.
; Inputs  : old_timer
; Outputs : None
; Changes : None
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

; Name    : PlaySfx
; Purpose : Start priority PC speaker sound effect table.
; Inputs  : SI = address of SFX table
; Outputs : sfx_active, sfx_ptr, sfx_timer
; Changes : None
PlaySfx:
        push    ax
        push    bx
        push    si
        pushf
        cli
        mov     ax,[si]
        cmp     ax,MUSIC_END_MARKER
        je      .empty
        mov     bx,[si+2]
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

; Name    : SfxTick
; Purpose : Advance active sound effect by one 30 Hz tick.
; Inputs  : sfx_active, sfx_ptr, sfx_timer
; Outputs : Updates speaker & sfx state
; Changes : None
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

; Name    : MusicTick
; Purpose : Advance Mario theme song by one 30 Hz tick; yields speaker to SFX.
; Inputs  : music_enabled, paused, note_index, note_timer
; Outputs : Speaker tone or silence
; Changes : None
MusicTick:
        push    ax
        push    bx
        push    si
        cmp     byte [music_enabled],0
        jne     .chk_paused
        jmp     near .muted
.chk_paused:
        cmp     byte [paused],0
        je      .chk_timer
        jmp     near .muted
.chk_timer:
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
        jne     .done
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

; Name    : PlayFrequency
; Purpose : Program PIT Channel 2 and enable PC speaker gate.
; Inputs  : AX = PIT divisor
; Outputs : Speaker hardware
; Changes : AX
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

; Name    : StopSpeaker
; Purpose : Silence PC speaker via port 61h.
; Inputs  : None
; Outputs : Speaker hardware
; Changes : AL
StopSpeaker:
        in      al,61h
        and     al,0FCh
        out     61h,al
        ret

; ============================================================================
;                       VIDEO & DRAWING PRIMITIVES
; ============================================================================

; Name    : SetVideoMode13
; Purpose : Switch to VGA 320x200x256 Mode 13h and load 26-color palette.
; Inputs  : palette_table
; Outputs : Video hardware
; Changes : None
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

; Name    : ClearFrame
; Purpose : Fill off-screen buffer with two-tone sky, black HUD strip, bottom strip.
; Inputs  : fb_seg
; Outputs : Frame buffer
; Changes : None
ClearFrame:
        push    ax
        push    cx
        push    di
        push    es
        mov     es,[fb_seg]
        xor     di,di
        xor     ax,ax
        mov     cx,(16*SCREEN_W)/2      ; top 16 px black HUD strip
        rep     stosw
        mov     ax,(C_SKY_TOP<<8)|C_SKY_TOP
        mov     cx,((SKY_BAND_H-16)*SCREEN_W)/2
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

; Name    : ClearBufferColor
; Purpose : Fill entire 320x200 frame buffer with color AL.
; Inputs  : AL = color index
; Outputs : Frame buffer
; Changes : None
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

; Name    : PresentFrame
; Purpose : Copy 64,000-byte frame buffer to VGA video memory 0A000h.
; Inputs  : fb_seg
; Outputs : Video memory
; Changes : None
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

; Name    : FillRect
; Purpose : Draw clipped solid rectangle into off-screen frame buffer.
; Inputs  : Stack [bp+12]=x, [bp+10]=y, [bp+8]=w, [bp+6]=h, [bp+4]=color
; Outputs : Frame buffer
; Changes : None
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
        jg      .w_ok
        jmp     near .done
.w_ok:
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

; Name    : DrawPanelBox
; Purpose : Draw double-bordered UI panel box into frame buffer.
; Inputs  : Stack [bp+16]=x,[bp+14]=y,[bp+12]=w,[bp+10]=h,[bp+8]=bg,[bp+6]=out,[bp+4]=in
; Outputs : Frame buffer
; Changes : None
DrawPanelBox:
        push    bp
        mov     bp,sp
        push    ax
        push    word [bp+16]
        push    word [bp+14]
        push    word [bp+12]
        push    word [bp+10]
        push    word [bp+6]
        call    FillRect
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
        pop     ax
        pop     bp
        ret     14

; Name    : DrawTile16
; Purpose : Fast clipped opaque 16x16 tile blitter into frame buffer.
; Inputs  : Stack [bp+8]=x, [bp+6]=y, [bp+4]=tile_ptr
; Outputs : Frame buffer
; Changes : None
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

        mov     ax,[bp+8]
        mov     bx,[bp+6]
        cmp     ax,SCREEN_W
        jl      .x_ok1
        jmp     near .done
.x_ok1:
        cmp     ax,-TILE_SIZE
        jg      .x_ok2
        jmp     near .done
.x_ok2:
        cmp     bx,SCREEN_H
        jl      .y_ok1
        jmp     near .done
.y_ok1:
        cmp     bx,-TILE_SIZE
        jg      .y_ok2
        jmp     near .done
.y_ok2:
        mov     si,[bp+4]
        mov     cx,TILE_SIZE
        test    ax,ax
        jns     .x_left_ok
        add     cx,ax
        sub     si,ax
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
        mov     dx,TILE_SIZE
        test    bx,bx
        jns     .y_top_ok
        add     dx,bx
        push    ax
        mov     ax,bx
        neg     ax
        shl     ax,4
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
        add     di,ax
        mov     es,[fb_seg]
        mov     bx,TILE_SIZE
        sub     bx,cx
        mov     ax,SCREEN_W
        sub     ax,cx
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

; Name    : DrawSprite
; Purpose : Draw transparent 16x16 or 16x32 sprite with mirror/hide/clipping.
; Inputs  : Stack [bp+10]=x, [bp+8]=y, [bp+6]=addr, [bp+4]=flags
; Outputs : Frame buffer
; Changes : None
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
;                       MOVING CLOUDS & SCENERY
; ============================================================================

; Name    : DrawClouds
; Purpose : Draw repeating parallax clouds drifting gently across the sky.
; Inputs  : camera_x, anim_global
; Outputs : Frame buffer
; Changes : None
DrawClouds:
        push    ax
        push    bx
        push    cx
        push    dx

        mov     ax,[camera_x]
        shr     ax,1
        mov     bx,[anim_global]
        shr     bx,1
        add     ax,bx
        and     ax,511
        neg     ax

        mov     cx,2
.band_loop:
        mov     dx,ax
        add     dx,24
        push    dx
        push    word 28
        call    DrawBigCloud

        mov     dx,ax
        add     dx,168
        push    dx
        push    word 46
        call    DrawSmallCloud

        mov     dx,ax
        add     dx,296
        push    dx
        push    word 32
        call    DrawBigCloud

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

; Name    : DrawBigCloud
; Purpose : Draw 48x16 cloud composed of three 16x16 sprites.
; Inputs  : Stack [bp+6]=x, [bp+4]=y
; Outputs : Frame buffer
; Changes : None
DrawBigCloud:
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

; Name    : DrawSmallCloud
; Purpose : Draw 32x16 cloud composed of two 16x16 sprites.
; Inputs  : Stack [bp+6]=x, [bp+4]=y
; Outputs : Frame buffer
; Changes : None
DrawSmallCloud:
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

; Name    : DrawScenery
; Purpose : Draw repeating background green hills and bushes on solid ground.
; Inputs  : camera_x
; Outputs : Frame buffer
; Changes : None
DrawScenery:
        push    ax
        push    cx
        push    dx
        mov     ax,[camera_x]
        and     ax,0FE00h
        mov     cx,2
.chunk_loop:
        mov     dx,ax
        add     dx,16
        push    dx
        call    DrawHillWorld
        mov     dx,ax
        add     dx,144
        push    dx
        call    DrawBushWorld
        mov     dx,ax
        add     dx,272
        push    dx
        call    DrawHillWorld
        mov     dx,ax
        add     dx,400
        push    dx
        call    DrawBushWorld
        add     ax,512
        loop    .chunk_loop
        pop     dx
        pop     cx
        pop     ax
        ret

; Name    : GroundRangeSolid
; Purpose : Check whether all ground columns under [AX .. AX+CX-1] are solid.
; Inputs  : AX = world_x, CX = width_px
; Outputs : CF = 1 if solid, 0 if pit/out-of-bounds
; Changes : Flags
GroundRangeSolid:
        push    ax
        push    bx
        mov     bx,ax
        shr     bx,4
        add     ax,cx
        dec     ax
        shr     ax,4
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
        pop     bx
        pop     ax
        ret

; Name    : DrawHillWorld
; Purpose : Draw 80x35 green hill at world_x if ground beneath is solid.
; Inputs  : Stack [bp+4]=world_x
; Outputs : Frame buffer
; Changes : None
DrawHillWorld:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        mov     ax,[bp+4]
        mov     bx,ax
        sub     bx,[camera_x]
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
.skip:
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     2

; Name    : DrawBushWorld
; Purpose : Draw 48x16 green bush at world_x if ground beneath is solid.
; Inputs  : Stack [bp+4]=world_x
; Outputs : Frame buffer
; Changes : None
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
;                       PLAYER MOVEMENT, PHYSICS & CAMERA
; ============================================================================

; Name    : PlayerReset
; Purpose : Place Mario at start position as Small Mario with camera at 0.
; Inputs  : None
; Outputs : Hero position, velocity, form, hp, camera_x
; Changes : None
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
        ret

; Name    : PlayerHurt
; Purpose : Handle enemy contact: shrink Super->Small with 2s blink, or die.
; Inputs  : invuln_timer, form
; Outputs : form, hp, invuln_timer, or calls PlayerDie(0)
; Changes : None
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
        push    word 0                  ; 0 = non-pit death (do upward hop)
        call    PlayerDie
.done:
        ret

; Name    : PlayerDie
; Purpose : Enter DYING state, freeze world/music, play game-over jingle.
; Inputs  : Stack [bp+4] = is_pit (1=pit skip hop, 0=enemy/time do hop)
; Outputs : game_state=STATE_DYING, death_timer, vel_y, vel_x
; Changes : None
PlayerDie:
        push    bp
        mov     bp,sp
        push    ax
        push    si
        cmp     byte [game_state],STATE_PLAYING
        jne     .done
        mov     byte [music_enabled],0
        call    StopSpeaker
        mov     si,sfx_gameover
        call    PlaySfx
        mov     word [vel_x],0
        mov     word [vel_y],0
        mov     byte [on_ground],0
        mov     byte [death_timer],45   ; ~1.5 s
        mov     byte [game_state],STATE_DYING
        cmp     word [bp+4],0
        jne     .done
        mov     word [vel_y],DEATH_HOP_SPEED
.done:
        pop     si
        pop     ax
        pop     bp
        ret     2

; Name    : RespawnLevel
; Purpose : Reset map items, bricks, enemies, clock, and Mario; keep score/coins.
; Inputs  : None
; Outputs : Resets level state for next life
; Changes : None
RespawnLevel:
        call    PlayerReset
        call    EnemyInit
        call    QuestionBlockInit
        call    BrickInit
        call    WorldCoinInit
        mov     word [time_left],START_TIME
        mov     byte [time_tick],0
        ret

; Name    : RestartGame
; Purpose : Start brand new game (3 lives, score 0, coins 0, full level reset).
; Inputs  : None
; Outputs : All game variables initialized
; Changes : None
RestartGame:
        mov     byte [lives],START_LIVES
        mov     word [coin_count],0
        mov     word [score_lo],0
        mov     word [score_hi],0
        mov     byte [paused],0
        call    RespawnLevel
        ret

; Name    : PlayerApplyGravity
; Purpose : Add GRAVITY to vel_y and clamp to MAX_FALL_SPEED.
; Inputs  : vel_y
; Outputs : vel_y
; Changes : None
PlayerApplyGravity:
        add     word [vel_y],GRAVITY
        cmp     word [vel_y],MAX_FALL_SPEED
        jle     .done
        mov     word [vel_y],MAX_FALL_SPEED
.done:
        ret

; Name    : PlayerHandleInput
; Purpose : Convert key_state into walk/run/brake/friction and variable jump.
; Inputs  : key_state, last_dir, on_ground
; Outputs : vel_x, vel_y, facing, on_ground
; Changes : None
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

; Name    : AccelerateAxis
; Purpose : Accelerate or brake signed speed AX toward positive limit DX.
; Inputs  : AX = signed speed along pressed direction, DX = limit
; Outputs : AX = updated speed
; Changes : AX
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

; Name    : ApplyFriction
; Purpose : Slide horizontal velocity vel_x toward 0 by FRICTION.
; Inputs  : vel_x
; Outputs : vel_x
; Changes : None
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

; Name    : PlayerMoveX
; Purpose : Apply 8.8 vel_x to x_int/x_frac and clamp against camera left & level right.
; Inputs  : vel_x, camera_x
; Outputs : x_int, x_frac, vel_x
; Changes : None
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
        mov     ax,[camera_x]
        cmp     [x_int],ax
        jge     .done
        mov     [x_int],ax
        mov     byte [x_frac],0
        mov     word [vel_x],0
.done:
        pop     ax
        ret

; Name    : PlayerMoveY
; Purpose : Apply 8.8 vel_y to y_int/y_frac, check ground landing & pit death.
; Inputs  : vel_y, y_int, form
; Outputs : player_prev_y, player_prev_vy, y_int, y_frac, on_ground, stomp_chain
; Changes : None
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
        mov     byte [stomp_chain],0

.check_pit:
        mov     ax,[y_int]
        sub     ax,TILE_SIZE
        cmp     byte [form],0
        je      .have_top
        sub     ax,TILE_SIZE
.have_top:
        cmp     ax,PIT_Y
        jl      .done
        push    word 1                  ; 1 = pit death (no upward hop)
        call    PlayerDie
.done:
        pop     cx
        pop     bx
        pop     ax
        ret

; Name    : FeetOnGround
; Purpose : Check whether ground tile under left or right foot probe is solid.
; Inputs  : x_int
; Outputs : CF = 1 if solid ground below, 0 if pit
; Changes : Flags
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

; Name    : UpdateLevelTime
; Purpose : Count down time_left once per second (30 ticks); kill Mario at 0.
; Inputs  : time_tick, time_left
; Outputs : time_tick, time_left
; Changes : None
UpdateLevelTime:
        inc     byte [time_tick]
        cmp     byte [time_tick],30
        jb      .done
        mov     byte [time_tick],0
        dec     word [time_left]
        jnz     .done
        push    word 0
        call    PlayerDie
.done:
        ret

; Name    : CameraUpdate
; Purpose : One-way forward camera rule (§5.3) + left screen wall enforcement.
; Inputs  : x_int, camera_x
; Outputs : camera_x, x_int, vel_x
; Changes : None
CameraUpdate:
        push    ax
        mov     ax,[x_int]
        sub     ax,[camera_x]           ; screen_x = world_x - camera_x
        cmp     ax,CAMERA_FOLLOW_X
        jle     .check_left_wall
        mov     ax,[x_int]
        sub     ax,CAMERA_FOLLOW_X      ; new_camera = world_x - 160
        cmp     ax,CAMERA_MAX
        jle     .cmp_max
        mov     ax,CAMERA_MAX
.cmp_max:
        cmp     ax,[camera_x]
        jle     .check_left_wall        ; never decrease camera_x
        mov     [camera_x],ax
.check_left_wall:
        mov     ax,[camera_x]
        cmp     [x_int],ax
        jge     .done
        mov     [x_int],ax
        mov     byte [x_frac],0
        mov     word [vel_x],0
.done:
        pop     ax
        ret

; Name    : PlayerUpdateTimers
; Purpose : Decrement invulnerability blink timer and toggle walk animation frame.
; Inputs  : invuln_timer, on_ground, vel_x
; Outputs : invuln_timer, anim_counter, run_frame
; Changes : None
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

; Name    : DrawPlayer
; Purpose : Select Mario sprite (form, pose, facing, blink) and draw it.
; Inputs  : form, on_ground, run_frame, facing, invuln_timer, x_int, y_int
; Outputs : Frame buffer
; Changes : None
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

; Name    : SolidBoxSideCheck
; Purpose : Push Mario horizontally out of solid rectangle (AX,BX,CX,DX).
; Inputs  : AX=box_x, BX=box_y, CX=box_w, DX=box_h
; Outputs : x_int, x_frac, vel_x
; Changes : None
SolidBoxSideCheck:
        push    ax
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
        jg      .sx_1
        jmp     near .done
.sx_1:
        sub     di,12
        cmp     di,si
        jl      .sx_2
        jmp     near .done
.sx_2:
        mov     di,[y_int]
        cmp     di,bx
        jg      .sy_1
        jmp     near .done
.sy_1:
        sub     di,TILE_SIZE
        cmp     byte [form],0
        je      .h_ok
        sub     di,TILE_SIZE
.h_ok:
        add     bx,dx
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

; Name    : SolidBoxVertCheck
; Purpose : Resolve vertical landing on top or head-bump on bottom of box.
; Inputs  : AX=box_x, BX=box_y, CX=box_w, DX=box_h
; Outputs : AL = 0 (none), 1 (head-bumped bottom), 2 (landed on top)
; Changes : AX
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
        mov     byte [stomp_chain],0
        mov     al,2
        jmp     .done

.check_bottom:
        cmp     word [player_prev_vy],0
        jge     .no_hit
        cmp     word [vel_y],0
        jge     .no_hit
        mov     cx,TILE_SIZE
        cmp     byte [form],0
        je      .h_ok
        mov     cx,TILE_SIZE*2
.h_ok:
        add     bx,dx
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

; Name    : DrawGround
; Purpose : Draw visible ground columns using pixel scroll offset (camera_x mod 16).
; Inputs  : camera_x, demo_ground_row
; Outputs : Frame buffer
; Changes : None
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

; Name    : PipeCollisionSide
; Purpose : Run side collision against all green pipes.
; Inputs  : pipe_x, pipe_y, pipe_height
; Outputs : Updates x_int/vel_x on collision
; Changes : None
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

; Name    : PipeCollisionVert
; Purpose : Run vertical landing/head collision against all green pipes.
; Inputs  : pipe_x, pipe_y, pipe_height
; Outputs : Updates y_int/vel_y/on_ground
; Changes : None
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

; Name    : PipeDraw
; Purpose : Draw visible green pipes with outline, rim, shine, and shadow.
; Inputs  : pipe_*, camera_x
; Outputs : Frame buffer
; Changes : None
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

        mov     ax,dx
        sub     ax,4
        push    ax
        push    word [pipe_y+si]
        push    word PIPE_TOP_WIDTH
        push    word PIPE_TOP_HEIGHT
        push    word C_OUTLINE
        call    FillRect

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

; Name    : WallCollisionSide
; Purpose : Run side collision against indestructible stair/hard walls.
; Inputs  : wall_*
; Outputs : Updates x_int/vel_x
; Changes : None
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

; Name    : WallCollisionVert
; Purpose : Run vertical collision against indestructible stair/hard walls.
; Inputs  : wall_*
; Outputs : Updates y_int/vel_y/on_ground
; Changes : None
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

; Name    : WallDraw
; Purpose : Draw visible hard/stair brick walls and floating stone bridges.
; Inputs  : wall_*, camera_x
; Outputs : Frame buffer
; Changes : None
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
        xor     dh,dh
        mov     di,[wall_y+si]
.row_loop:
        push    ax
        push    cx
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

; Name    : RampCollisionSide
; Purpose : Run side collision against each column of stepped brick ramps.
; Inputs  : ramp_*
; Outputs : Updates x_int/vel_x
; Changes : None
RampCollisionSide:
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

; Name    : RampCollisionVert
; Purpose : Run vertical collision against each column of stepped brick ramps.
; Inputs  : ramp_*
; Outputs : Updates y_int/vel_y/on_ground
; Changes : None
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

; Name    : RampDraw
; Purpose : Draw visible stepped brick-structured staircase ramps.
; Inputs  : ramp_*, camera_x
; Outputs : Frame buffer
; Changes : None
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
        push    bx
        mov     bx,[ramp_y+di]
        sub     bx,TILE_SIZE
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

; ---- Breakable Bricks (Super Mario breaks from below for +50) ------------

; Name    : BrickInit
; Purpose : Restore all breakable bricks to alive=1 on level reset.
; Inputs  : None
; Outputs : brick_alive
; Changes : None
BrickInit:
        push    ax
        push    cx
        push    di
        push    es
        push    cs
        pop     es
        mov     di,brick_alive
        mov     cx,BRICK_COUNT
        mov     al,1
        rep     stosb
        pop     es
        pop     di
        pop     cx
        pop     ax
        ret

; Name    : BrickCollisionSide
; Purpose : Side collision against alive breakable bricks.
; Inputs  : brick_x, brick_y, brick_alive
; Outputs : Updates x_int/vel_x
; Changes : None
BrickCollisionSide:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
        xor     di,di
.loop:
        cmp     byte [brick_alive+di],0
        je      .next
        mov     ax,[brick_x+si]
        mov     bx,[brick_y+si]
        mov     cx,TILE_SIZE
        mov     dx,TILE_SIZE
        call    SolidBoxSideCheck
.next:
        add     si,2
        inc     di
        cmp     di,BRICK_COUNT
        jb      .loop
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

; Name    : BrickCollisionVert
; Purpose : Vertical collision against alive bricks; Super Mario breaks from below.
; Inputs  : brick_x, brick_y, brick_alive, form
; Outputs : Updates brick_alive, score (+50), plays SFX
; Changes : None
BrickCollisionVert:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
        xor     di,di
.loop:
        cmp     byte [brick_alive+di],0
        je      .next
        mov     ax,[brick_x+si]
        mov     bx,[brick_y+si]
        mov     cx,TILE_SIZE
        mov     dx,TILE_SIZE
        call    SolidBoxVertCheck
        cmp     al,1                    ; head-bumped from underneath?
        jne     .next
        cmp     byte [form],0
        je      .next                   ; Small Mario: brick stays, 0 points
        mov     byte [brick_alive+di],0
        push    word BRICK_SCORE
        call    AddScore
        push    si
        mov     si,sfx_stomp
        call    PlaySfx
        pop     si
.next:
        add     si,2
        inc     di
        cmp     di,BRICK_COUNT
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

; Name    : BrickDraw
; Purpose : Draw visible alive breakable bricks with distinct tile_breakable_brick.
; Inputs  : brick_*, camera_x
; Outputs : Frame buffer
; Changes : None
BrickDraw:
        push    ax
        push    bx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        cmp     byte [brick_alive+bx],0
        je      .next
        mov     ax,[brick_x+si]
        sub     ax,[camera_x]
        cmp     ax,-TILE_SIZE
        jle     .next
        cmp     ax,SCREEN_W
        jge     .next
        push    ax
        push    word [brick_y+si]
        push    word tile_breakable_brick
        call    DrawTile16
.next:
        add     si,2
        inc     bx
        cmp     bx,BRICK_COUNT
        jb      .loop
        pop     si
        pop     bx
        pop     ax
        ret

; ---- Flag Pole (rows 2..8 + base block at row 9) & Castle ------------------

; Name    : DrawGoalCastle
; Purpose : Draw 7-tile flag pole with base block and Page 32 stone castle.
; Inputs  : camera_x
; Outputs : Frame buffer
; Changes : None
DrawGoalCastle:
        push    ax
        push    bx
        push    cx
        push    dx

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
        ; Base block at row 9 (y=144..159)
        mov     ax,bx
        sub     ax,6
        push    ax
        push    word FLAG_BASE_Y
        push    word tile_ramp_brick
        call    DrawTile16

        ; Pole rows 2..8 (y=32..143)
        push    bx
        push    word FLAG_Y
        push    word 4
        push    word FLAG_BASE_Y-FLAG_Y
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        inc     ax
        push    ax
        push    word FLAG_Y+1
        push    word 2
        push    word FLAG_BASE_Y-FLAG_Y-1
        push    word C_WHITE
        call    FillRect

        ; Finial ball
        mov     ax,bx
        sub     ax,2
        push    ax
        push    word FLAG_Y-4
        push    word 8
        push    word 8
        push    word C_OUTLINE
        call    FillRect
        mov     ax,bx
        dec     ax
        push    ax
        push    word FLAG_Y-3
        push    word 6
        push    word 6
        push    word C_YELLOW
        call    FillRect

        ; Flag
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

; Name    : CheckFlag
; Purpose : Detect flag pole contact, award height-based score, enter WIN_SEQUENCE.
; Inputs  : x_int, y_int
; Outputs : Updates score, game_state, win_timer, x_int
; Changes : None
CheckFlag:
        push    ax
        push    si
        cmp     word [x_int],FLAG_X-14
        jae     .hit_pole
        jmp     near .done
.hit_pole:

        ; Row of Mario's bottom edge: (y_int - 1) >> 4
        mov     ax,[y_int]
        dec     ax
        shr     ax,4
        cmp     ax,3
        jbe     .pts_5000
        cmp     ax,4
        je      .pts_2000
        cmp     ax,5
        je      .pts_800
        cmp     ax,7
        jbe     .pts_400
        push    word 100
        jmp     .award
.pts_5000:
        push    word 5000
        jmp     .award
.pts_2000:
        push    word 2000
        jmp     .award
.pts_800:
        push    word 800
        jmp     .award
.pts_400:
        push    word 400
.award:
        call    AddScore
        mov     byte [music_enabled],0
        call    StopSpeaker
        mov     si,sfx_win
        call    PlaySfx
        mov     word [x_int],FLAG_X-8
        mov     word [vel_x],0
        mov     word [vel_y],0
        mov     byte [win_timer],60
        mov     byte [game_state],STATE_WIN_SEQUENCE
.done:
        pop     si
        pop     ax
        ret

; ============================================================================
;                       QUESTION BLOCKS, COINS & MUSHROOMS
; ============================================================================

; Name    : QuestionBlockInit
; Purpose : Restore all question blocks and clear active coins/mushrooms.
; Inputs  : question_start_*
; Outputs : question_*, coin_active, mush_active
; Changes : None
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

; Name    : QuestionCollisionSide
; Purpose : Side collision against question blocks.
; Inputs  : question_x, question_y
; Outputs : Updates x_int/vel_x
; Changes : None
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

; Name    : QuestionCollisionVert
; Purpose : Vertical collision against question blocks; trigger coin or mushroom.
; Inputs  : question_*
; Outputs : Updates question_used, spawns coin/mushroom
; Changes : None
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
        cmp     al,1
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
        push    ax
        push    bx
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

; Name    : QuestionBlockDraw
; Purpose : Draw visible question blocks (active or used).
; Inputs  : question_*, camera_x
; Outputs : Frame buffer
; Changes : None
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

; Name    : SpawnMushroom
; Purpose : Allocate a mushroom slot and place it at (world_x, world_y).
; Inputs  : Stack [bp+6]=world_x, [bp+4]=world_y
; Outputs : mush_active, mush_x, mush_y, mush_dir
; Changes : None
SpawnMushroom:
        push    bp
        mov     bp,sp
        push    ax
        push    di
        push    si
        xor     di,di
.find_slot:
        cmp     byte [mush_active+di],0
        je      .found
        inc     di
        cmp     di,MUSHROOM_MAX
        jb      .find_slot
        xor     di,di
.found:
        mov     si,di
        shl     si,1
        mov     ax,[bp+6]
        mov     [mush_x+si],ax
        mov     ax,[bp+4]
        mov     [mush_y+si],ax
        mov     byte [mush_dir+di],1
        mov     byte [mush_active+di],1
        pop     si
        pop     di
        pop     ax
        pop     bp
        ret     4

; Name    : MushCheckSolidAt
; Purpose : Return AL=1 if 16x16 box at (AX,BX) overlaps any solid tile/object.
; Inputs  : AX = world_x, BX = world_y
; Outputs : AL = 1 if blocked, 0 if clear
; Changes : AX
MushCheckSolidAt:
        push    bx
        push    cx
        push    dx
        push    si
        push    di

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
        jmp     near .done
.p_next:
        add     si,2
        loop    .p_loop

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
        jmp     near .done
.w_next:
        inc     di
        cmp     di,WALL_COUNT
        jae     .mw_done
        jmp     near .w_loop
.mw_done:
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
        sub     dx,cx
        mov     cx,bx
        add     cx,TILE_SIZE
        cmp     cx,dx
        jle     .r_next
        cmp     bx,[ramp_y+si]
        jge     .r_next
        mov     al,1
        jmp     near .done
.r_next:
        inc     di
        cmp     di,RAMP_COUNT
        jae     .r_done
        jmp     near .r_loop
.r_done:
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
        jmp     near .done
.q_next:
        add     si,2
        loop    .q_loop

        ; Check alive breakable bricks
        xor     di,di
.b_loop:
        cmp     byte [brick_alive+di],0
        je      .b_next
        mov     si,di
        shl     si,1
        mov     dx,[brick_x+si]
        add     dx,TILE_SIZE
        cmp     ax,dx
        jge     .b_next
        mov     dx,ax
        add     dx,TILE_SIZE
        cmp     dx,[brick_x+si]
        jle     .b_next
        mov     dx,bx
        add     dx,TILE_SIZE
        cmp     dx,[brick_y+si]
        jle     .b_next
        mov     dx,[brick_y+si]
        add     dx,TILE_SIZE
        cmp     bx,dx
        jge     .b_next
        mov     al,1
        jmp     .done
.b_next:
        inc     di
        cmp     di,BRICK_COUNT
        jae     .b_done
        jmp     near .b_loop
.b_done:

        xor     al,al
.done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        ret

; Name    : MushroomUpdate
; Purpose : Move mushrooms, bounce off walls, fall into pits, handle Mario pickup.
; Inputs  : mush_*, x_int, y_int, form
; Outputs : Updates mush_*, form, hp, score
; Changes : None
MushroomUpdate:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     di,di
.loop:
        cmp     byte [mush_active+di],0
        jne     .active
        jmp     near .next
.active:
        mov     si,di
        shl     si,1
        mov     cx,[mush_x+si]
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
.move_y:
        mov     cx,[mush_y+si]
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
        jl      .chk_left_cam
        mov     byte [mush_active+di],0
        jmp     near .next
.chk_left_cam:
        mov     ax,[camera_x]
        sub     ax,32
        jle     .chk_mario
        cmp     [mush_x+si],ax
        jge     .chk_mario
        mov     byte [mush_active+di],0
        jmp     near .next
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
        sub     ax,dx
        mov     bx,[mush_y+si]
        add     bx,TILE_SIZE
        cmp     ax,bx
        jge     .next
        mov     bx,[mush_y+si]
        cmp     [y_int],bx
        jle     .next

        mov     byte [mush_active+di],0
        push    word MUSH_SCORE
        call    AddScore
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

; Name    : MushroomDraw
; Purpose : Draw active mushrooms inside camera view.
; Inputs  : mush_*, camera_x
; Outputs : Frame buffer
; Changes : None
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

; Name    : AwardCoin
; Purpose : Add 200 points, +1 coin (wrap at 100 -> +1 life, max 99), play beep.
; Inputs  : coin_count, lives
; Outputs : coin_count, lives, score_lo/hi
; Changes : None
AwardCoin:
        push    si
        push    word COIN_SCORE
        call    AddScore
        inc     word [coin_count]
        cmp     word [coin_count],100
        jb      .normal_coin
        mov     word [coin_count],0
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

; Name    : CoinUpdate
; Purpose : Animate question-block pop-up coin rising and disappearing.
; Inputs  : coin_active, coin_timer
; Outputs : coin_y, coin_timer, coin_active
; Changes : None
CoinUpdate:
        cmp     byte [coin_active],0
        je      .done
        sub     word [coin_y],2
        dec     byte [coin_timer]
        jnz     .done
        mov     byte [coin_active],0
.done:
        ret

; Name    : CoinDraw
; Purpose : Draw active question-block pop-up coin.
; Inputs  : coin_active, coin_x, coin_y, camera_x
; Outputs : Frame buffer
; Changes : None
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

; Name    : WorldCoinInit
; Purpose : Reset all map coins so they reappear on a new life or new game.
; Inputs  : None
; Outputs : wcoin_taken
; Changes : None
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

; Name    : WorldCoinUpdate
; Purpose : Collect track coins overlapping Mario's hitbox.
; Inputs  : x_int, y_int, form, wcoin_*
; Outputs : wcoin_taken, calls AwardCoin
; Changes : None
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

; Name    : WorldCoinDraw
; Purpose : Draw all uncollected map coins inside camera view.
; Inputs  : wcoin_*, camera_x
; Outputs : Frame buffer
; Changes : None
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
;                       ENEMIES: GOOMBAS, CREEPERS, KOOPAS & SHELLS
; ============================================================================

; Name    : EnemyInit
; Purpose : Reset all enemies to starting positions, types, and dormant state.
; Inputs  : enemy_start_*
; Outputs : enemy_* arrays
; Changes : None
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
        mov     byte [enemy_state+bx],ESTATE_WALK
        mov     byte [enemy_anim+bx],0
        mov     byte [enemy_timer+bx],0
        mov     byte [enemy_awake+bx],0
        add     si,2
        inc     bx
        cmp     bx,ENEMY_COUNT
        jb      .loop
        pop     si
        pop     bx
        pop     ax
        ret

; Name    : AwardStompChain
; Purpose : Award stomp chain points (100..8000, 11+ -> 1-UP) and increment chain.
; Inputs  : stomp_chain, lives
; Outputs : score_lo/hi, lives, stomp_chain
; Changes : None
AwardStompChain:
        push    ax
        push    bx
        push    si
        mov     bl,[stomp_chain]
        xor     bh,bh
        cmp     bl,10
        jae     .one_up
        shl     bx,1
        mov     ax,[stomp_chain_table+bx]
        push    ax
        call    AddScore
        jmp     .inc_chain
.one_up:
        cmp     byte [lives],MAX_LIVES
        jae     .inc_chain
        inc     byte [lives]
        mov     si,sfx_powerup
        call    PlaySfx
.inc_chain:
        inc     byte [stomp_chain]
        pop     si
        pop     bx
        pop     ax
        ret

; Name    : EnemyUpdate
; Purpose : Activate, move, remove enemies; resolve shells and Mario collisions.
; Inputs  : enemy_*, camera_x, x_int, y_int, player_prev_y, player_prev_vy
; Outputs : Updates enemies, score, Mario damage/bounce
; Changes : None
EnemyUpdate:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        xor     si,si
        xor     bx,bx
        mov     byte [active_enemy_cnt],0
.loop:
        cmp     byte [enemy_state+bx],ESTATE_DEAD
        jne     .not_dead
        jmp     near .next_enemy
.not_dead:
        ; Removal if >32 px left of camera (when camera >= 32)
        mov     ax,[camera_x]
        cmp     ax,32
        jb      .chk_activate
        sub     ax,32
        cmp     [enemy_x+si],ax
        jge     .chk_activate
        mov     byte [enemy_state+bx],ESTATE_DEAD
        jmp     near .next_enemy

.chk_activate:
        cmp     byte [enemy_awake+bx],1
        je      .is_awake
        ; Activate within 1 tile (16 px) of screen right/left
        mov     ax,[camera_x]
        sub     ax,TILE_SIZE
        cmp     [enemy_x+si],ax
        jl      .skip_near_jump
        mov     ax,[camera_x]
        add     ax,SCREEN_W+TILE_SIZE
        cmp     [enemy_x+si],ax
        jle     .wake_up
.skip_near_jump:
        jmp     near .next_enemy
.wake_up:
        cmp     byte [active_enemy_cnt],MAX_ACTIVE_ENEMIES
        jb      .do_wake
        jmp     near .next_enemy
.do_wake:
        mov     byte [enemy_awake+bx],1

.is_awake:
        inc     byte [active_enemy_cnt]

        ; Handle flattened Goomba timer
        cmp     byte [enemy_state+bx],ESTATE_FLAT
        jne     .not_flat
        dec     byte [enemy_timer+bx]
        jnz     .flat_stay
        mov     byte [enemy_state+bx],ESTATE_DEAD
.flat_stay:
        jmp     near .next_enemy

.not_flat:
        ; Decrement shell kick grace timer if > 0
        cmp     byte [enemy_timer+bx],0
        je      .no_grace_dec
        dec     byte [enemy_timer+bx]
.no_grace_dec:
        inc     byte [enemy_anim+bx]
        cmp     byte [enemy_state+bx],ESTATE_SHELL_IDLE
        jne     .not_sh_idle
        jmp     near .check_collision
.not_sh_idle:
        cmp     byte [enemy_state+bx],ESTATE_SHELL_SLIDE
        jne     .not_sh_slide
        jmp     near .move_shell
.not_sh_slide:

        ; Walking enemy speeds:
        ; Goomba (0) = 0.5 px/f; Creeper (1) = 1 px/f; Koopa (2) = 0.75 px/f (skip every 4th)
        mov     al,[enemy_type+bx]
        cmp     al,ETYPE_CREEPER
        je      .do_walk_1px
        cmp     al,ETYPE_KOOPA
        je      .koopa_rate
        test    byte [enemy_anim+bx],1
        jz      .do_walk_1px
        jmp     near .check_collision
.koopa_rate:
        mov     al,[enemy_anim+bx]
        and     al,3
        cmp     al,3
        jne     .do_walk_1px
        jmp     near .check_collision
.do_walk_1px:
        cmp     byte [enemy_dir+bx],0
        je      .walk_left
        mov     ax,[enemy_x+si]
        inc     ax
        cmp     byte [enemy_type+bx],ETYPE_KOOPA
        jne     .walk_r_set
        cmp     word [enemy_y+si],GROUND_TOP
        jne     .walk_r_set
        push    bx
        mov     bx,ax
        add     bx,8
        shr     bx,4
        cmp     bx,LEVEL_COLS
        jae     .koopa_pit_r
        cmp     byte [demo_ground_row+bx],0
        je      .koopa_pit_r
        pop     bx
        jmp     short .walk_r_set
.koopa_pit_r:
        pop     bx
        jmp     short .turn_left
.walk_r_set:
        mov     [enemy_x+si],ax
        cmp     ax,[enemy_right+si]
        jae     .turn_left
        jmp     near .check_collision
.turn_left:
        mov     byte [enemy_dir+bx],0
        jmp     near .check_collision
.walk_left:
        mov     ax,[enemy_x+si]
        cmp     ax,0
        je      .turn_right
        dec     ax
        cmp     byte [enemy_type+bx],ETYPE_KOOPA
        jne     .walk_l_set
        cmp     word [enemy_y+si],GROUND_TOP
        jne     .walk_l_set
        push    bx
        mov     bx,ax
        add     bx,8
        shr     bx,4
        cmp     bx,LEVEL_COLS
        jae     .koopa_pit_l
        cmp     byte [demo_ground_row+bx],0
        je      .koopa_pit_l
        pop     bx
        jmp     short .walk_l_set
.koopa_pit_l:
        pop     bx
.turn_right:
        mov     byte [enemy_dir+bx],1
        jmp     near .check_collision
.walk_l_set:
        mov     [enemy_x+si],ax
        cmp     ax,[enemy_left+si]
        jbe     .turn_right
        jmp     near .check_collision

.move_shell:
        ; Sliding shell moves 3 px/frame, bounces off solid pipes/walls/ramps & level ends
        mov     cx,3
.shell_step:
        mov     dx,[enemy_x+si]
        cmp     byte [enemy_dir+bx],0
        je      .sh_left
        inc     word [enemy_x+si]
        cmp     word [enemy_x+si],MARIO_MAX_X
        jb      .sh_wall
        mov     word [enemy_x+si],MARIO_MAX_X
        mov     byte [enemy_dir+bx],0
        jmp     .sh_wall
.sh_left:
        cmp     word [enemy_x+si],0
        je      .sh_bounce_r
        dec     word [enemy_x+si]
        jmp     .sh_wall
.sh_bounce_r:
        mov     byte [enemy_dir+bx],1
.sh_wall:
        mov     ax,[enemy_x+si]
        push    bx
        mov     bx,[enemy_y+si]
        sub     bx,TILE_SIZE
        call    MushCheckSolidAt
        pop     bx
        test    al,al
        jz      .sh_next_step
        mov     [enemy_x+si],dx
        xor     byte [enemy_dir+bx],1
.sh_next_step:
        loop    .shell_step

        ; Shell vs other walking enemies (+500 each)
        call    ShellHitEnemies

.check_collision:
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
        mov     dx,[enemy_y+si]
        sub     dx,TILE_SIZE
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
        jl      .ec_y2
        jmp     near .next_enemy
.ec_y2:
        ; If stationary shell: touching or stomping kicks it (+400, 8-frame grace)
        cmp     byte [enemy_state+bx],ESTATE_SHELL_IDLE
        jne     .not_idle_shell
        mov     byte [enemy_state+bx],ESTATE_SHELL_SLIDE
        mov     byte [enemy_timer+bx],8
        mov     ax,[x_int]
        cmp     ax,[enemy_x+si]
        jle     .kick_right
        mov     byte [enemy_dir+bx],0
        jmp     .kick_score
.kick_right:
        mov     byte [enemy_dir+bx],1
.kick_score:
        push    word SHELL_KICK_SCORE
        call    AddScore
        push    si
        mov     si,sfx_stomp
        call    PlaySfx
        pop     si
        jmp     near .next_enemy

.not_idle_shell:
        ; Grace frames for freshly kicked shell
        cmp     byte [enemy_state+bx],ESTATE_SHELL_SLIDE
        jne     .stomp_test
        cmp     byte [enemy_timer+bx],0
        je      .stomp_test
        jmp     near .next_enemy

.stomp_test:
        cmp     word [player_prev_vy],0
        jle     .side_contact
        mov     ax,dx
        add     ax,6
        cmp     [player_prev_y],ax
        jg      .side_contact
        cmp     [y_int],dx
        jl      .side_contact

        ; Stomped!
        mov     word [vel_y],STOMP_BOUNCE_SPEED
        mov     byte [on_ground],0
        call    AwardStompChain
        push    si
        mov     si,sfx_stomp
        call    PlaySfx
        pop     si

        cmp     byte [enemy_state+bx],ESTATE_SHELL_SLIDE
        je      .stop_shell
        cmp     byte [enemy_type+bx],ETYPE_KOOPA
        je      .koopa_to_shell
        ; Goomba / Creeper -> flat for 30 frames (~1 s)
        mov     byte [enemy_state+bx],ESTATE_FLAT
        mov     byte [enemy_timer+bx],30
        jmp     near .next_enemy
.koopa_to_shell:
        mov     byte [enemy_state+bx],ESTATE_SHELL_IDLE
        jmp     near .next_enemy
.stop_shell:
        mov     byte [enemy_state+bx],ESTATE_SHELL_IDLE
        jmp     near .next_enemy

.side_contact:
        call    PlayerHurt
        cmp     byte [game_state],STATE_PLAYING
        je      .next_enemy
        jmp     near .done

.next_enemy:
        add     si,2
        inc     bx
        cmp     bx,ENEMY_COUNT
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

; Name    : ShellHitEnemies
; Purpose : Check sliding shell BX/SI against all other walking enemies (+500 each).
; Inputs  : BX = shell index, SI = shell word offset
; Outputs : Marks hit enemies ESTATE_DEAD, awards 500 via AddScore
; Changes : None
ShellHitEnemies:
        push    ax
        push    cx
        push    dx
        push    di
        xor     di,di
        xor     cx,cx
.loop:
        cmp     cx,bx
        jne     .not_self
        jmp     near .next
.not_self:
        cmp     byte [enemy_state+di],ESTATE_WALK
        je      .sh_walk_ok
        jmp     near .next
.sh_walk_ok:
        push    si
        mov     si,di
        shl     si,1
        mov     ax,[enemy_x+si]
        mov     dx,[enemy_y+si]
        pop     si

        ; Overlap check
        mov     [tmp_w1],ax
        mov     ax,[enemy_x+si]
        add     ax,14
        cmp     ax,[tmp_w1]
        jle     .next
        mov     ax,[tmp_w1]
        add     ax,14
        cmp     [enemy_x+si],ax
        jge     .next

        sub     dx,TILE_SIZE
        mov     ax,[enemy_y+si]
        cmp     ax,dx
        jle     .next
        sub     ax,TILE_SIZE
        add     dx,TILE_SIZE
        cmp     ax,dx
        jge     .next

        ; Hit!
        mov     byte [enemy_state+di],ESTATE_DEAD
        push    word SHELL_KILL_SCORE
        call    AddScore
        push    si
        mov     si,sfx_stomp
        call    PlaySfx
        pop     si
.next:
        inc     di
        inc     cx
        cmp     di,ENEMY_COUNT
        jae     .sh_done
        jmp     near .loop
.sh_done:
        pop     di
        pop     dx
        pop     cx
        pop     ax
        ret

; Name    : EnemyDraw
; Purpose : Draw all non-dead enemies inside the visible screen.
; Inputs  : enemy_*, camera_x
; Outputs : Frame buffer
; Changes : None
EnemyDraw:
        push    ax
        push    bx
        push    dx
        push    si
        xor     si,si
        xor     bx,bx
.loop:
        cmp     byte [enemy_state+bx],ESTATE_DEAD
        jne     .ed_alive
        jmp     near .next_enemy
.ed_alive:
        mov     ax,[enemy_x+si]
        sub     ax,[camera_x]
        cmp     ax,-TILE_SIZE
        jg      .ed_x1
        jmp     near .next_enemy
.ed_x1:
        cmp     ax,SCREEN_W
        jl      .ed_x2
        jmp     near .next_enemy
.ed_x2:

        mov     dx,[enemy_y+si]
        sub     dx,TILE_SIZE
        push    ax
        push    dx

        cmp     byte [enemy_state+bx],ESTATE_FLAT
        je      .draw_flat
        cmp     byte [enemy_state+bx],ESTATE_SHELL_IDLE
        jae     .draw_shell

        cmp     byte [enemy_type+bx],ETYPE_KOOPA
        je      .draw_koopa
        cmp     byte [enemy_type+bx],ETYPE_CREEPER
        je      .draw_creeper
        test    byte [enemy_anim+bx],8
        jnz     .g2
        push    word spr_goomba_1
        jmp     .draw_flags
.g2:
        push    word spr_goomba_2
        jmp     .draw_flags
.draw_creeper:
        test    byte [enemy_anim+bx],4
        jnz     .c2
        push    word spr_creeper_1
        jmp     .draw_flags
.c2:
        push    word spr_creeper_2
        jmp     .draw_flags
.draw_koopa:
        push    word spr_koopa
        jmp     .draw_flags
.draw_flat:
        push    word spr_goomba_flat
        jmp     .draw_flags
.draw_shell:
        push    word spr_shell
.draw_flags:
        xor     dx,dx
        cmp     byte [enemy_dir+bx],0
        jne     .no_flip
        or      dx,SPR_MIRROR
.no_flip:
        push    dx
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
;                       32-BIT SCORE, HUD & BITMAP TEXT
; ============================================================================

; Name    : AddScore
; Purpose : Add 16-bit points to 32-bit score (ADD/ADC), clamped at 999,999.
; Inputs  : Stack [bp+4] = points (word)
; Outputs : score_lo, score_hi
; Changes : None
AddScore:
        push    bp
        mov     bp,sp
        push    ax
        mov     ax,[bp+4]
        add     [score_lo],ax
        adc     word [score_hi],0
        cmp     word [score_hi],MAX_SCORE_HI
        jb      .done
        ja      .clamp
        cmp     word [score_lo],MAX_SCORE_LO
        jbe     .done
.clamp:
        mov     word [score_hi],MAX_SCORE_HI
        mov     word [score_lo],MAX_SCORE_LO
.done:
        pop     ax
        pop     bp
        ret     2

; Name    : DrawCharXY
; Purpose : Plot 8x8 (scale 1) or 16x16 (scale 2) ASCII glyph into frame buffer.
; Inputs  : Stack [bp+12]=x, [bp+10]=y, [bp+8]=char, [bp+6]=color, [bp+4]=scale
; Outputs : Frame buffer
; Changes : None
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

        mov     cx,[bp+4]
        mov     ax,8
        cmp     cx,2
        jne     .dim_ok
        mov     ax,16
.dim_ok:
        mov     bx,[bp+12]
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
        mov     bx,[bp+10]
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
        mov     al,[bp+8]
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

        mov     di,bx
        shl     di,8
        shl     bx,6
        add     di,bx
        add     di,[bp+12]
        mov     es,[fb_seg]

        mov     dl,[bp+6]
        mov     dh,dl
        mov     bl,8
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

; Name    : DrawTextShadow
; Purpose : Draw zero-terminated ASCII string at (x,y) with 1px black drop shadow.
; Inputs  : Stack [bp+10]=x, [bp+8]=y, [bp+6]=str_ptr, [bp+4]=color
; Outputs : Frame buffer
; Changes : None
DrawTextShadow:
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
        inc     dx
        push    dx
        mov     dx,bx
        inc     dx
        push    dx
        push    cx
        push    word C_BLACK
        push    word 1
        call    DrawCharXY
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

; Name    : DrawBigTextShadow
; Purpose : Draw 2x scaled (16x16) ASCII banner string with 2px shadow.
; Inputs  : Stack [bp+10]=x, [bp+8]=y, [bp+6]=str_ptr, [bp+4]=color
; Outputs : Frame buffer
; Changes : None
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

; Name    : DrawNumberShadow
; Purpose : Draw 16-bit zero-padded decimal number via repeated division by 10.
; Inputs  : Stack [bp+12]=x, [bp+10]=y, [bp+8]=value, [bp+6]=digits, [bp+4]=color
; Outputs : Frame buffer
; Changes : None
DrawNumberShadow:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        mov     ax,[bp+8]
        mov     cx,[bp+6]
        mov     di,cx
        mov     bx,10
.split:
        xor     dx,dx
        div     bx
        push    dx
        loop    .split
        mov     cx,di
        mov     ax,[bp+12]
        mov     bx,[bp+10]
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

; Name    : DrawNumber32Shadow
; Purpose : Draw 32-bit zero-padded decimal number via 32-bit div by 10 (stack digits).
; Inputs  : Stack [bp+14]=x,[bp+12]=y,[bp+10]=lo,[bp+8]=hi,[bp+6]=digits,[bp+4]=color
; Outputs : Frame buffer
; Changes : None
DrawNumber32Shadow:
        push    bp
        mov     bp,sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di

        mov     si,[bp+10]              ; low word
        mov     di,[bp+8]               ; high word
        mov     cx,[bp+6]               ; digits
        mov     bx,10
.split32:
        xor     dx,dx
        mov     ax,di
        div     bx
        mov     di,ax                   ; new hi
        mov     ax,si
        div     bx
        mov     si,ax                   ; new lo
        push    dx                      ; remainder digit
        loop    .split32

        mov     cx,[bp+6]               ; digit count
        mov     ax,[bp+14]              ; x
        mov     bx,[bp+12]              ; y
.show32:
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
        loop    .show32

        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret     12

; Name    : DrawHUD
; Purpose : Draw top 16-px HUD: SCORE, COINS, WORLD 1-1, TIME, LIVES, HEALTH (2 hearts).
; Inputs  : score_lo/hi, coin_count, time_left, lives, form
; Outputs : Frame buffer
; Changes : None
DrawHUD:
        push    ax
        ; SCORE (x=6)
        push    word 6
        push    word 1
        push    word str_hud_score
        push    word C_WHITE
        call    DrawTextShadow
        push    word 6
        push    word 9
        push    word [score_lo]
        push    word [score_hi]
        push    word 6
        push    word C_YELLOW
        call    DrawNumber32Shadow

        ; COINS (x=64)
        push    word 64
        push    word 1
        push    word str_hud_coins
        push    word C_WHITE
        call    DrawTextShadow
        push    word 64
        push    word 9
        push    word str_x_prefix
        push    word C_YELLOW
        call    DrawTextShadow
        push    word 72
        push    word 9
        push    word [coin_count]
        push    word 2
        push    word C_YELLOW
        call    DrawNumberShadow

        ; WORLD 1-1 (x=112)
        push    word 112
        push    word 1
        push    word str_hud_world
        push    word C_WHITE
        call    DrawTextShadow
        push    word 116
        push    word 9
        push    word str_world_1_1
        push    word C_CYAN
        call    DrawTextShadow

        ; TIME (x=162)
        push    word 162
        push    word 1
        push    word str_hud_time
        push    word C_WHITE
        call    DrawTextShadow
        push    word 166
        push    word 9
        push    word [time_left]
        push    word 3
        push    word C_LGREEN
        call    DrawNumberShadow

        ; LIVES (x=204)
        push    word 204
        push    word 1
        push    word str_hud_lives
        push    word C_WHITE
        call    DrawTextShadow
        push    word 208
        push    word 9
        push    word str_x_prefix
        push    word C_WHITE
        call    DrawTextShadow
        mov     al,[lives]
        xor     ah,ah
        push    word 216
        push    word 9
        push    ax
        push    word 2
        push    word C_WHITE
        call    DrawNumberShadow

        ; HEALTH: 2 hearts (Small = 1 filled + 1 empty; Super = 2 filled)
        push    word 256
        push    word 1
        push    word str_hud_health
        push    word C_WHITE
        call    DrawTextShadow
        push    word 260
        push    word 7
        push    word spr_heart
        push    word 0
        call    DrawSprite
        push    word 278
        push    word 7
        cmp     byte [form],0
        je      .empty_h2
        push    word spr_heart
        jmp     .draw_h2
.empty_h2:
        push    word spr_heart_empty
.draw_h2:
        push    word 0
        call    DrawSprite
        pop     ax
        ret

; Name    : DrawPauseBanner
; Purpose : Draw centered PAUSED overlay box.
; Inputs  : None
; Outputs : Frame buffer
; Changes : None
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
;                       MENU & END SCREEN FRAMES
; ============================================================================

; Name    : DrawTitleFrame
; Purpose : Draw scenic Title screen with Up/Down selectable START GAME and EXIT.
; Inputs  : menu_sel, anim_global
; Outputs : Frame buffer
; Changes : None
DrawTitleFrame:
        push    ax
        call    ClearFrame
        call    DrawClouds
        push    word 12
        call    DrawHillWorld
        push    word 210
        call    DrawBushWorld
        call    DrawGround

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

        ; Title Card
        push    word 22
        push    word 14
        push    word 276
        push    word 54
        push    word C_DARK_BG
        push    word C_OUTLINE
        push    word C_YELLOW
        call    DrawPanelBox
        push    word 72
        push    word 22
        push    word str_title_main
        push    word C_RED
        call    DrawBigTextShadow
        push    word 76
        push    word 48
        push    word str_title_sub
        push    word C_CYAN
        call    DrawTextShadow

        ; Menu Box: START GAME / EXIT
        push    word 88
        push    word 76
        push    word 144
        push    word 48
        push    word C_DARK_BG
        push    word C_OUTLINE
        push    word C_WHITE
        call    DrawPanelBox

        cmp     byte [menu_sel],0
        jne     .sel_exit
        push    word 100
        push    word 86
        push    word str_menu_arrow
        push    word C_YELLOW
        call    DrawTextShadow
        push    word 116
        push    word 86
        push    word str_menu_start
        push    word C_YELLOW
        call    DrawTextShadow
        push    word 116
        push    word 104
        push    word str_menu_exit
        push    word C_WHITE
        call    DrawTextShadow
        jmp     .menu_done
.sel_exit:
        push    word 116
        push    word 86
        push    word str_menu_start
        push    word C_WHITE
        call    DrawTextShadow
        push    word 100
        push    word 104
        push    word str_menu_arrow
        push    word C_YELLOW
        call    DrawTextShadow
        push    word 116
        push    word 104
        push    word str_menu_exit
        push    word C_YELLOW
        call    DrawTextShadow
.menu_done:
        push    word 24
        push    word 192
        push    word str_controls_bar
        push    word C_WHITE
        call    DrawTextShadow
        pop     ax
        ret

; Name    : DrawLifeLostFrame
; Purpose : Draw Life-Lost screen showing WORLD 1-1, Mario icon, lives left, score.
; Inputs  : lives, score_lo/hi
; Outputs : Frame buffer
; Changes : None
DrawLifeLostFrame:
        push    ax
        mov     al,C_BLACK
        call    ClearBufferColor
        push    word 28
        push    word 24
        push    word 264
        push    word 152
        push    word C_DARK_BG
        push    word C_RED
        push    word C_YELLOW
        call    DrawPanelBox

        push    word 88
        push    word 40
        push    word str_world_banner
        push    word C_WHITE
        call    DrawBigTextShadow

        push    word 104
        push    word 84
        push    word spr_small_stand
        push    word 0
        call    DrawSprite
        push    word 136
        push    word 88
        push    word str_x_prefix
        push    word C_WHITE
        call    DrawTextShadow
        mov     al,[lives]
        xor     ah,ah
        push    word 156
        push    word 88
        push    ax
        push    word 2
        push    word C_YELLOW
        call    DrawNumberShadow

        push    word 112
        push    word 118
        push    word str_lives_left_msg
        push    word C_YELLOW
        call    DrawTextShadow

        push    word 68
        push    word 144
        push    word str_score_ach
        push    word C_WHITE
        call    DrawTextShadow
        push    word 212
        push    word 144
        push    word [score_lo]
        push    word [score_hi]
        push    word 6
        push    word C_CYAN
        call    DrawNumber32Shadow
        pop     ax
        ret

; Name    : DrawGameOverFrame
; Purpose : Draw Game Over screen with final 32-bit score, coins, and Enter prompt.
; Inputs  : score_lo/hi, coin_count
; Outputs : Frame buffer
; Changes : None
DrawGameOverFrame:
        push    ax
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

        push    word 88
        push    word 32
        push    word str_gameover_big
        push    word C_RED
        call    DrawBigTextShadow

        push    word 52
        push    word 74
        push    word str_lives_rem
        push    word C_WHITE
        call    DrawTextShadow
        push    word 208
        push    word 74
        push    word 0
        push    word 2
        push    word C_RED
        call    DrawNumberShadow

        push    word 52
        push    word 98
        push    word str_score_ach
        push    word C_WHITE
        call    DrawTextShadow
        push    word 208
        push    word 98
        push    word [score_lo]
        push    word [score_hi]
        push    word 6
        push    word C_YELLOW
        call    DrawNumber32Shadow

        push    word 52
        push    word 122
        push    word str_coins_col
        push    word C_WHITE
        call    DrawTextShadow
        push    word 208
        push    word 122
        push    word [coin_count]
        push    word 2
        push    word C_YELLOW
        call    DrawNumberShadow

        test    word [anim_global],16
        jnz     .skip_p
        push    word 76
        push    word 158
        push    word str_press_enter_title
        push    word C_LGREEN
        call    DrawTextShadow
.skip_p:
        pop     ax
        ret

; Name    : DrawLevelCompleteFrame
; Purpose : Draw Level Complete screen with base score, coins, time bonus, final score.
; Inputs  : base_score_lo/hi, coin_count, time_bonus, score_lo/hi, lives
; Outputs : Frame buffer
; Changes : None
DrawLevelCompleteFrame:
        push    ax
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
        push    word [base_score_lo]
        push    word [base_score_hi]
        push    word 6
        push    word C_WHITE
        call    DrawNumber32Shadow

        push    word 44
        push    word 86
        push    word str_coins_col
        push    word C_WHITE
        call    DrawTextShadow
        push    word 206
        push    word 86
        push    word [coin_count]
        push    word 2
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
        push    word [score_lo]
        push    word [score_hi]
        push    word 6
        push    word C_YELLOW
        call    DrawNumber32Shadow

        test    word [anim_global],16
        jnz     .skip_p
        push    word 76
        push    word 160
        push    word str_press_enter_title
        push    word C_CYAN
        call    DrawTextShadow
.skip_p:
        pop     ax
        ret

; ============================================================================
;                                   DATA
; ============================================================================
msg_no_memory   db  'Not enough free memory for the frame buffer.',13,10,'$'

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

game_state      db  STATE_TITLE
menu_sel        db  0
death_timer     db  0
life_timer      db  0
win_timer       db  0

state_table:
        dw  StateTitle
        dw  StatePlaying
        dw  StatePaused
        dw  StateDying
        dw  StateLifeLost
        dw  StateWinSequence
        dw  StateLevelComplete
        dw  StateGameOver
        dw  StateExit

music_enabled   db  0
note_index      dw  0
note_timer      dw  0
sfx_active      db  0
sfx_ptr         dw  0
sfx_timer       dw  0

key_state       times 128 db 0
p_latch         db  0
s_latch         db  0
h_latch         db  0
t_latch         db  0
c_latch         db  0
esc_latch       db  0
up_latch        db  0
down_latch      db  0
enter_latch     db  0
jump_latch      db  0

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

stomp_chain_table dw 100,200,400,500,800,1000,2000,4000,5000,8000

enemy_x         times ENEMY_COUNT dw 0
enemy_y         times ENEMY_COUNT dw 0
enemy_left      times ENEMY_COUNT dw 0
enemy_right     times ENEMY_COUNT dw 0
enemy_dir       times ENEMY_COUNT db 0
enemy_state     times ENEMY_COUNT db 0
enemy_anim      times ENEMY_COUNT db 0
enemy_type      times ENEMY_COUNT db 0
enemy_timer     times ENEMY_COUNT db 0
enemy_awake     times ENEMY_COUNT db 0
active_enemy_cnt db 0
tmp_w1          dw  0

brick_alive     times BRICK_COUNT db 1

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

score_lo        dw  0
score_hi        dw  0
base_score_lo   dw  0
base_score_hi   dw  0
coin_count      dw  0
time_left       dw  0
time_tick       db  0
time_bonus      dw  0

foot_probe_offsets db 2, 13

; ---- UI Strings ------------------------------------------------------------
str_hud_score         db 'SCORE',0
str_hud_coins         db 'COINS',0
str_hud_world         db 'WORLD',0
str_world_1_1         db '1-1',0
str_hud_time          db 'TIME',0
str_hud_lives         db 'LIVES',0
str_hud_health        db 'HEALTH',0
str_x_prefix          db 'X',0
str_paused            db 'PAUSED',0

str_title_main        db 'SUPER MARIO',0
str_title_sub         db '32-PAGE RETRO EDITION',0
str_menu_arrow        db '>',0
str_menu_start        db 'START GAME',0
str_menu_exit         db 'EXIT',0
str_controls_bar      db 'ARROWS:MOVE  SHIFT:RUN  SPACE:JUMP',0

str_world_banner      db 'WORLD 1-1',0
str_lives_left_msg    db 'LIVES LEFT',0
str_gameover_big      db 'GAME OVER',0
str_victory_big       db 'VICTORY!',0
str_all_32_clear      db 'ALL 32 PAGES CLEARED!',0
str_lives_rem         db 'REMAINING LIVES :',0
str_score_ach         db 'SCORE ACHIEVED  :',0
str_coins_col         db 'COINS COLLECTED :',0
str_base_score        db 'BASE SCORE      :',0
str_time_bonus_lbl    db 'TIME BONUS      :',0
str_final_score_lbl   db 'FINAL SCORE     :',0
str_press_enter_title db 'PRESS ENTER FOR TITLE',0

; ---- 26-color Palette ------------------------------------------------------
palette_table:
        db   0, 0, 0
        db  20,40,63
        db  63, 6, 4
        db  63,48,36
        db   4,22,63
        db  38,18, 2
        db  63,56, 4
        db   4,46, 6
        db  52,20, 4
        db  63,63,63
        db  26,63,18
        db   2, 2, 4
        db  44,56,63
        db   2,28, 4
        db   0,18, 2
        db  61,35,14
        db  26, 9, 2
        db  56,36, 0
        db   4, 6,18
        db  44, 2, 4
        db  40, 8,56
        db  60,14,48
        db  10,58,63
        db  14,32,62
        db  36,38,42
        db  20,22,26

; ---- Sound Effects & Mario Theme -------------------------------------------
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

music_melody:
        dw  N_E5, DUR(2),  N_RST, 1
        dw  N_E5, DUR(2),  N_RST, DUR(2)
        dw  N_E5, DUR(2),  N_RST, DUR(2)
        dw  N_C5, DUR(2),  N_RST, 1
        dw  N_E5, DUR(3),  N_RST, 1
        dw  N_G5, DUR(4),  N_RST, DUR(4)
        dw  N_G4, DUR(4),  N_RST, DUR(4)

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

; ---- 8x8 Font (' ' 32 .. 'Z' 90) ------------------------------------------
font_glyphs:
        db  000h,000h,000h,000h,000h,000h,000h,000h   ; ' '
        db  020h,020h,020h,020h,020h,000h,020h,000h   ; '!'
        db  000h,000h,000h,000h,000h,000h,000h,000h   ; '"'
        db  050h,0F8h,050h,050h,0F8h,050h,000h,000h   ; '#'
        db  020h,078h,0A0h,070h,028h,0F0h,020h,000h   ; '$'
        db  0C8h,0C8h,010h,020h,040h,098h,098h,000h   ; '%'
        db  040h,0A0h,0A0h,040h,0A8h,090h,068h,000h   ; '&'
        db  020h,020h,040h,000h,000h,000h,000h,000h   ; '''
        db  010h,020h,040h,040h,040h,020h,010h,000h   ; '('
        db  040h,020h,010h,010h,010h,020h,040h,000h   ; ')'
        db  020h,0A8h,070h,020h,070h,0A8h,020h,000h   ; '*'
        db  000h,020h,020h,0F8h,020h,020h,000h,000h   ; '+'
        db  000h,000h,000h,000h,000h,020h,040h,000h   ; ','
        db  000h,000h,000h,0F8h,000h,000h,000h,000h   ; '-'
        db  000h,000h,000h,000h,000h,060h,060h,000h   ; '.'
        db  008h,010h,020h,040h,080h,000h,000h,000h   ; '/'
        db  070h,088h,098h,0A8h,0C8h,088h,070h,000h   ; '0'
        db  020h,060h,020h,020h,020h,020h,070h,000h   ; '1'
        db  070h,088h,008h,010h,020h,040h,0F8h,000h   ; '2'
        db  070h,088h,008h,030h,008h,088h,070h,000h   ; '3'
        db  010h,030h,050h,090h,0F8h,010h,010h,000h   ; '4'
        db  0F8h,080h,0F0h,008h,008h,088h,070h,000h   ; '5'
        db  030h,040h,080h,0F0h,088h,088h,070h,000h   ; '6'
        db  0F8h,008h,010h,020h,040h,040h,040h,000h   ; '7'
        db  070h,088h,088h,070h,088h,088h,070h,000h   ; '8'
        db  070h,088h,088h,078h,008h,010h,060h,000h   ; '9'
        db  000h,060h,060h,000h,060h,060h,000h,000h   ; ':'
        db  000h,060h,060h,000h,060h,020h,040h,000h   ; ';'
        db  010h,020h,040h,080h,040h,020h,010h,000h   ; '<'
        db  000h,000h,0F8h,000h,0F8h,000h,000h,000h   ; '='
        db  040h,020h,010h,008h,010h,020h,040h,000h   ; '>'
        db  070h,088h,008h,010h,020h,000h,020h,000h   ; '?'
        db  070h,088h,0B8h,0A8h,0B8h,080h,070h,000h   ; '@'
        db  070h,088h,088h,0F8h,088h,088h,088h,000h   ; 'A'
        db  0F0h,088h,088h,0F0h,088h,088h,0F0h,000h   ; 'B'
        db  070h,088h,080h,080h,080h,088h,070h,000h   ; 'C'
        db  0E0h,090h,088h,088h,088h,090h,0E0h,000h   ; 'D'
        db  0F8h,080h,080h,0F0h,080h,080h,0F8h,000h   ; 'E'
        db  0F8h,080h,080h,0F0h,080h,080h,080h,000h   ; 'F'
        db  070h,088h,080h,0B8h,088h,088h,078h,000h   ; 'G'
        db  088h,088h,088h,0F8h,088h,088h,088h,000h   ; 'H'
        db  070h,020h,020h,020h,020h,020h,070h,000h   ; 'I'
        db  038h,010h,010h,010h,090h,090h,060h,000h   ; 'J'
        db  088h,090h,0A0h,0C0h,0A0h,090h,088h,000h   ; 'K'
        db  080h,080h,080h,080h,080h,080h,0F8h,000h   ; 'L'
        db  088h,0D8h,0A8h,0A8h,088h,088h,088h,000h   ; 'M'
        db  088h,0C8h,0C8h,0A8h,098h,098h,088h,000h   ; 'N'
        db  070h,088h,088h,088h,088h,088h,070h,000h   ; 'O'
        db  0F0h,088h,088h,0F0h,080h,080h,080h,000h   ; 'P'
        db  070h,088h,088h,088h,0A8h,090h,068h,000h   ; 'Q'
        db  0F0h,088h,088h,0F0h,0A0h,090h,088h,000h   ; 'R'
        db  078h,080h,080h,070h,008h,008h,0F0h,000h   ; 'S'
        db  0F8h,020h,020h,020h,020h,020h,020h,000h   ; 'T'
        db  088h,088h,088h,088h,088h,088h,070h,000h   ; 'U'
        db  088h,088h,088h,088h,050h,050h,020h,000h   ; 'V'
        db  088h,088h,088h,0A8h,0A8h,0D8h,088h,000h   ; 'W'
        db  088h,088h,050h,020h,050h,088h,088h,000h   ; 'X'
        db  088h,088h,050h,020h,020h,020h,020h,000h   ; 'Y'
        db  0F8h,008h,010h,020h,040h,080h,0F8h,000h   ; 'Z'

; ============================================================================
;                       16x16 TILES & SPRITES
; ============================================================================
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

tile_brick_wall:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db k,z,z,z,z,z,z,z,z,z,z,z,z,z,q,k
        db k,z,w,w,w,w,w,w,w,w,w,w,w,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,w,z,z,z,z,z,z,z,z,z,z,q,q,k
        db k,z,q,q,q,q,q,q,q,q,q,q,q,q,q,k
        db k,q,q,q,q,q,q,q,q,q,q,q,q,q,q,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

; Distinct red-brown staggered brick tile for breakable bricks
tile_breakable_brick:
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db l,l,l,l,l,l,l,k,l,l,l,l,l,l,l,k
        db r,o,o,o,o,o,r,k,r,o,o,o,o,o,r,k
        db r,o,o,o,o,o,r,k,r,o,o,o,o,o,r,k
        db r,o,o,o,o,o,r,k,r,o,o,o,o,o,r,k
        db r,o,o,o,o,o,r,k,r,o,o,o,o,o,r,k
        db d,d,d,d,d,d,d,k,d,d,d,d,d,d,d,k
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k
        db l,l,l,k,l,l,l,l,l,l,l,k,l,l,l,l
        db r,o,o,k,r,o,o,o,o,o,r,k,r,o,o,r
        db r,o,o,k,r,o,o,o,o,o,r,k,r,o,o,r
        db r,o,o,k,r,o,o,o,o,o,r,k,r,o,o,r
        db r,o,o,k,r,o,o,o,o,o,r,k,r,o,o,r
        db d,d,d,k,d,d,d,d,d,d,d,k,d,d,d,d
        db d,d,d,k,d,d,d,d,d,d,d,k,d,d,d,d
        db k,k,k,k,k,k,k,k,k,k,k,k,k,k,k,k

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

spr_goomba_flat:
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,k,k,k,k,k,k,k,k,k,k,k,k,_,_
        db _,k,n,n,w,k,n,n,n,n,k,w,n,n,k,_
        db k,n,n,n,n,n,n,n,n,n,n,n,n,n,n,k
        db _,k,k,s,s,s,s,s,s,s,s,s,s,k,k,_
        db _,k,n,n,k,_,_,_,_,_,_,k,n,n,k,_
        db _,_,k,k,_,_,_,_,_,_,_,_,k,k,_,_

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

; Original 16x16 Koopa Troopa sprite (faces right; mirrored for left)
spr_koopa:
        db _,_,_,_,_,_,_,_,k,k,k,k,_,_,_,_
        db _,_,_,_,_,_,_,k,y,y,y,y,k,_,_,_
        db _,_,_,_,_,_,_,k,y,w,k,y,k,_,_,_
        db _,_,_,_,_,_,_,k,y,y,y,y,k,_,_,_
        db _,_,_,_,k,k,k,k,y,y,k,k,_,_,_,_
        db _,_,_,k,g,g,e,e,k,y,k,_,_,_,_,_
        db _,_,k,g,e,e,g,g,g,k,_,_,_,_,_,_
        db _,k,g,e,g,g,e,g,g,g,k,_,_,_,_,_
        db _,k,g,g,g,e,g,g,g,w,k,_,_,_,_,_
        db _,k,w,w,w,w,w,w,w,w,k,_,_,_,_,_
        db _,_,k,y,y,w,w,y,y,k,_,_,_,_,_,_
        db _,_,k,y,y,y,y,y,y,k,_,_,_,_,_,_
        db _,_,_,k,y,y,_,k,y,k,_,_,_,_,_,_
        db _,_,_,k,y,y,k,_,k,y,y,k,_,_,_,_
        db _,_,k,n,n,n,k,_,k,n,n,n,k,_,_,_
        db _,_,k,k,k,k,k,_,k,k,k,k,k,_,_,_

; Original 16x16 Koopa Shell sprite
spr_shell:
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,_,_,k,k,k,k,k,k,_,_,_,_,_
        db _,_,_,k,k,g,e,e,g,g,g,k,k,_,_,_
        db _,_,k,g,e,e,g,g,e,e,g,g,g,k,_,_
        db _,k,g,e,g,g,g,g,g,g,g,g,g,g,k,_
        db _,k,g,g,g,g,e,g,g,e,g,g,g,g,k,_
        db k,w,w,g,g,g,g,g,g,g,g,g,g,w,w,k
        db k,w,k,w,w,w,w,w,w,w,w,w,w,k,w,k
        db k,w,w,w,w,w,w,w,w,w,w,w,w,w,w,k
        db _,k,w,w,w,w,w,w,w,w,w,w,w,w,k,_
        db _,_,k,k,w,w,w,w,w,w,w,w,k,k,_,_
        db _,_,_,_,k,k,k,k,k,k,k,k,_,_,_,_
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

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

spr_heart_empty:
        db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
        db _,_,_,k,k,k,_,_,_,k,k,k,_,_,_,_
        db _,_,k,q,q,q,k,_,k,q,q,q,k,_,_,_
        db _,k,q,q,q,q,q,k,q,q,q,q,q,k,_,_
        db _,k,q,q,q,q,q,q,q,q,q,q,q,k,_,_
        db _,k,q,q,q,q,q,q,q,q,q,q,q,k,_,_
        db _,_,k,q,q,q,q,q,q,q,q,q,k,_,_,_
        db _,_,_,k,q,q,q,q,q,q,q,k,_,_,_,_
        db _,_,_,_,k,q,q,q,q,q,k,_,_,_,_,_
        db _,_,_,_,_,k,q,q,q,k,_,_,_,_,_,_
        db _,_,_,_,_,_,k,q,k,_,_,_,_,_,_,_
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

brick_x:
        dw  160,192,208,624,640,656,1456,1472,1504,1968,2008,2024,2624,2640,2672
        dw  3584,3616,3632,4544,4560,4592,6544,6560,6592,8832,8848,8880,9824,9840,9872
brick_y:
        dw  96,96,96,96,96,96,96,96,96,80,80,80,80,80,80
        dw  96,96,96,80,80,80,80,80,80,96,96,96,80,80,80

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
; Types: 0=Goomba, 1=Dark Creeper, 2=Koopa Troopa (8 Koopas spread across level)
enemy_start_type:
        db  0,0,0,2,0,0,0,0,0,2,1,0,0,1,0,0,2,1,1,0
        db  1,0,2,0,1,0,1,1,0,2,1,1,0,0,1,1,0,2,1,1
        db  0,1,0,2,1,1,0,0,1,1,1,2,1,0,1,1,0,1,1,1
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
