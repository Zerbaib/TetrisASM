.include "constants.inc"

# Screens and frame sequencing.

.bss
VAR game_mode
VAR start_level                     # 0-9, A + start adds 10
VAR menu_focus                      # 0: level grid, 1: seed
VAR seed_cursor                     # 0-5, one per hex digit
VAR hide_next
VAR music_on
VAR garbage_hole, 2

.text

# void game_reset(void): power-on state.
FUNC game_reset
    mov word ptr [rip + rng_seed], 0x8889       # bytes 0x89, 0x88
    mov byte ptr [rip + game_mode], MODE_TITLE
    mov byte ptr [rip + start_level], 8         # A + start gives level 18
    mov byte ptr [rip + menu_focus], 0
    mov byte ptr [rip + seed_cursor], 0
    mov byte ptr [rip + hide_next], 0
    mov byte ptr [rip + music_on], 1
    xor eax, eax
    mov [rip + seed_input], ax
    mov [rip + seed_input + 2], al
    mov [rip + top_score], eax
    mov [rip + spawn_count], al
    mov [rip + autorepeat_x], al
    mov [rip + frame_counter], ax
    mov [rip + buttons_held], al
    mov [rip + buttons_new], al
    ret

# void game_frame(int buttons): one 60.0988 Hz step.
FUNC game_frame
    push rbx
    mov ebx, edi
    # Opposite directions cannot be pressed together on a real d-pad.
    mov al, bl
    and al, BTN_LEFT | BTN_RIGHT
    cmp al, BTN_LEFT | BTN_RIGHT
    jne 1f
    and bl, ~(BTN_LEFT | BTN_RIGHT) & 0xFF
1:  mov al, bl
    and al, BTN_UP | BTN_DOWN
    cmp al, BTN_UP | BTN_DOWN
    jne 2f
    and bl, ~(BTN_UP | BTN_DOWN) & 0xFF
2:  inc word ptr [rip + frame_counter]
    mov byte ptr [rip + tetris_flash], 0        # set again by update_screen
    lea rdi, [rip + rng_seed]
    call rng_next
    mov al, [rip + buttons_held]
    not al
    and al, bl
    mov [rip + buttons_new], al
    mov [rip + buttons_held], bl
    movzx eax, byte ptr [rip + game_mode]
    lea rdx, [rip + mode_table]
    movsxd rax, dword ptr [rdx + rax * 4]
    add rax, rdx
    call rax
    cmp byte ptr [rip + game_mode], MODE_PLAY
    jne 3f
    call update_screen
3:  pop rbx
    ret

mode_title:
    cmp byte ptr [rip + buttons_new], BTN_START
    jne 1f
    mov byte ptr [rip + game_mode], MODE_MENU
    mov edi, SFX_SELECT
    jmp play_sfx
1:  ret

mode_menu:
    push rbx
    movzx ebx, byte ptr [rip + buttons_new]
    cmp ebx, BTN_START
    jne 1f
    movzx edi, byte ptr [rip + start_level]
    lea eax, [rdi + 10]
    cmp byte ptr [rip + buttons_held], BTN_A | BTN_START
    cmove edi, eax
    call init_game
    mov byte ptr [rip + game_mode], MODE_PLAY
    mov edi, SFX_SELECT
    call play_sfx
    jmp .Lmenu_done
1:  cmp ebx, BTN_SELECT
    jne 2f
    xor byte ptr [rip + menu_focus], 1
    mov edi, SFX_CURSOR
    call play_sfx
    jmp .Lmenu_done
2:  cmp byte ptr [rip + menu_focus], 0
    jne .Lmenu_seed
    cmp ebx, BTN_B
    jne 3f
    mov byte ptr [rip + game_mode], MODE_TITLE
    mov edi, SFX_SELECT
    call play_sfx
    jmp .Lmenu_done
3:  call menu_level
    jmp .Lmenu_done
.Lmenu_seed:
    call menu_seed
.Lmenu_done:
    # The NES level menu also draws two random garbage holes per frame. They
    # are unused in A-type but they advance the piece generator.
    call random_hole
    mov [rip + garbage_hole], al
    call random_hole
    mov [rip + garbage_hole + 1], al
    pop rbx
    ret

random_hole:
    lea rdi, [rip + rng_seed]
    call rng_next
    mov al, [rdi]
    and al, 0x0F
    cmp al, 10
    jae random_hole
    ret

# ebx = newly pressed buttons. Moves in the 5x2 level grid.
menu_level:
    movzx eax, byte ptr [rip + start_level]
    cmp ebx, BTN_RIGHT
    jne 1f
    cmp eax, 9
    je 5f
    inc eax
    jmp 5f
1:  cmp ebx, BTN_LEFT
    jne 2f
    test eax, eax
    jz 5f
    dec eax
    jmp 5f
2:  cmp ebx, BTN_DOWN
    jne 3f
    cmp eax, 5
    jae 5f
    add eax, 5
    jmp 5f
3:  cmp ebx, BTN_UP
    jne 6f
    cmp eax, 5
    jb 5f
    sub eax, 5
5:  mov [rip + start_level], al
    mov edi, SFX_CURSOR
    jmp play_sfx
6:  ret

# ebx = newly pressed buttons. Edits the six hex digits; B draws a random seed.
menu_seed:
    movzx ecx, byte ptr [rip + seed_cursor]
    cmp ebx, BTN_RIGHT
    jne 1f
    inc ecx
    cmp ecx, 6
    jb .Lcursor_store
    xor ecx, ecx
    jmp .Lcursor_store
1:  cmp ebx, BTN_LEFT
    jne 2f
    dec ecx
    jns .Lcursor_store
    mov ecx, 5
.Lcursor_store:
    mov [rip + seed_cursor], cl
    jmp .Lseed_sound
2:  cmp ebx, BTN_B
    jne 3f
    mov ax, [rip + rng_seed]
    mov [rip + seed_input], ax
    mov al, ah
    xor al, 0x77
    ror al, 1
    mov [rip + seed_input + 2], al
    jmp .Lseed_sound
3:  mov al, 1
    cmp ebx, BTN_UP
    je 4f
    mov al, 15
    cmp ebx, BTN_DOWN
    je 4f
    ret
4:  # Add al to the selected nibble, without carrying into the other one.
    mov edx, ecx
    shr edx, 1
    lea rsi, [rip + seed_input]
    add rsi, rdx
    mov dl, [rsi]
    test cl, 1
    jnz 5f
    shl al, 4
    add dl, al
    jmp 6f
5:  add al, dl
    and al, 0x0F
    and dl, 0xF0
    or dl, al
6:  mov [rsi], dl
.Lseed_sound:
    mov edi, SFX_CURSOR
    jmp play_sfx

mode_play:
    sub rsp, 8
    test byte ptr [rip + buttons_new], BTN_SELECT
    jz 1f
    xor byte ptr [rip + hide_next], 1
1:  cmp byte ptr [rip + play_state], PS_ENDED
    jne 2f
    call save_top_score
    mov byte ptr [rip + game_mode], MODE_MENU
    jmp .Lplay_done
2:  call play_step
    cmp byte ptr [rip + buttons_held], BTN_A | BTN_B | BTN_SELECT | BTN_START
    jne 3f
    call save_top_score
    mov byte ptr [rip + game_mode], MODE_TITLE
    jmp .Lplay_done
3:  test byte ptr [rip + buttons_new], BTN_START
    jz .Lplay_done
    cmp byte ptr [rip + play_state], PS_CURTAIN
    je .Lplay_done
    mov byte ptr [rip + game_mode], MODE_PAUSED
    mov edi, SFX_PAUSE
    call play_sfx
.Lplay_done:
    add rsp, 8
    ret

mode_paused:
    cmp byte ptr [rip + buttons_new], BTN_START
    jne 1f
    mov byte ptr [rip + vram_row], 0
    mov byte ptr [rip + game_mode], MODE_PLAY
1:  ret

# Packed BCD compares like an unsigned integer.
save_top_score:
    mov eax, [rip + score]
    cmp eax, [rip + top_score]
    jbe 1f
    mov [rip + top_score], eax
1:  ret

.section .rodata
.balign 4
mode_table:
    .long mode_title - mode_table
    .long mode_menu - mode_table
    .long mode_play - mode_table
    .long mode_paused - mode_table

.section .note.GNU-stack, "", @progbits
