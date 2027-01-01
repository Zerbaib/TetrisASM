.include "constants.inc"

# SDL2 front end: window, input, sound output and the 60.0988 Hz clock.

.equ SDL_INIT_VIDEO,          0x20
.equ SDL_INIT_AUDIO,          0x10
.equ SDL_INIT_GAMECONTROLLER, 0x2000
.equ WINDOWPOS_CENTERED,      0x2FFF0000
.equ WINDOW_RESIZABLE,        0x20
.equ WINDOW_FULLSCREEN,       0x1001
.equ PIXELFORMAT_ARGB8888,    0x16362004
.equ TEXTUREACCESS_STREAMING, 1

.equ EVENT_QUIT,              0x100
.equ EVENT_KEYDOWN,           0x300
.equ EVENT_PAD_ADDED,         0x653
.equ EVENT_PAD_REMOVED,       0x654
.equ KEY_ESCAPE,              27
.equ KEY_M,                   'm'
.equ KEY_F11,                 0x40000044

# SDL_Event field offsets.
.equ EV_TYPE,   0
.equ EV_WHICH,  8
.equ EV_REPEAT, 13
.equ EV_KEYSYM, 20

# One NES frame is 655171 / 39375000 seconds.
.equ FRAME_NUM, 655171
.equ FRAME_DEN, 39375000

.bss
.balign 8
window:       .skip 8
renderer:     .skip 8
texture:      .skip 8
VAR gamepad, 8
event:        .skip 64
frame_ticks:  .skip 8
VAR next_tick, 8
VAR fullscreen, 4
VAR input_hook, 8                   # optional int hook(int buttons), e.g. a bot
VAR running, 4

.text

# int main(void)
FUNC main
    push rbx
    mov edi, SDL_INIT_VIDEO
    call SDL_Init@PLT
    test eax, eax
    jnz .Lfailed
    lea rdi, [rip + str_title]
    mov esi, WINDOWPOS_CENTERED
    mov edx, esi
    mov ecx, SCREEN_W * 3
    mov r8d, SCREEN_H * 3
    mov r9d, WINDOW_RESIZABLE
    call SDL_CreateWindow@PLT
    mov [rip + window], rax
    test rax, rax
    jz .Lfailed
    mov rdi, rax
    mov esi, -1
    xor edx, edx
    call SDL_CreateRenderer@PLT
    mov [rip + renderer], rax
    test rax, rax
    jz .Lfailed
    mov rdi, rax
    mov esi, SCREEN_W
    mov edx, SCREEN_H
    call SDL_RenderSetLogicalSize@PLT
    mov rdi, [rip + renderer]
    mov esi, PIXELFORMAT_ARGB8888
    mov edx, TEXTUREACCESS_STREAMING
    mov ecx, SCREEN_W
    mov r8d, SCREEN_H
    call SDL_CreateTexture@PLT
    mov [rip + texture], rax
    test rax, rax
    jz .Lfailed

    # Sound and gamepads are optional.
    mov edi, SDL_INIT_GAMECONTROLLER
    call SDL_InitSubSystem@PLT
    call audio_open

    call SDL_GetPerformanceFrequency@PLT
    mov ecx, FRAME_NUM
    mul rcx
    mov ecx, FRAME_DEN
    div rcx
    mov [rip + frame_ticks], rax
    call SDL_GetPerformanceCounter@PLT
    mov [rip + next_tick], rax

    call game_reset
    mov dword ptr [rip + running], 1
.Lmain_loop:
    call wait_frame
    call handle_events
    call read_buttons
    mov edi, eax
    mov rax, [rip + input_hook]
    test rax, rax
    jz 1f
    call rax
    mov edi, eax
1:  call game_frame
    call audio_frame
    call render_frame
    call present
    cmp dword ptr [rip + running], 0
    jne .Lmain_loop

    call audio_close
    mov rdi, [rip + texture]
    call SDL_DestroyTexture@PLT
    mov rdi, [rip + renderer]
    call SDL_DestroyRenderer@PLT
    mov rdi, [rip + window]
    call SDL_DestroyWindow@PLT
    call SDL_Quit@PLT
    xor eax, eax
    pop rbx
    ret
.Lfailed:
    call SDL_GetError@PLT
    lea rdi, [rip + str_error]
    mov rsi, rax
    xor eax, eax
    call SDL_Log@PLT
    call SDL_Quit@PLT
    mov eax, 1
    pop rbx
    ret

# Sleeps until the next frame is due. After a long stall the clock restarts
# instead of fast-forwarding the game.
wait_frame:
    push rbx
    mov rbx, [rip + next_tick]
    add rbx, [rip + frame_ticks]
    call SDL_GetPerformanceCounter@PLT
    mov rcx, [rip + frame_ticks]
    lea rcx, [rbx + rcx * 4]
    cmp rax, rcx
    jbe 1f
    mov rbx, rax
1:  mov [rip + next_tick], rbx
2:  call SDL_GetPerformanceCounter@PLT
    sub rax, rbx
    jae 3f
    # Sleep only while more than an eighth of a frame (2 ms) is left, then spin.
    neg rax
    mov rcx, [rip + frame_ticks]
    shr rcx, 3
    cmp rax, rcx
    jbe 2b
    mov edi, 1
    call SDL_Delay@PLT
    jmp 2b
3:  pop rbx
    ret

handle_events:
    push rbx
.Lnext_event:
    lea rdi, [rip + event]
    call SDL_PollEvent@PLT
    test eax, eax
    jz .Levents_done
    lea rbx, [rip + event]
    mov eax, [rbx + EV_TYPE]
    cmp eax, EVENT_QUIT
    je .Lquit
    cmp eax, EVENT_KEYDOWN
    je .Lkey
    cmp eax, EVENT_PAD_ADDED
    je .Lpad_added
    cmp eax, EVENT_PAD_REMOVED
    jne .Lnext_event
    mov rdi, [rip + gamepad]
    test rdi, rdi
    jz .Lnext_event
    call SDL_GameControllerGetJoystick@PLT
    mov rdi, rax
    call SDL_JoystickInstanceID@PLT
    cmp eax, [rbx + EV_WHICH]
    jne .Lnext_event
    mov rdi, [rip + gamepad]
    call SDL_GameControllerClose@PLT
    mov qword ptr [rip + gamepad], 0
    jmp .Lnext_event
.Lpad_added:
    cmp qword ptr [rip + gamepad], 0
    jne .Lnext_event
    mov edi, [rbx + EV_WHICH]
    call SDL_GameControllerOpen@PLT
    mov [rip + gamepad], rax
    jmp .Lnext_event
.Lkey:
    cmp byte ptr [rbx + EV_REPEAT], 0
    jne .Lnext_event
    mov eax, [rbx + EV_KEYSYM]
    cmp eax, KEY_ESCAPE
    je .Lquit
    cmp eax, KEY_M
    je .Ltoggle_music
    cmp eax, KEY_F11
    jne .Lnext_event
    mov esi, [rip + fullscreen]
    xor esi, WINDOW_FULLSCREEN
    mov [rip + fullscreen], esi
    mov rdi, [rip + window]
    call SDL_SetWindowFullscreen@PLT
    jmp .Lnext_event
.Ltoggle_music:
    xor byte ptr [rip + music_on], 1
    jmp .Lnext_event
.Lquit:
    mov dword ptr [rip + running], 0
    jmp .Lnext_event
.Levents_done:
    pop rbx
    ret

# eax = NES button bits from the keyboard and the first gamepad.
FUNC read_buttons
    push rbx
    push rbp
    push r12
    xor ebx, ebx
    xor edi, edi
    call SDL_GetKeyboardState@PLT
    mov r12, rax
    lea rbp, [rip + key_map]
1:  movzx ecx, byte ptr [rbp]
    jrcxz 3f
    cmp byte ptr [r12 + rcx], 0
    je 2f
    or bl, [rbp + 1]
2:  add rbp, 2
    jmp 1b
3:  cmp qword ptr [rip + gamepad], 0
    je 6f
    lea rbp, [rip + pad_map]
4:  mov rdi, [rip + gamepad]
    movzx esi, byte ptr [rbp]
    call SDL_GameControllerGetButton@PLT
    test al, al
    jz 5f
    or bl, [rbp + 1]
5:  add rbp, 2
    lea rax, [rip + pad_map_end]
    cmp rbp, rax
    jb 4b
6:  mov eax, ebx
    pop r12
    pop rbp
    pop rbx
    ret

present:
    sub rsp, 8
    mov rdi, [rip + texture]
    xor esi, esi
    lea rdx, [rip + framebuffer]
    mov ecx, SCREEN_W * 4
    call SDL_UpdateTexture@PLT
    mov rdi, [rip + renderer]
    call SDL_RenderClear@PLT
    mov rdi, [rip + renderer]
    mov rsi, [rip + texture]
    xor edx, edx
    xor ecx, ecx
    call SDL_RenderCopy@PLT
    mov rdi, [rip + renderer]
    call SDL_RenderPresent@PLT
    add rsp, 8
    ret

.section .rodata
str_title: .asciz "TetrisASM"
str_error: .asciz "TetrisASM: %s"

# (SDL scancode, button) pairs, ended by 0. Scancodes are key positions, so
# the two rotation keys stay side by side on every keyboard layout.
key_map:
    .byte 82, BTN_UP,  81, BTN_DOWN,  80, BTN_LEFT,  79, BTN_RIGHT
    .byte 27, BTN_A                     # X
    .byte 29, BTN_B                     # Z
    .byte 40, BTN_START                 # return
    .byte 225, BTN_SELECT,  229, BTN_SELECT     # shifts
    .byte 0

# (SDL_GameControllerButton, button) pairs.
pad_map:
    .byte 0, BTN_A,  1, BTN_B,  2, BTN_B
    .byte 4, BTN_SELECT,  6, BTN_START
    .byte 11, BTN_UP,  12, BTN_DOWN,  13, BTN_LEFT,  14, BTN_RIGHT
pad_map_end:

.section .note.GNU-stack, "", @progbits
