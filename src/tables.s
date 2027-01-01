.include "constants.inc"

# Piece and timing tables. Orientation ids follow the NES game:
#   0-3 T, 4-7 J, 8-9 Z, 10 O, 11-12 S, 13-16 L, 17-18 I, 19 hidden.

.section .rodata

# Four (row offset, tile, column offset) triples per orientation.
.globl orientation_table
orientation_table:
    .byte  0, TILE_WHITE, -1,  0, TILE_WHITE,  0,  0, TILE_WHITE,  1, -1, TILE_WHITE,  0   # T up
    .byte -1, TILE_WHITE,  0,  0, TILE_WHITE,  0,  0, TILE_WHITE,  1,  1, TILE_WHITE,  0   # T right
    .byte  0, TILE_WHITE, -1,  0, TILE_WHITE,  0,  0, TILE_WHITE,  1,  1, TILE_WHITE,  0   # T down (spawn)
    .byte -1, TILE_WHITE,  0,  0, TILE_WHITE, -1,  0, TILE_WHITE,  0,  1, TILE_WHITE,  0   # T left
    .byte -1, TILE_DARK,   0,  0, TILE_DARK,   0,  1, TILE_DARK,  -1,  1, TILE_DARK,   0   # J left
    .byte -1, TILE_DARK,  -1,  0, TILE_DARK,  -1,  0, TILE_DARK,   0,  0, TILE_DARK,   1   # J up
    .byte -1, TILE_DARK,   0, -1, TILE_DARK,   1,  0, TILE_DARK,   0,  1, TILE_DARK,   0   # J right
    .byte  0, TILE_DARK,  -1,  0, TILE_DARK,   0,  0, TILE_DARK,   1,  1, TILE_DARK,   1   # J down (spawn)
    .byte  0, TILE_LIGHT, -1,  0, TILE_LIGHT,  0,  1, TILE_LIGHT,  0,  1, TILE_LIGHT,  1   # Z horizontal (spawn)
    .byte -1, TILE_LIGHT,  1,  0, TILE_LIGHT,  0,  0, TILE_LIGHT,  1,  1, TILE_LIGHT,  0   # Z vertical
    .byte  0, TILE_WHITE, -1,  0, TILE_WHITE,  0,  1, TILE_WHITE, -1,  1, TILE_WHITE,  0   # O (spawn)
    .byte  0, TILE_DARK,   0,  0, TILE_DARK,   1,  1, TILE_DARK,  -1,  1, TILE_DARK,   0   # S horizontal (spawn)
    .byte -1, TILE_DARK,   0,  0, TILE_DARK,   0,  0, TILE_DARK,   1,  1, TILE_DARK,   1   # S vertical
    .byte -1, TILE_LIGHT,  0,  0, TILE_LIGHT,  0,  1, TILE_LIGHT,  0,  1, TILE_LIGHT,  1   # L right
    .byte  0, TILE_LIGHT, -1,  0, TILE_LIGHT,  0,  0, TILE_LIGHT,  1,  1, TILE_LIGHT, -1   # L down (spawn)
    .byte -1, TILE_LIGHT, -1, -1, TILE_LIGHT,  0,  0, TILE_LIGHT,  0,  1, TILE_LIGHT,  0   # L left
    .byte -1, TILE_LIGHT,  1,  0, TILE_LIGHT, -1,  0, TILE_LIGHT,  0,  0, TILE_LIGHT,  1   # L up
    .byte -2, TILE_WHITE,  0, -1, TILE_WHITE,  0,  0, TILE_WHITE,  0,  1, TILE_WHITE,  0   # I vertical
    .byte  0, TILE_WHITE, -2,  0, TILE_WHITE, -1,  0, TILE_WHITE,  0,  0, TILE_WHITE,  1   # I horizontal (spawn)
    .byte  0, TILE_CLEARED, 0, 0, TILE_CLEARED, 0, 0, TILE_CLEARED, 0, 0, TILE_CLEARED, 0  # hidden

# (counter-clockwise, clockwise) result per orientation.
.globl rotation_table
rotation_table:
    .byte 3, 1,  0, 2,  1, 3,  2, 0                 # T
    .byte 7, 5,  4, 6,  5, 7,  6, 4                 # J
    .byte 9, 9,  8, 8                               # Z
    .byte 10, 10                                    # O
    .byte 12, 12,  11, 11                           # S
    .byte 16, 14,  13, 15,  14, 16,  15, 13         # L
    .byte 18, 18,  17, 17                           # I

# Spawn orientation per piece type (T, J, Z, O, S, L, I).
.globl spawn_table
spawn_table:
    .byte 2, 7, 8, 10, 11, 14, 18

# Piece type per orientation.
.globl type_table
type_table:
    .byte 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 4, 4, 5, 5, 5, 5, 6, 6

# NTSC frames per row for levels 0-28. Every level from 29 on uses 1.
.globl gravity_table
gravity_table:
    .byte 48, 43, 38, 33, 28, 23, 18, 13, 8, 6
    .byte 5, 5, 5, 4, 4, 4, 3, 3, 3
    .byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2

# BCD points per line clear (low byte, high byte), multiplied by level + 1.
.globl points_table
points_table:
    .byte 0x00, 0x00,  0x40, 0x00,  0x00, 0x01,  0x00, 0x03,  0x00, 0x12

.section .note.GNU-stack, "", @progbits
