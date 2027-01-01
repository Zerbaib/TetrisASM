/*
 * Test-only instruction coverage for the assembly library.
 *
 * Every instruction gets a one-shot int3. The first time it is reached, the
 * SIGTRAP handler records the hit, restores the original byte and resumes.
 */
#define _GNU_SOURCE
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <ucontext.h>
#include <unistd.h>

static uint8_t *text_base;
static size_t text_size;
static uint8_t *saved; /* original byte per text offset */
static uint8_t *state; /* 0: not an instruction, 1: armed, 2: hit */

static void on_trap(int sig, siginfo_t *info, void *context)
{
    (void)info;
    greg_t *regs = ((ucontext_t *)context)->uc_mcontext.gregs;
    size_t offset = (size_t)((uint8_t *)regs[REG_RIP] - 1 - text_base);

    if (offset >= text_size || state[offset] == 0) {
        signal(sig, SIG_DFL);
        raise(sig);
        return;
    }
    text_base[offset] = saved[offset];
    state[offset] = 2;
    regs[REG_RIP] -= 1;
}

int trace_start(uint8_t *base, size_t size, const uint32_t *offsets, size_t count)
{
    uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE);
    uintptr_t start = (uintptr_t)base & ~(page - 1);
    struct sigaction action = {0};

    text_base = base;
    text_size = size;
    saved = calloc(size, 1);
    state = calloc(size, 1);
    if (!saved || !state)
        return -1;
    action.sa_sigaction = on_trap;
    action.sa_flags = SA_SIGINFO | SA_NODEFER;
    if (sigaction(SIGTRAP, &action, NULL))
        return -1;
    if (mprotect((void *)start, (uintptr_t)base + size - start,
                 PROT_READ | PROT_WRITE | PROT_EXEC))
        return -1;
    for (size_t i = 0; i < count; i++) {
        saved[offsets[i]] = base[offsets[i]];
        state[offsets[i]] = 1;
        base[offsets[i]] = 0xCC;
    }
    return 0;
}

int trace_hit(uint32_t offset)
{
    return state[offset] == 2;
}
