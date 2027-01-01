import contextlib
import ctypes
import ctypes.util
import threading
import time

import pytest

from helpers import *

sdl = ctypes.CDLL(ctypes.util.find_library("SDL2-2.0") or "libSDL2-2.0.so.0")
sdl.SDL_GetKeyboardState.restype = ctypes.POINTER(ctypes.c_uint8)
sdl.SDL_GameControllerGetJoystick.restype = ctypes.c_void_p
sdl.SDL_GameControllerGetJoystick.argtypes = [ctypes.c_void_p]
sdl.SDL_JoystickSetVirtualButton.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_uint8]

QUIT, KEYDOWN, PAD_REMOVED = 0x100, 0x300, 0x654
ESCAPE, F11 = 27, 0x40000044


def push(kind, which=0, repeat=0, keysym=0):
    event = (ctypes.c_uint8 * 64)()
    for offset, value in ((0, kind), (8, which), (20, keysym)):
        ctypes.c_uint32.from_buffer(event, offset).value = value
    event[13] = repeat
    sdl.SDL_PushEvent(event)


def wait_until(condition, timeout=5):
    deadline = time.monotonic() + timeout
    while not condition():
        assert time.monotonic() < deadline, "timed out"
        time.sleep(0.002)


def long_at(lib, name, kind=ctypes.c_int):
    return kind.in_dll(lib, name)


@contextlib.contextmanager
def running_game(lib):
    results = []
    long_at(lib, "running").value = 0
    thread = threading.Thread(target=lambda: results.append(lib.main()))
    thread.start()
    wait_until(lambda: long_at(lib, "running").value == 1)
    try:
        yield Engine(lib)
    finally:
        push(QUIT)
        thread.join(5)
    assert results == [0]


def test_runs_at_the_nes_frame_rate(lib):
    with running_game(lib) as game:
        time.sleep(0.1)
        first, started = int.from_bytes(game.frame_counter, "little"), time.monotonic()
        time.sleep(1)
        frames = int.from_bytes(game.frame_counter, "little") - first
        assert frames / (time.monotonic() - started) == pytest.approx(60.1, abs=2.5)


def test_a_stall_does_not_fast_forward(lib):
    with running_game(lib) as game:
        long_at(lib, "next_tick", ctypes.c_uint64).value = 1
        before = int.from_bytes(game.frame_counter, "little")
        time.sleep(0.2)
        assert int.from_bytes(game.frame_counter, "little") - before < 20


def test_keyboard(lib):
    keys = {82: UP, 81: DOWN, 80: LEFT, 79: RIGHT, 27: A, 29: B, 40: START, 225: SELECT, 229: SELECT}
    state = sdl.SDL_GetKeyboardState(None)
    for scancode, button in keys.items():
        state[scancode] = 1
        assert lib.read_buttons() == button
        state[scancode] = 0
    assert lib.read_buttons() == 0


def test_shortcuts(lib):
    with running_game(lib) as game:
        push(KEYDOWN, keysym=ord("m"))
        wait_until(lambda: game.music_on == 0)
        push(KEYDOWN, keysym=ord("m"), repeat=1)
        push(KEYDOWN, keysym=ord("q"))
        push(KEYDOWN, keysym=F11)
        wait_until(lambda: long_at(lib, "fullscreen").value)
        assert game.music_on == 0
        push(KEYDOWN, keysym=ESCAPE)
        wait_until(lambda: long_at(lib, "running").value == 0)


def test_gamepad_hotplug(lib):
    pad = long_at(lib, "gamepad", ctypes.c_void_p)
    with running_game(lib) as game:
        push(PAD_REMOVED, which=5)
        first = sdl.SDL_JoystickAttachVirtual(1, 6, 15, 0)
        assert first >= 0
        wait_until(lambda: pad.value)
        opened = pad.value
        sdl.SDL_JoystickAttachVirtual(1, 6, 15, 0)
        push(PAD_REMOVED, which=12345)
        sdl.SDL_JoystickSetVirtualButton(sdl.SDL_GameControllerGetJoystick(opened), 6, 1)
        wait_until(lambda: game.buttons_held == START)
        assert pad.value == opened
        sdl.SDL_JoystickDetachVirtual(0)
        wait_until(lambda: pad.value != opened)
    pad.value = None


def test_reports_a_missing_display(lib, monkeypatch):
    monkeypatch.setenv("SDL_VIDEODRIVER", "nonexistent")
    assert lib.main() == 1
