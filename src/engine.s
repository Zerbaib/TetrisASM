.include "constants.inc"

# Game rules. This is a frame-exact port of the NES (NTSC) A-type logic, plus
# the two changes used by the CTWC cartridge: uncapped score and the level 39
# super killscreen. Eight-bit wraparound is deliberate: the original relies on
# it for the rows above the visible field and for its BCD scoring quirks.

.bss
.balign 16
VAR playfield, 272                  # 10x20 visible cells; the rest are the hidden rows
VAR screen_field, 208               # what the screen shows, redrawn 4 rows per frame
VAR piece_stats, 14                 # 7 x (BCD low, high)
VAR completed_row, 4
VAR score, 4                        # BCD, least significant byte first
VAR top_score, 4
VAR lines, 2                        # BCD tens/ones, then hundreds
VAR rng_seed, 2
VAR spawn_count
VAR seed_input, 3                   # seed typed in the menu
VAR set_seed, 3                     # running state of the seeded sequence
VAR spawn_id
VAR next_piece
VAR current_piece
VAR tetrimino_x
VAR tetrimino_y
VAR level_number
VAR fall_timer
VAR autorepeat_x
VAR autorepeat_y
VAR hold_down_points
VAR play_state
VAR vram_row
VAR completed_lines
VAR line_index
VAR row_y                           # step of the line clear animation
VAR curtain_row
VAR super_killscreen
VAR fast_music
VAR tetris_flash
VAR buttons_held
VAR buttons_new
VAR frame_counter, 2

.text

# void rng_next(uint8_t seed[2]): one step of the 16-bit LFSR.
FUNC rng_next
    movzx eax, byte ptr [rdi]
    movzx ecx, byte ptr [rdi + 1]
    mov edx, eax
    xor edx, ecx
    shr edx, 1
    and edx, 1
    shl edx, 15
    shl eax, 8
    or eax, ecx
    shr eax, 1
    or eax, edx
    mov [rdi + 1], al
    mov [rdi], ah
    ret

# uint8_t pick_piece(uint8_t state[3]): NES piece picker. state holds the
# two LFSR bytes, then the spawn counter. Rerolls once on a repeat.
FUNC pick_piece
    inc byte ptr [rdi + 2]
    movzx eax, byte ptr [rdi]
    add al, [rdi + 2]
    and eax, 7
    lea rsi, [rip + spawn_table]
    cmp eax, 7
    je .Lreroll
    movzx eax, byte ptr [rsi + rax]
    cmp al, [rip + spawn_id]
    jne .Lpicked
.Lreroll:
    call rng_next
    movzx eax, byte ptr [rdi]
    and eax, 7
    # The NES adds the spawn orientation, not the type: this biases the reroll.
    add al, [rip + spawn_id]
.Lmod7:
    cmp al, 7
    jb .Lreduced
    sub al, 7
    jmp .Lmod7
.Lreduced:
    lea rsi, [rip + spawn_table]
    movzx eax, byte ptr [rsi + rax]
.Lpicked:
    mov [rip + spawn_id], al
    ret

# int seed_enabled(void): seeds 0000xx and 0001xx select the random mode.
FUNC seed_enabled
    movzx eax, byte ptr [rip + seed_input + 1]
    and eax, 0xFE
    or al, [rip + seed_input]
    setnz al
    movzx eax, al
    ret

# uint8_t choose_piece(void): next piece, seeded (TetrisGYM compatible) or not.
FUNC choose_piece
    call seed_enabled
    test eax, eax
    jnz .Lseeded
    lea rdi, [rip + rng_seed]
    jmp pick_piece
.Lseeded:
    push rbx
    lea rdi, [rip + set_seed]
    movzx ebx, byte ptr [rip + seed_input + 2]
    shr ebx, 4
    jnz 1f
    mov ebx, 16
1:  add ebx, 3
2:  call rng_next
    dec ebx
    jnz 2b
    pop rbx
    jmp pick_piece

# int is_position_valid(void): 1 when the current piece fits.
FUNC is_position_valid
    movzx eax, byte ptr [rip + tetrimino_y]
    imul eax, eax, FIELD_COLS
    add al, [rip + tetrimino_x]
    mov r8d, eax
    movzx eax, byte ptr [rip + current_piece]
    imul eax, eax, 12
    lea rsi, [rip + orientation_table]
    add rsi, rax
    lea rdi, [rip + playfield]
    mov ecx, 4
.Lcheck_square:
    movzx eax, byte ptr [rsi]
    mov edx, eax
    add dl, [rip + tetrimino_y]
    add dl, 2
    cmp dl, FIELD_ROWS + 2
    jae .Linvalid
    imul eax, eax, FIELD_COLS
    add al, r8b
    add al, [rsi + 2]
    movzx eax, al
    cmp byte ptr [rdi + rax], TILE_EMPTY
    jb .Linvalid
    mov al, [rsi + 2]
    add al, [rip + tetrimino_x]
    cmp al, FIELD_COLS
    jae .Linvalid
    add rsi, 3
    dec ecx
    jnz .Lcheck_square
    mov eax, 1
    ret
.Linvalid:
    xor eax, eax
    ret

# Left/right movement with delayed auto-shift.
FUNC shift_piece
    test byte ptr [rip + buttons_held], BTN_DOWN
    jnz .Lshift_done
    test byte ptr [rip + buttons_new], BTN_LEFT | BTN_RIGHT
    jnz .Lshift_tap
    test byte ptr [rip + buttons_held], BTN_LEFT | BTN_RIGHT
    jz .Lshift_done
    inc byte ptr [rip + autorepeat_x]
    cmp byte ptr [rip + autorepeat_x], DAS_DELAY
    js .Lshift_done
    mov byte ptr [rip + autorepeat_x], DAS_RELOAD
    jmp .Lshift_move
.Lshift_tap:
    mov byte ptr [rip + autorepeat_x], 0
.Lshift_move:
    push rbx
    movzx ebx, byte ptr [rip + tetrimino_x]
    mov eax, 1
    mov ecx, -1
    test byte ptr [rip + buttons_held], BTN_RIGHT
    cmovz eax, ecx
    add [rip + tetrimino_x], al
    call is_position_valid
    test eax, eax
    jz .Lshift_blocked
    mov edi, SFX_SHIFT
    call play_sfx
    pop rbx
    ret
.Lshift_blocked:
    # A blocked move fully charges the auto-shift (wall charge).
    mov [rip + tetrimino_x], bl
    mov byte ptr [rip + autorepeat_x], DAS_DELAY
    pop rbx
.Lshift_done:
    ret

# A rotates clockwise and wins over B. There is no wall kick.
FUNC rotate_piece
    mov al, [rip + buttons_new]
    test al, BTN_A | BTN_B
    jz .Lrotate_done
    push rbx
    movzx ebx, byte ptr [rip + current_piece]
    shr al, 7
    movzx eax, al
    lea rdx, [rip + rotation_table]
    lea rdx, [rdx + rbx * 2]
    mov al, [rdx + rax]
    mov [rip + current_piece], al
    call is_position_valid
    test eax, eax
    jz .Lrotate_blocked
    mov edi, SFX_ROTATE
    call play_sfx
    pop rbx
    ret
.Lrotate_blocked:
    mov [rip + current_piece], bl
    pop rbx
.Lrotate_done:
    ret

# uint8_t gravity(void): frames per row at the current level.
FUNC gravity
    movzx ecx, byte ptr [rip + level_number]
    mov eax, 1
    cmp ecx, KILLSCREEN_LEVEL
    jae 1f
    lea rdx, [rip + gravity_table]
    movzx eax, byte ptr [rdx + rcx]
1:  ret

# Gravity and soft drop, including the CTWC two-cells-per-frame killscreen.
FUNC drop_piece
    cmp byte ptr [rip + super_killscreen], 0
    je drop_once
    call gravity
    mov [rip + fall_timer], al
    call drop_once
    call gravity
    mov [rip + fall_timer], al
    call drop_once
    # Falls through: TetrisGYM runs the regular drop step a third time.

drop_once:
    mov al, [rip + autorepeat_y]
    test al, al
    jns .Lstarted
    # The first piece waits 96 frames, unless down is pressed.
    test byte ptr [rip + buttons_new], BTN_DOWN
    jz .Lcount_start
    mov byte ptr [rip + autorepeat_y], 0
    jmp .Lidle
.Lcount_start:
    inc byte ptr [rip + autorepeat_y]
    ret
.Lstarted:
    jnz .Lsoft_dropping
.Lidle:
    test byte ptr [rip + buttons_held], BTN_LEFT | BTN_RIGHT
    jnz .Lgravity
    mov al, [rip + buttons_new]
    and al, 0x0F
    cmp al, BTN_DOWN
    jne .Lgravity
    mov byte ptr [rip + autorepeat_y], 1
    jmp .Lgravity
.Lsoft_dropping:
    mov al, [rip + buttons_held]
    and al, 0x0F
    cmp al, BTN_DOWN
    je .Ldown_held
    mov byte ptr [rip + autorepeat_y], 0
    mov byte ptr [rip + hold_down_points], 0
    jmp .Lgravity
.Ldown_held:
    inc byte ptr [rip + autorepeat_y]
    cmp byte ptr [rip + autorepeat_y], 3
    jb .Lgravity
    mov byte ptr [rip + autorepeat_y], 1
    inc byte ptr [rip + hold_down_points]
    jmp .Lfall
.Lgravity:
    call gravity
    cmp [rip + fall_timer], al
    jns .Lfall
    ret
.Lfall:
    mov byte ptr [rip + fall_timer], 0
    inc byte ptr [rip + tetrimino_y]
    call is_position_valid
    test eax, eax
    jnz 1f
    dec byte ptr [rip + tetrimino_y]
    mov byte ptr [rip + play_state], PS_LOCK
    jmp request_redraw
1:  ret

# Redraw from two rows above the piece. This row later sets the entry delay.
request_redraw:
    mov al, [rip + tetrimino_y]
    sub al, 2
    jns 1f
    xor eax, eax
1:  cmp al, [rip + vram_row]
    jns 2f
    mov [rip + vram_row], al
2:  ret

state_active:
    sub rsp, 8
    call shift_piece
    call rotate_piece
    call drop_piece
    add rsp, 8
    ret

state_lock:
    sub rsp, 8
    call is_position_valid
    test eax, eax
    jnz .Llock
    mov edi, SFX_GAMEOVER
    call play_sfx
    mov byte ptr [rip + play_state], PS_CURTAIN
    mov byte ptr [rip + curtain_row], 0xF0
    jmp .Llock_done
.Llock:
    cmp byte ptr [rip + vram_row], ROWS_DONE
    js .Llock_done
    movzx eax, byte ptr [rip + tetrimino_y]
    imul eax, eax, FIELD_COLS
    add al, [rip + tetrimino_x]
    mov r8d, eax
    movzx eax, byte ptr [rip + current_piece]
    imul eax, eax, 12
    lea rsi, [rip + orientation_table]
    add rsi, rax
    lea rdi, [rip + playfield]
    mov ecx, 4
.Llock_square:
    movzx eax, byte ptr [rsi]
    imul eax, eax, FIELD_COLS
    add al, r8b
    add al, [rsi + 2]
    movzx eax, al
    mov dl, [rsi + 1]
    mov [rdi + rax], dl
    add rsi, 3
    dec ecx
    jnz .Llock_square
    mov byte ptr [rip + line_index], 0
    call request_redraw
    call update_music_speed
    mov byte ptr [rip + play_state], PS_ROWS
.Llock_done:
    add rsp, 8
    ret

# Checks one of the four candidate rows per frame.
state_rows:
    cmp byte ptr [rip + vram_row], ROWS_DONE
    jns 1f
    ret
1:  push rbx
    mov al, [rip + tetrimino_y]
    sub al, 2
    jns 2f
    xor eax, eax
2:  add al, [rip + line_index]
    movzx ebx, al                   # ebx = row
    imul edx, ebx, FIELD_COLS       # edx = first cell of the row
    lea rdi, [rip + playfield]
    lea rsi, [rdi + rdx]
    mov ecx, FIELD_COLS
3:  cmp byte ptr [rsi], TILE_EMPTY
    je .Lrow_open
    inc rsi
    dec ecx
    jnz 3b
    inc byte ptr [rip + completed_lines]
    # Shift everything above down by one row. For row 0 the 8-bit index wraps
    # and the whole field moves, exactly like on the NES.
    dec dl
    movzx edx, dl
4:  mov al, [rdi + rdx]
    mov [rdi + rdx + FIELD_COLS], al
    dec edx
    jns 4b
    mov al, TILE_EMPTY
    mov ecx, FIELD_COLS
    rep stosb
    mov byte ptr [rip + current_piece], PIECE_HIDDEN
    mov edi, SFX_ROW
    call play_sfx
    jmp .Lrow_store
.Lrow_open:
    xor ebx, ebx
.Lrow_store:
    movzx ecx, byte ptr [rip + line_index]
    lea rdx, [rip + completed_row]
    mov [rdx + rcx], bl
    inc ecx
    mov [rip + line_index], cl
    cmp ecx, 4
    jb .Lrows_done
    mov byte ptr [rip + vram_row], 0
    mov byte ptr [rip + row_y], 0
    mov byte ptr [rip + play_state], PS_CLEARING
    mov al, [rip + completed_lines]
    test al, al
    jz .Lno_lines
    cmp al, 4
    jne .Lrows_done
    mov edi, SFX_TETRIS
    call play_sfx
    jmp .Lrows_done
.Lno_lines:
    mov byte ptr [rip + play_state], PS_STATS
    mov edi, SFX_LOCK
    call play_sfx
.Lrows_done:
    pop rbx
    ret

# Lines, level and score.
state_stats:
    push rbx
    call update_music_speed
    movzx ebx, byte ptr [rip + completed_lines]
    test ebx, ebx
    jz .Lstats_points
.Lcount_line:
    mov al, [rip + lines]
    inc al
    mov cl, al
    and cl, 0x0F
    cmp cl, 0x0A
    jb 1f
    add al, 6
    cmp al, 0xA0
    jb 1f
    and al, 0x0F
    inc byte ptr [rip + lines + 1]
1:  mov [rip + lines], al
    test al, 0x0F
    jnz .Lnext_line
    # The NES compares the level with the BCD tens of lines read as hex. This
    # is why a level 18 start only reaches level 19 at 130 lines.
    movzx eax, word ptr [rip + lines]
    shr eax, 4
    cmp [rip + level_number], al
    jns .Lnext_line
    inc byte ptr [rip + level_number]
    mov edi, SFX_LEVEL
    call play_sfx
.Lnext_line:
    dec ebx
    jnz .Lcount_line
    cmp byte ptr [rip + level_number], SUPER_KILLSCREEN_LEVEL
    jb .Lstats_points
    mov byte ptr [rip + super_killscreen], 1
.Lstats_points:
    call add_points
    mov byte ptr [rip + completed_lines], 0
    # States 6 and 7 (B-type goal, two-player garbage) do nothing in A-type,
    # but each still costs one frame.
    inc byte ptr [rip + play_state]
    pop rbx
    ret

# Soft drop points, then line points times (level + 1), in the original BCD.
FUNC add_points
    lea rdi, [rip + score]
    mov al, [rip + hold_down_points]
    cmp al, 2
    js .Lline_points
    dec byte ptr [rdi]
    add al, [rdi]
    mov cl, al
    and cl, 0x0F
    cmp cl, 0x0A
    jb 1f
    add al, 6
1:  cmp al, 0xA0
    jb 2f
    # NES quirk: crossing a hundred here drops the ones digit.
    and al, 0xF0
    add al, 0x60
    inc byte ptr [rdi + 1]
2:  mov [rdi], al
.Lline_points:
    mov byte ptr [rip + hold_down_points], 0
    movzx esi, byte ptr [rip + completed_lines]
    lea rdx, [rip + points_table]
    lea rdx, [rdx + rsi * 2]
    movzx esi, byte ptr [rip + level_number]
    inc esi
.Lpoints_loop:
    mov al, [rdi]
    add al, [rdx]
    cmp al, 0xA0
    jb 1f
    add al, 0x60
    inc byte ptr [rdi + 1]
1:  mov [rdi], al
    mov al, [rdi + 1]
    add al, [rdx + 1]
    call .Lbcd_fix
    mov [rdi + 1], al
    adc byte ptr [rdi + 2], 0
    mov al, [rdi + 2]
    call .Lbcd_fix
    mov [rdi + 2], al
    # The NES clamps to 999999 here. The CTWC cartridge carries on instead.
    mov al, [rdi + 3]
    adc al, 0
    call .Lbcd_fix
    mov [rdi + 3], al
    dec esi
    jnz .Lpoints_loop
    ret

# Decimal-adjusts al; the carry flag tells whether it passed 99.
.Lbcd_fix:
    mov cl, al
    and cl, 0x0F
    cmp cl, 0x0A
    jb 1f
    add al, 6
1:  cmp al, 0xA0
    jb 2f
    add al, 0x60
    stc
    ret
2:  clc
    ret

state_wait:
    inc byte ptr [rip + play_state]
    ret

state_spawn:
    cmp byte ptr [rip + vram_row], ROWS_DONE
    js 1f
    sub rsp, 8
    mov byte ptr [rip + fall_timer], 0
    mov byte ptr [rip + tetrimino_y], 0
    mov byte ptr [rip + tetrimino_x], 5
    mov byte ptr [rip + play_state], PS_ACTIVE
    movzx edi, byte ptr [rip + next_piece]
    mov [rip + current_piece], dil
    call count_piece
    call choose_piece
    mov [rip + next_piece], al
    mov byte ptr [rip + autorepeat_y], 0
    add rsp, 8
1:  ret

# void count_piece(uint8_t orientation): BCD statistics.
FUNC count_piece
    movzx edi, dil
    lea rax, [rip + type_table]
    movzx ecx, byte ptr [rax + rdi]
    lea rdx, [rip + piece_stats]
    lea rdx, [rdx + rcx * 2]
    mov al, [rdx]
    inc al
    mov cl, al
    and cl, 0x0F
    cmp cl, 0x0A
    jb 1f
    add al, 6
    cmp al, 0xA0
    jb 1f
    add al, 0x60
    inc byte ptr [rdx + 1]
1:  mov [rdx], al
    ret

# Game over: a curtain covers the field, then start leaves the game.
state_curtain:
    movzx eax, byte ptr [rip + curtain_row]
    cmp eax, FIELD_ROWS
    je .Lcurtain_closed
    test byte ptr [rip + frame_counter], 3
    jnz 2f
    test al, al
    js 1f
    mov byte ptr [rip + current_piece], PIECE_HIDDEN
    mov [rip + vram_row], al
    imul eax, eax, FIELD_COLS
    lea rdi, [rip + playfield]
    add rdi, rax
    mov al, TILE_CURTAIN
    mov ecx, FIELD_COLS
    rep stosb
1:  inc byte ptr [rip + curtain_row]
2:  ret
.Lcurtain_closed:
    cmp byte ptr [rip + buttons_new], BTN_START
    jne 2b
    mov byte ptr [rip + play_state], PS_ENDED
    mov byte ptr [rip + buttons_new], 0
    ret

state_idle:
    ret

# The music speeds up while anything sits on row 5.
update_music_speed:
    lea rdi, [rip + playfield + 5 * FIELD_COLS]
    mov al, TILE_EMPTY
    mov ecx, FIELD_COLS
    repe scasb
    setne [rip + fast_music]
    ret

# One frame of gameplay logic.
FUNC play_step
    inc byte ptr [rip + fall_timer]
    movzx eax, byte ptr [rip + play_state]
    lea rdx, [rip + state_table]
    movsxd rax, dword ptr [rdx + rax * 4]
    add rax, rdx
    jmp rax

# End-of-frame redraw: at most four rows per frame, as the NES does in vblank.
FUNC update_screen
    cmp byte ptr [rip + play_state], PS_CLEARING
    je .Lclear_animation
    mov r8d, 4
.Lcopy_row:
    movzx eax, byte ptr [rip + vram_row]
    cmp eax, FIELD_ROWS
    jae .Lscreen_flash
    imul ecx, eax, FIELD_COLS
    lea rsi, [rip + playfield]
    add rsi, rcx
    lea rdi, [rip + screen_field]
    add rdi, rcx
    mov ecx, FIELD_COLS
    rep movsb
    inc eax
    mov ecx, ROWS_DONE
    cmp eax, FIELD_ROWS
    cmove eax, ecx
    mov [rip + vram_row], al
    dec r8d
    jnz .Lcopy_row
    jmp .Lscreen_flash

.Lclear_animation:
    mov byte ptr [rip + vram_row], 0
    test byte ptr [rip + frame_counter], 3
    jnz .Lscreen_flash
    # Clears two cells per row, from the centre outwards, every four frames.
    movzx edx, byte ptr [rip + row_y]
    lea rsi, [rip + completed_row]
    lea rdi, [rip + screen_field]
    mov r8d, 4
1:  movzx eax, byte ptr [rsi]
    test eax, eax
    jz 2f
    imul eax, eax, FIELD_COLS
    add rax, rdi
    mov byte ptr [rax + rdx + 5], TILE_CLEARED
    sub rax, rdx
    mov byte ptr [rax + 4], TILE_CLEARED
2:  inc rsi
    dec r8d
    jnz 1b
    inc edx
    mov [rip + row_y], dl
    cmp edx, 5
    jb .Lscreen_flash
    inc byte ptr [rip + play_state]

.Lscreen_flash:
    mov byte ptr [rip + tetris_flash], 0
    cmp byte ptr [rip + completed_lines], 4
    jne 1f
    test byte ptr [rip + frame_counter], 3
    jnz 1f
    mov byte ptr [rip + tetris_flash], 1
    test byte ptr [rip + frame_counter], 7
    jnz 1f
    mov edi, SFX_FLASH
    jmp play_sfx
1:  ret

# void init_game(int level)
FUNC init_game
    push rbx
    mov ebx, edi
    lea rdi, [rip + playfield]
    mov al, TILE_EMPTY
    mov ecx, 272
    rep stosb
    lea rdi, [rip + screen_field]
    mov ecx, 208
    rep stosb
    xor eax, eax
    lea rdi, [rip + piece_stats]
    mov ecx, 14
    rep stosb
    mov [rip + score], eax
    mov [rip + lines], ax
    mov [rip + completed_row], eax
    mov [rip + tetrimino_y], al
    mov [rip + vram_row], al
    mov [rip + fall_timer], al
    mov [rip + completed_lines], al
    mov [rip + hold_down_points], al
    mov [rip + spawn_id], al
    mov [rip + fast_music], al
    mov [rip + tetris_flash], al
    mov byte ptr [rip + tetrimino_x], 5
    mov byte ptr [rip + autorepeat_y], INITIAL_AUTOREPEAT_Y
    mov byte ptr [rip + play_state], PS_ACTIVE
    mov [rip + level_number], bl
    cmp bl, SUPER_KILLSCREEN_LEVEL
    setae [rip + super_killscreen]
    mov ax, [rip + seed_input]
    mov [rip + set_seed], ax
    mov al, [rip + seed_input + 2]
    mov [rip + set_seed + 2], al
    call choose_piece
    mov [rip + current_piece], al
    mov edi, eax
    call count_piece
    lea rdi, [rip + rng_seed]
    call rng_next
    call choose_piece
    mov [rip + next_piece], al
    pop rbx
    ret

.section .rodata
.balign 4
state_table:
    .long state_idle - state_table          # 0 ended
    .long state_active - state_table        # 1
    .long state_lock - state_table          # 2
    .long state_rows - state_table          # 3
    .long state_idle - state_table          # 4 line clear, driven by update_screen
    .long state_stats - state_table         # 5
    .long state_wait - state_table          # 6
    .long state_wait - state_table          # 7
    .long state_spawn - state_table         # 8
    .long state_idle - state_table          # 9
    .long state_curtain - state_table       # 10

.section .note.GNU-stack, "", @progbits
