.include "constants.inc"

# Software renderer: draws the whole 256x240 screen into an ARGB framebuffer.

.equ BLACK,  0xFF000000
.equ WHITE,  0xFFECEEEC
.equ GREY,   0xFF545454
.equ SHADE,  0xFF3C3C3C
.equ SILVER, 0xFF989698
.equ RED,    0xFFEC6A64
.equ CYAN,   0xFF38B4CC

.equ FIELD_X, 96
.equ FIELD_Y, 48
.equ STRIDE,  SCREEN_W * 4

.macro RECT x, y, w, h, color
    mov edi, \x
    mov esi, \y
    mov edx, \w
    mov ecx, \h
    mov r8d, \color
    call fill_rect
.endm

.macro BOX x, y, w, h
    mov edi, \x
    mov esi, \y
    mov edx, \w
    mov ecx, \h
    call draw_box
.endm

.macro TEXT x, y, string, color
    mov edi, \x
    mov esi, \y
    lea rdx, [rip + \string]
    mov ecx, \color
    call draw_text
.endm

.macro HEX x, y, digits, color
    mov edi, \x
    mov esi, \y
    mov ecx, \digits
    mov r8d, \color
    call draw_hex
.endm

.bss
.balign 16
VAR framebuffer, (SCREEN_W*SCREEN_H*4)
VAR tile_light, 4                   # level colours
VAR tile_dark, 4

.text

# void render_frame(void)
FUNC render_frame
    push rbx
    call set_level_colors
    movzx eax, byte ptr [rip + game_mode]
    lea rdx, [rip + screen_table]
    movsxd rax, dword ptr [rdx + rax * 4]
    add rax, rdx
    call rax
    pop rbx
    ret

# fill_rect(edi x, esi y, edx w, ecx h, r8d color)
fill_rect:
    shl esi, 8
    add esi, edi
    lea r9, [rip + framebuffer]
    lea r9, [r9 + rsi * 4]
    mov eax, r8d
    mov esi, ecx
1:  mov rdi, r9
    mov ecx, edx
    rep stosd
    add r9, STRIDE
    dec esi
    jnz 1b
    ret

# draw_box(edi x, esi y, edx w, ecx h): black panel with a two-tone frame.
draw_box:
    push rbx
    push rbp
    push r12
    push r13
    mov ebx, edi
    mov ebp, esi
    mov r12d, edx
    mov r13d, ecx
    mov r8d, WHITE
    call fill_rect
    lea edi, [rbx + 1]
    lea esi, [rbp + 1]
    lea edx, [r12 - 2]
    lea ecx, [r13 - 2]
    mov r8d, CYAN
    call fill_rect
    lea edi, [rbx + 3]
    lea esi, [rbp + 3]
    lea edx, [r12 - 6]
    lea ecx, [r13 - 6]
    mov r8d, BLACK
    call fill_rect
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

# draw_char(edi x, esi y, eax ascii, ecx color); keeps edi, esi and ecx.
draw_char:
    lea r9, [rip + font]
    lea r9, [r9 + rax * 8 - 32 * 8]
    mov eax, esi
    shl eax, 8
    add eax, edi
    lea r10, [rip + framebuffer]
    lea r10, [r10 + rax * 4]
    mov r11d, 8
1:  movzx eax, byte ptr [r9]
    shl eax, 24
    xor r8d, r8d
2:  add eax, eax
    jnc 3f
    mov [r10 + r8 * 4], ecx
3:  inc r8d
    test eax, eax
    jnz 2b
    inc r9
    add r10, STRIDE
    dec r11d
    jnz 1b
    ret

# draw_text(edi x, esi y, rdx zero-terminated string, ecx color)
draw_text:
1:  movzx eax, byte ptr [rdx]
    test eax, eax
    jz 2f
    call draw_char
    inc rdx
    add edi, 8
    jmp 1b
2:  ret

# draw_hex(edi x, esi y, edx value, ecx digits, r8d color). BCD prints as is.
draw_hex:
    push rbx
    push rbp
    mov ebp, edx
    mov ebx, ecx
    mov ecx, r8d
1:  dec ebx
    js 2f
    lea edx, [rbx * 4]
    xchg ecx, edx
    mov eax, ebp
    shr eax, cl
    mov ecx, edx
    and eax, 0x0F
    add eax, '0'
    cmp eax, '9'
    jbe 3f
    add eax, 'A' - '9' - 1
3:  call draw_char
    add edi, 8
    jmp 1b
2:  pop rbp
    pop rbx
    ret

# draw_tile(edi x, esi y, edx tile)
draw_tile:
    push rbx
    push rbp
    mov ebx, edi
    mov ebp, esi
    cmp edx, TILE_WHITE
    je .Ltile_white
    cmp edx, TILE_CURTAIN
    je .Ltile_curtain
    mov r8d, [rip + tile_light]
    cmp edx, TILE_LIGHT
    je .Ltile_solid
    mov r8d, [rip + tile_dark]
    cmp edx, TILE_DARK
    je .Ltile_solid
    jmp .Ltile_done                 # empty or cleared
.Ltile_solid:
    mov edx, 7
    mov ecx, 7
    call fill_rect
    lea edi, [rbx + 1]
    lea esi, [rbp + 1]
    RECT edi, esi, 2, 1, WHITE
    lea edi, [rbx + 1]
    lea esi, [rbp + 2]
    RECT edi, esi, 1, 1, WHITE
    jmp .Ltile_shine
.Ltile_white:
    RECT edi, esi, 7, 7, [rip + tile_dark]
    lea edi, [rbx + 1]
    lea esi, [rbp + 1]
    RECT edi, esi, 5, 5, WHITE
.Ltile_shine:
    RECT ebx, ebp, 1, 1, WHITE
    jmp .Ltile_done
.Ltile_curtain:
    RECT edi, esi, 8, 3, [rip + tile_light]
    lea esi, [rbp + 3]
    RECT ebx, esi, 8, 2, WHITE
    lea esi, [rbp + 5]
    RECT ebx, esi, 8, 2, [rip + tile_dark]
.Ltile_done:
    pop rbp
    pop rbx
    ret

# draw_piece(edi x, esi y, edx orientation): 8-pixel cells around the centre.
# Cells above the field are skipped.
draw_piece:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    mov r12d, edi
    mov r13d, esi
    imul edx, edx, 12
    lea rbx, [rip + orientation_table]
    add rbx, rdx
    mov ebp, 4
1:  movsx esi, byte ptr [rbx]
    lea esi, [r13 + rsi * 8]
    cmp esi, FIELD_Y
    jl 2f
    movsx edi, byte ptr [rbx + 2]
    lea edi, [r12 + rdi * 8]
    movzx edx, byte ptr [rbx + 1]
    call draw_tile
2:  add rbx, 3
    dec ebp
    jnz 1b
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

# draw_small_piece(edi x, esi y, edx orientation): 6-pixel cells for the stats.
draw_small_piece:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    mov r12d, edi
    mov r13d, esi
    imul edx, edx, 12
    lea rbx, [rip + orientation_table]
    add rbx, rdx
    mov ebp, 4
1:  movsx edi, byte ptr [rbx + 2]
    imul edi, edi, 6
    add edi, r12d
    movsx esi, byte ptr [rbx]
    imul esi, esi, 6
    add esi, r13d
    mov r14d, [rip + tile_light]
    mov al, [rbx + 1]
    cmp al, TILE_LIGHT
    je 2f
    mov r14d, [rip + tile_dark]
    cmp al, TILE_DARK
    je 2f
    mov r14d, WHITE
2:  RECT edi, esi, 5, 5, r14d
    add rbx, 3
    dec ebp
    jnz 1b
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

# The palette repeats every ten levels.
set_level_colors:
    movzx eax, byte ptr [rip + level_number]
    xor edx, edx
    mov ecx, 10
    div ecx
    lea rcx, [rip + level_colors]
    mov eax, [rcx + rdx * 8]
    mov [rip + tile_light], eax
    mov eax, [rcx + rdx * 8 + 4]
    mov [rip + tile_dark], eax
    ret

# clear_screen(r8d color)
clear_screen:
    RECT 0, 0, SCREEN_W, SCREEN_H, r8d
    ret

# Brick wall behind the panels. It flashes white during a tetris.
draw_wall:
    push rbx
    push rbp
    mov r8d, WHITE
    cmp byte ptr [rip + tetris_flash], 0
    jne 4f
    mov r8d, GREY
    call clear_screen
    xor ebp, ebp                    # y
1:  RECT 0, ebp, SCREEN_W, 1, SHADE
    mov ebx, ebp
    and ebx, 8                      # every other course is shifted
2:  RECT ebx, ebp, 1, 8, SHADE
    add ebx, 16
    cmp ebx, SCREEN_W
    jb 2b
    add ebp, 8
    cmp ebp, SCREEN_H
    jb 1b
    jmp 5f
4:  call clear_screen
5:  pop rbp
    pop rbx
    ret

screen_play:
    push rbx
    push rbp
    push r12
    call draw_wall

    BOX 88, 16, 96, 24
    movzx eax, byte ptr [rip + lines + 1]
    call to_bcd
    shl edx, 8
    mov dl, [rip + lines]
    mov ebx, edx
    cmp ebx, 0x1000
    jae 1f
    TEXT 100, 24, str_lines, WHITE
    mov edx, ebx
    HEX 148, 24, 3, WHITE
    jmp 2f
1:  TEXT 92, 24, str_lines, WHITE
    mov edx, ebx
    HEX 140, 24, 5, WHITE
2:

    BOX 92, 44, 88, 168
    xor ebx, ebx                    # cell index
    mov ebp, FIELD_Y                # y
1:  mov r12d, FIELD_X               # x
2:  lea rax, [rip + screen_field]
    movzx edx, byte ptr [rax + rbx]
    mov edi, r12d
    mov esi, ebp
    call draw_tile
    inc ebx
    add r12d, 8
    cmp r12d, FIELD_X + 80
    jb 2b
    add ebp, 8
    cmp ebp, FIELD_Y + 160
    jb 1b

    movzx edx, byte ptr [rip + current_piece]
    cmp edx, PIECE_HIDDEN
    je 3f
    movzx edi, byte ptr [rip + tetrimino_x]
    lea edi, [rdi * 8 + FIELD_X]
    movzx esi, byte ptr [rip + tetrimino_y]
    lea esi, [rsi * 8 + FIELD_Y]
    call draw_piece
3:
    BOX 184, 16, 70, 64
    TEXT 191, 24, str_top, WHITE
    mov edx, [rip + top_score]
    mov esi, 34
    call draw_score
    TEXT 191, 52, str_score, WHITE
    mov edx, [rip + score]
    mov esi, 62
    call draw_score

    BOX 184, 96, 48, 48
    TEXT 192, 103, str_next, WHITE
    cmp byte ptr [rip + hide_next], 0
    jne 4f
    movzx edx, byte ptr [rip + next_piece]
    mov edi, 204
    mov esi, 120
    lea eax, [rdi + 4]              # even-width pieces are centred differently
    cmp edx, 10
    cmove edi, eax
    cmp edx, 18
    cmove edi, eax
    lea eax, [rsi + 4]
    cmove esi, eax
    call draw_piece
4:
    BOX 184, 160, 56, 36
    TEXT 192, 168, str_level, WHITE
    movzx eax, byte ptr [rip + level_number]
    call to_bcd
    mov edi, 204
    mov ecx, 2
    cmp edx, 0x100
    jb 1f
    mov edi, 200
    inc ecx
1:  mov esi, 180
    mov r8d, WHITE
    call draw_hex

    BOX 8, 44, 76, 32
    call seed_enabled
    test eax, eax
    jnz 5f
    TEXT 22, 56, str_a_type, WHITE
    jmp 6f
5:  TEXT 30, 50, str_seed, WHITE
    call load_seed
    HEX 22, 61, 6, WHITE
6:
    BOX 8, 80, 76, 132
    TEXT 26, 87, str_stats, WHITE
    xor ebx, ebx
7:  lea rax, [rip + spawn_table]
    movzx edx, byte ptr [rax + rbx]
    mov ebp, ebx
    shl ebp, 4
    add ebp, 100
    mov edi, 28
    mov esi, ebp
    call draw_small_piece
    lea rax, [rip + piece_stats]
    movzx edx, word ptr [rax + rbx * 2]
    lea esi, [rbp + 2]
    HEX 52, esi, 3, RED
    inc ebx
    cmp ebx, 7
    jb 7b
    pop r12
    pop rbp
    pop rbx
    ret

# draw_score(edx BCD, esi y): seven digits like the CTWC cartridge, or eight
# from ten million on.
draw_score:
    mov edi, 191
    mov ecx, 7
    cmp edx, 0x10000000
    jb 1f
    mov edi, 187
    inc ecx
1:  mov r8d, WHITE
    jmp draw_hex

# As on the NES, pausing hides the whole board.
screen_paused:
    mov r8d, BLACK
    call clear_screen
    TEXT 108, 116, str_pause, WHITE
    ret

screen_title:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    call draw_wall
    BOX 12, 24, 232, 192
    # Logo: one 15-bit 3x5 bitmap per letter, drawn with level tiles.
    lea r12, [rip + logo]
    mov ebx, 34                     # x
1:  movzx r13d, word ptr [r12]
    xor ebp, ebp                    # bit index
2:  bt r13d, ebp
    jnc 3f
    mov eax, ebp
    xor edx, edx
    mov ecx, 3
    div ecx
    lea edi, [rbx + rdx * 8]
    lea esi, [rax * 8 + 48]
    movzx edx, byte ptr [r12 + 2]
    call draw_tile
3:  inc ebp
    cmp ebp, 15
    jb 2b
    add r12, 3
    add ebx, 33
    cmp ebx, 34 + 6 * 33
    jb 1b
    TEXT 88, 100, str_subtitle, CYAN
    test byte ptr [rip + frame_counter], 32
    jnz 4f
    TEXT 84, 124, str_press_start, WHITE
4:  TEXT 20, 148, str_help1, SILVER
    TEXT 20, 160, str_help2, SILVER
    TEXT 20, 172, str_help3, SILVER
    TEXT 20, 184, str_help4, SILVER
    TEXT 20, 196, str_help5, SILVER
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

screen_menu:
    push rbx
    push rbp
    push r12
    call draw_wall
    BOX 88, 16, 80, 24
    TEXT 104, 24, str_a_type, WHITE

    BOX 72, 52, 112, 60
    TEXT 108, 59, str_level, WHITE
    xor ebx, ebx
1:  mov eax, ebx
    xor edx, edx
    mov ecx, 5
    div ecx
    lea ebp, [rdx * 8]
    lea ebp, [rbp + rbp + 92]       # x
    shl eax, 4
    lea r12d, [rax + 74]            # y
    mov r8d, WHITE
    cmp bl, [rip + start_level]
    jne 2f
    call cursor_color
    lea edi, [rbp - 4]
    lea esi, [r12 - 3]
    RECT edi, esi, 14, 13, r8d
    mov r8d, BLACK
2:  mov edx, ebx
    HEX ebp, r12d, 1, r8d
    inc ebx
    cmp ebx, 10
    jb 1b

    BOX 72, 124, 112, 36
    TEXT 112, 131, str_seed, WHITE
    xor ebx, ebx
3:  lea ebp, [rbx * 8]
    lea ebp, [rbp + rbx * 4 + 94]
    mov r8d, WHITE
    cmp byte ptr [rip + menu_focus], 0
    je 4f
    cmp bl, [rip + seed_cursor]
    jne 4f
    mov r8d, CYAN
    lea edi, [rbp - 2]
    RECT edi, 143, 10, 11, r8d
    mov r8d, BLACK
4:  call load_seed
    mov ecx, 5
    sub ecx, ebx
    shl ecx, 2
    shr edx, cl
    HEX ebp, 145, 1, r8d
    inc ebx
    cmp ebx, 6
    jb 3b

    BOX 12, 172, 232, 56
    TEXT 20, 180, str_menu1, SILVER
    TEXT 20, 191, str_menu2, SILVER
    TEXT 20, 202, str_menu3, SILVER
    TEXT 20, 213, str_top, WHITE
    mov edx, [rip + top_score]
    HEX 52, 213, 8, WHITE
    pop r12
    pop rbp
    pop rbx
    ret

# r8d = colour of the level cursor: bright when it has the focus.
cursor_color:
    mov r8d, CYAN
    cmp byte ptr [rip + menu_focus], 0
    je 1f
    mov r8d, SILVER
1:  ret

# edx = seed as a 24-bit number
load_seed:
    mov edx, [rip + seed_input]
    bswap edx
    shr edx, 8
    ret

# eax = 0-255 -> edx = packed BCD
to_bcd:
    xor edx, edx
    mov ecx, 100
    div ecx
    mov r8d, eax
    shl r8d, 8
    mov eax, edx
    xor edx, edx
    mov ecx, 10
    div ecx
    shl eax, 4
    or edx, eax
    or edx, r8d
    ret

.section .rodata
.balign 4
screen_table:
    .long screen_title - screen_table
    .long screen_menu - screen_table
    .long screen_play - screen_table
    .long screen_paused - screen_table

# (light, dark) per level: the NES palette entries converted to RGB.
level_colors:
    .long 0xFF4C9AEC, 0xFF3032EC
    .long 0xFF74C400, 0xFF087C00
    .long 0xFFE454EC, 0xFF8814B0
    .long 0xFF4CD020, 0xFF3032EC
    .long 0xFF38CC6C, 0xFFA01464
    .long 0xFF787CEC, 0xFF38CC6C
    .long 0xFF545454, 0xFF982220
    .long 0xFF5C0030, 0xFF5C1EE4
    .long 0xFF982220, 0xFF3032EC
    .long 0xFFD48820, 0xFF982220

.macro LETTER bits, tile
    .word \bits
    .byte \tile
.endm
# Bit 0 is the top left cell, three cells per row.
logo:
    LETTER 0b010010010010111, TILE_LIGHT    # T
    LETTER 0b111001011001111, TILE_WHITE    # E
    LETTER 0b010010010010111, TILE_DARK     # T
    LETTER 0b101101011101111, TILE_LIGHT    # R
    LETTER 0b111010010010111, TILE_WHITE    # I
    LETTER 0b111100111001111, TILE_DARK     # S

str_lines:       .asciz "LINES-"
str_top:         .asciz "TOP"
str_score:       .asciz "SCORE"
str_next:        .asciz "NEXT"
str_level:       .asciz "LEVEL"
str_stats:       .asciz "STATS"
str_seed:        .asciz "SEED"
str_a_type:      .asciz "A-TYPE"
str_pause:       .asciz "PAUSE"
str_subtitle:    .asciz "X86-64 ASM"
str_press_start: .asciz "PRESS START"
str_help1:       .asciz "ARROWS: D-PAD  ENTER: START"
str_help2:       .asciz "X: A           Z: B"
str_help3:       .asciz "SHIFT: SELECT / HIDE NEXT"
str_help4:       .asciz "M: MUSIC       F11: FULL"
str_help5:       .asciz "ESC: QUIT"
str_menu1:       .asciz "A+START: LEVEL +10"
str_menu2:       .asciz "SELECT: LEVEL / SEED"
str_menu3:       .asciz "SEED: 000000 RANDOM / B NEW"

.section .note.GNU-stack, "", @progbits
