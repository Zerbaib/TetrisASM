.include "constants.inc"

# Chip-style synthesizer: two pulse voices and a triangle for the music, one
# pulse and one noise voice for the effects. The tune is original.

.equ SDL_INIT_AUDIO,  0x10
.equ AUDIO_S16LSB,    0x8010
.equ QUEUE_SAMPLES,   1800          # about 40 ms of buffered sound
.equ AMPLITUDE,       350           # per volume unit, five voices never clip

# Voice layout.
.equ V_PHASE, 0
.equ V_INC,   4
.equ V_AMP,   8
.equ V_DUTY,  12
.equ V_SIZE,  16

# Music track layout.
.equ T_NEXT,  0                     # next (note, steps) pair
.equ T_LEFT,  8                     # steps left in the current note
.equ T_AGE,   12                    # frames since the note started
.equ T_SIZE,  16

# Effect slot layout.
.equ S_NEXT,  0
.equ S_LEFT,  8
.equ S_SIZE,  16

.equ REST,    0xFE
.equ END,     0xFF

.data
.balign 4
noise_state:   .long 1             # must never be zero

.bss
.balign 16
VAR voices, (V_SIZE*5)              # lead, harmony, bass, effect, noise
tracks:        .skip T_SIZE * 3
slots:         .skip S_SIZE * 2
VAR audio_device, 4
VAR step_timer, 4
VAR music_playing
VAR sfx_request                     # pulse effect asked for this frame
VAR noise_request                   # noise effect asked for this frame
.balign 16
samples:       .skip QUEUE_SAMPLES * 2
audio_spec:    .skip 32

.text

# void play_sfx(int id): the last request of a frame wins, as on the NES.
FUNC play_sfx
    lea rax, [rip + sfx_request]
    lea rdx, [rip + noise_request]
    mov ecx, (1 << SFX_LOCK) | (1 << SFX_FLASH) | (1 << SFX_GAMEOVER)
    bt ecx, edi
    cmovc rax, rdx
    mov [rax], dil
    ret

# void audio_open(void): failure only means a silent game.
FUNC audio_open
    sub rsp, 8
    mov edi, SDL_INIT_AUDIO
    call SDL_InitSubSystem@PLT
    lea rdx, [rip + audio_spec]
    mov dword ptr [rdx], SAMPLE_RATE
    mov word ptr [rdx + 4], AUDIO_S16LSB
    mov byte ptr [rdx + 6], 1
    mov word ptr [rdx + 8], 512
    xor edi, edi
    xor esi, esi
    xor ecx, ecx
    xor r8d, r8d
    call SDL_OpenAudioDevice@PLT
    mov [rip + audio_device], eax
    test eax, eax
    jz 1f
    mov edi, eax
    xor esi, esi
    call SDL_PauseAudioDevice@PLT
1:  add rsp, 8
    ret

FUNC audio_close
    mov edi, [rip + audio_device]
    test edi, edi
    jz 1f
    mov dword ptr [rip + audio_device], 0
    sub rsp, 8
    call SDL_CloseAudioDevice@PLT
    add rsp, 8
1:  ret

# void audio_frame(void): advances the sequencers and tops up the sound queue.
FUNC audio_frame
    push rbx
    call audio_tick
    mov edi, [rip + audio_device]
    test edi, edi
    jz 1f
    call SDL_GetQueuedAudioSize@PLT
    shr eax, 1
    mov ebx, QUEUE_SAMPLES
    sub ebx, eax
    jle 1f
    lea rdi, [rip + samples]
    mov esi, ebx
    call audio_mix
    mov edi, [rip + audio_device]
    lea rsi, [rip + samples]
    lea edx, [rbx + rbx]
    call SDL_QueueAudio@PLT
1:  pop rbx
    ret

# void audio_tick(void): one video frame of music and effects.
FUNC audio_tick
    push rbx
    push rbp
    push r12
    lea rbx, [rip + voices]
    lea r12, [rip + note_table]
    mov dword ptr [rbx + V_DUTY], 0x40000000
    mov dword ptr [rbx + V_SIZE + V_DUTY], 0x80000000
    mov dword ptr [rbx + V_SIZE * 3 + V_DUTY], 0x80000000

    # Effects.
    movzx eax, byte ptr [rip + sfx_request]
    mov byte ptr [rip + sfx_request], 0
    lea rdi, [rip + slots]
    lea rsi, [rbx + V_SIZE * 3]
    call effect_tick
    movzx eax, byte ptr [rip + noise_request]
    mov byte ptr [rip + noise_request], 0
    lea rdi, [rip + slots + S_SIZE]
    lea rsi, [rbx + V_SIZE * 4]
    call effect_tick
    shl dword ptr [rbx + V_SIZE * 4 + V_INC], 3

    # Music only sounds during play, and restarts with each game.
    xor eax, eax
    mov [rbx + V_AMP], eax
    mov [rbx + V_SIZE + V_AMP], eax
    mov [rbx + V_SIZE * 2 + V_AMP], eax
    mov al, [rip + game_mode]
    cmp al, MODE_PAUSED
    je .Ltick_done
    cmp al, MODE_PLAY
    jne .Lmusic_stop
    cmp byte ptr [rip + play_state], PS_CURTAIN
    je .Lmusic_stop
    cmp byte ptr [rip + music_on], 0
    je .Lmusic_stop
    cmp byte ptr [rip + music_playing], 0
    jne 1f
    mov byte ptr [rip + music_playing], 1
    mov dword ptr [rip + step_timer], 1
    lea rdi, [rip + tracks]
    lea rax, [rip + lead]
    mov [rdi + T_NEXT], rax
    lea rax, [rip + harmony]
    mov [rdi + T_SIZE + T_NEXT], rax
    lea rax, [rip + bass]
    mov [rdi + T_SIZE * 2 + T_NEXT], rax
    mov eax, 1
    mov [rdi + T_LEFT], eax
    mov [rdi + T_SIZE + T_LEFT], eax
    mov [rdi + T_SIZE * 2 + T_LEFT], eax
1:  xor ebp, ebp                    # ebp = 1 on a new step
    dec dword ptr [rip + step_timer]
    jnz 2f
    inc ebp
    mov eax, 8
    mov ecx, 5
    cmp byte ptr [rip + fast_music], 0
    cmovne eax, ecx
    mov [rip + step_timer], eax
2:  lea rdi, [rip + tracks]
    lea rdx, [rip + lead]
    mov r8d, 9
    mov r9d, 4                      # volume loses one unit every 2^2 frames
    call track_tick
    lea rdx, [rip + harmony]
    mov r8d, 4
    mov r9d, 1
    call track_tick
    lea rdx, [rip + bass]
    mov r8d, 12
    mov r9d, 6
    call track_tick
    jmp .Ltick_done
.Lmusic_stop:
    mov byte ptr [rip + music_playing], 0
.Ltick_done:
    pop r12
    pop rbp
    pop rbx
    ret

# effect_tick(eax requested id or 0, rdi slot, rsi voice)
effect_tick:
    test eax, eax
    jz 1f
    lea rdx, [rip + effect_table]
    movsxd rax, dword ptr [rdx + rax * 4]
    add rax, rdx
    mov [rdi + S_NEXT], rax
    mov dword ptr [rdi + S_LEFT], 1
1:  cmp dword ptr [rdi + S_LEFT], 0
    je 3f
    dec dword ptr [rdi + S_LEFT]
    jnz 4f
    mov rdx, [rdi + S_NEXT]
    movzx eax, byte ptr [rdx]
    cmp eax, END
    je 2f
    mov eax, [r12 + rax * 4]
    mov [rsi + V_INC], eax
    movzx eax, byte ptr [rdx + 1]
    imul eax, eax, AMPLITUDE
    mov [rsi + V_AMP], eax
    movzx eax, byte ptr [rdx + 2]
    mov [rdi + S_LEFT], eax
    add rdx, 3
    mov [rdi + S_NEXT], rdx
    ret
2:  mov dword ptr [rsi + V_AMP], 0
3:  ret
4:  # Keep the base increment: the caller scales the noise voice every frame.
    mov rdx, [rdi + S_NEXT]
    movzx eax, byte ptr [rdx - 3]
    mov eax, [r12 + rax * 4]
    mov [rsi + V_INC], eax
    ret

# track_tick(rdi track, rbx voice, rdx song start, r8d volume, r9d floor).
# Leaves rdi and rbx on the next track and voice.
track_tick:
    inc dword ptr [rdi + T_AGE]
    test ebp, ebp
    jz 3f
    dec dword ptr [rdi + T_LEFT]
    jnz 3f
    mov rcx, [rdi + T_NEXT]
    cmp byte ptr [rcx], END
    cmove rcx, rdx
    movzx eax, byte ptr [rcx + 1]
    mov [rdi + T_LEFT], eax
    mov dword ptr [rdi + T_AGE], 0
    movzx eax, byte ptr [rcx]
    add rcx, 2
    mov [rdi + T_NEXT], rcx
    xor ecx, ecx
    cmp eax, REST
    je 2f
    mov ecx, [r12 + rax * 4]
2:  mov [rbx + V_INC], ecx
3:  cmp dword ptr [rbx + V_INC], 0
    je 4f
    mov eax, [rdi + T_AGE]
    shr eax, 2
    sub r8d, eax
    cmp r8d, r9d
    cmovl r8d, r9d
    imul r8d, r8d, AMPLITUDE
    mov [rbx + V_AMP], r8d
4:  add rdi, T_SIZE
    add rbx, V_SIZE
    ret

# void audio_mix(int16_t *out, int count)
FUNC audio_mix
    push rbx
    lea rbx, [rip + voices]
    mov r11d, [rip + noise_state]
.Lsample:
    xor r8d, r8d
    # Pulses: voices 0, 1 and 3.
    mov rdx, rbx
    call mix_pulse
    lea rdx, [rbx + V_SIZE]
    call mix_pulse
    lea rdx, [rbx + V_SIZE * 3]
    call mix_pulse
    # Triangle: voice 2.
    mov eax, [rbx + V_SIZE * 2 + V_PHASE]
    add eax, [rbx + V_SIZE * 2 + V_INC]
    mov [rbx + V_SIZE * 2 + V_PHASE], eax
    sar eax, 16
    mov ecx, eax
    neg ecx
    cmovns eax, ecx                 # absolute value
    sub eax, 16384
    imul eax, [rbx + V_SIZE * 2 + V_AMP]
    sar eax, 14
    add r8d, eax
    # Noise: voice 4 clocks a 15-bit shift register.
    mov eax, [rbx + V_SIZE * 4 + V_INC]
    add [rbx + V_SIZE * 4 + V_PHASE], eax
    jnc 1f
    mov eax, r11d
    shr eax, 1
    mov ecx, eax
    xor ecx, r11d
    and ecx, 1
    shl ecx, 14
    or eax, ecx
    mov r11d, eax
1:  mov eax, [rbx + V_SIZE * 4 + V_AMP]
    mov ecx, eax
    neg ecx
    test r11d, 1
    cmovz eax, ecx
    add r8d, eax
    mov [rdi], r8w
    add rdi, 2
    dec esi
    jnz .Lsample
    mov [rip + noise_state], r11d
    pop rbx
    ret

# mix_pulse(rdx voice): adds one sample to r8d.
mix_pulse:
    mov eax, [rdx + V_PHASE]
    add eax, [rdx + V_INC]
    mov [rdx + V_PHASE], eax
    mov ecx, [rdx + V_AMP]
    mov r9d, ecx
    neg r9d
    cmp eax, [rdx + V_DUTY]
    cmovae ecx, r9d
    add r8d, ecx
    ret

.section .rodata
.balign 4
# Phase increment per sample (2^32 * frequency / 44100), C2 to B6.
note_table:
    .long 6370030, 6748811, 7150117, 7575285, 8025735, 8502970, 9008582, 9544261, 10111792, 10713070, 11350103, 12025015
    .long 12740059, 13497623, 14300233, 15150569, 16051469, 17005939, 18017165, 19088521, 20223584, 21426141, 22700205, 24050030
    .long 25480119, 26995246, 28600467, 30301139, 32102938, 34011878, 36034330, 38177043, 40447168, 42852281, 45400411, 48100060
    .long 50960238, 53990491, 57200933, 60602278, 64205876, 68023757, 72068660, 76354085, 80894335, 85704563, 90800821, 96200119
    .long 101920476, 107980983, 114401866, 121204555, 128411753, 136047513, 144137319, 152708170, 161788671, 171409126, 181601643, 192400238

effect_table:
    .long 0
    .long fx_cursor - effect_table
    .long fx_select - effect_table
    .long fx_shift - effect_table
    .long fx_tetris - effect_table
    .long fx_rotate - effect_table
    .long fx_level - effect_table
    .long fx_lock - effect_table
    .long fx_pause - effect_table
    .long fx_flash - effect_table
    .long fx_row - effect_table
    .long fx_gameover - effect_table

# (note, volume, frames) triples.
fx_cursor:   .byte 48, 8, 2, END
fx_select:   .byte 43, 9, 3, 48, 9, 4, END
fx_shift:    .byte 36, 6, 2, END
fx_tetris:   .byte 36, 12, 3, 40, 12, 3, 43, 12, 3, 48, 12, 3, 52, 12, 3, 55, 12, 8, END
fx_rotate:   .byte 45, 7, 1, 50, 7, 2, END
fx_level:    .byte 43, 11, 4, 48, 11, 4, 52, 11, 4, 55, 11, 8, END
fx_lock:     .byte 30, 9, 2, 18, 6, 3, END
fx_pause:    .byte 48, 9, 4, 43, 9, 4, 48, 9, 4, END
fx_flash:    .byte 55, 8, 2, END
fx_row:      .byte 40, 9, 3, 45, 9, 3, 50, 9, 3, END
fx_gameover: .byte 45, 12, 6, 36, 10, 8, 28, 8, 12, 20, 5, 20, END

.equ E4, 28
.equ G4, 31
.equ Gs4, 32
.equ A4, 33
.equ B4, 35
.equ C5, 36
.equ D5, 38
.equ E5, 40
.equ F5, 41
.equ G5, 43
.equ A5, 45

# The song: 16 bars of 8 steps. Each track is a list of (note, steps) pairs.
.globl lead, harmony, bass
lead:
    .byte A4, 1, C5, 1, E5, 2, D5, 1, C5, 1, B4, 2
    .byte D5, 2, F5, 1, E5, 1, D5, 2, A4, 2
    .byte B4, 1, D5, 1, G5, 2, F5, 1, D5, 1, B4, 2
    .byte E5, 3, C5, 1, G4, 4
    .byte A4, 1, C5, 1, F5, 2, E5, 1, C5, 1, A4, 2
    .byte D5, 1, E5, 1, F5, 2, A5, 2, F5, 2
    .byte E5, 2, D5, 1, B4, 1, Gs4, 2, B4, 2
    .byte A4, 6, REST, 2
    .byte C5, 4, A4, 4
    .byte D5, 4, B4, 4
    .byte E5, 4, C5, 2, E5, 2
    .byte A5, 6, G5, 2
    .byte F5, 2, E5, 2, C5, 2, A4, 2
    .byte D5, 2, F5, 2, A5, 4
    .byte Gs4, 2, B4, 2, D5, 2, E5, 2
    .byte E5, 1, D5, 1, B4, 1, Gs4, 1, E4, 4
    .byte END

.macro CHORD a, b, c
    .byte \a, 1, \b, 1, \c, 1, \b, 1, \a, 1, \b, 1, \c, 1, \b, 1
.endm
.macro CHORD_AM
    CHORD 21, 24, 28
.endm
.macro CHORD_DM
    CHORD 21, 26, 29
.endm
.macro CHORD_G
    CHORD 19, 23, 26
.endm
.macro CHORD_C
    CHORD 19, 24, 28
.endm
.macro CHORD_F
    CHORD 21, 24, 29
.endm
.macro CHORD_E
    CHORD 20, 23, 28
.endm
harmony:
    CHORD_AM
    CHORD_DM
    CHORD_G
    CHORD_C
    CHORD_F
    CHORD_DM
    CHORD_E
    CHORD_AM
    CHORD_F
    CHORD_G
    CHORD_AM
    CHORD_AM
    CHORD_F
    CHORD_DM
    CHORD_E
    CHORD_E
    .byte END

# Root, octave, root, fifth.
.macro BASS_BAR roots:vararg
    .irp root, \roots
    .byte \root, 2, \root + 12, 2, \root, 2, \root + 7, 2
    .endr
.endm
bass:
    BASS_BAR 9, 14, 7, 12, 5, 14, 4, 9
    BASS_BAR 5, 7, 9, 9, 5, 14, 4, 4
    .byte END

.section .note.GNU-stack, "", @progbits
