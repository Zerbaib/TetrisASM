.include "constants.inc"

.bss
VAR sfx_request

.text

# void play_sfx(int id): the last request of a frame wins, as on the NES.
FUNC play_sfx
    mov [rip + sfx_request], dil
    ret

.section .note.GNU-stack, "", @progbits
