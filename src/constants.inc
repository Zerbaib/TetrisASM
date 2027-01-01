# Shared constants. Included by every source file.
.intel_syntax noprefix

# Controller bits, same layout as the NES.
.equ BTN_A,      0x80
.equ BTN_B,      0x40
.equ BTN_SELECT, 0x20
.equ BTN_START,  0x10
.equ BTN_UP,     0x08
.equ BTN_DOWN,   0x04
.equ BTN_LEFT,   0x02
.equ BTN_RIGHT,  0x01

# NTSC timing.
.equ DAS_DELAY,           16
.equ DAS_RELOAD,          10
.equ INITIAL_AUTOREPEAT_Y, 0xA0
.equ KILLSCREEN_LEVEL,    29
.equ SUPER_KILLSCREEN_LEVEL, 39

# Playfield tiles.
.equ TILE_WHITE,   0x7B
.equ TILE_LIGHT,   0x7C
.equ TILE_DARK,    0x7D
.equ TILE_CURTAIN, 0x4F
.equ TILE_EMPTY,   0xEF
.equ TILE_CLEARED, 0xFF

.equ PIECE_HIDDEN, 0x13
.equ FIELD_ROWS,   20
.equ FIELD_COLS,   10
.equ ROWS_DONE,    0x20            # vram_row value once the field is redrawn

# play_state values.
.equ PS_ENDED,     0
.equ PS_ACTIVE,    1
.equ PS_LOCK,      2
.equ PS_ROWS,      3
.equ PS_CLEARING,  4
.equ PS_STATS,     5
.equ PS_SPAWN,     8
.equ PS_CURTAIN,   10

# game_mode values.
.equ MODE_TITLE,   0
.equ MODE_MENU,    1
.equ MODE_PLAY,    2
.equ MODE_PAUSED,  3

# Sound effect ids.
.equ SFX_CURSOR,   1
.equ SFX_SELECT,   2
.equ SFX_SHIFT,    3
.equ SFX_TETRIS,   4
.equ SFX_ROTATE,   5
.equ SFX_LEVEL,    6
.equ SFX_LOCK,     7
.equ SFX_PAUSE,    8
.equ SFX_FLASH,    9
.equ SFX_ROW,      10
.equ SFX_GAMEOVER, 11

# Video and audio.
.equ SCREEN_W,     256
.equ SCREEN_H,     240
.equ SAMPLE_RATE,  44100

# Exported variable in .bss.
.macro VAR name, size=1
    .globl \name
    .type \name, @object
    .size \name, \size
\name:
    .skip \size
.endm

# Exported function.
.macro FUNC name
    .globl \name
    .type \name, @function
\name:
.endm
