import ctypes

import pytest

from helpers import *

MAX_AMPLITUDE = 5 * 15 * 350
CURSOR, SHIFT, TETRIS, LOCK_SOUND, FLASH, GAME_OVER = 1, 3, 4, 7, 9, 11


@pytest.fixture
def sound(game):
    """A game in progress, with effects and music stopped."""
    for _ in range(120):
        game.lib.audio_tick()
    game.new_game()
    return game


def amplitude(lib, voice):
    return (ctypes.c_uint32 * 20).in_dll(lib, "voices")[voice * 4 + 2]


def increment(lib, voice):
    return (ctypes.c_uint32 * 20).in_dll(lib, "voices")[voice * 4 + 1]


def mix(lib, count=735):
    buffer = (ctypes.c_int16 * count)()
    lib.audio_mix(buffer, count)
    return list(buffer)


def track(lib, name):
    """Return the (note, steps) pairs of a song track."""
    data = ctypes.cast(ctypes.addressof(ctypes.c_uint8.in_dll(lib, name)), ctypes.POINTER(ctypes.c_uint8))
    notes = []
    while data[len(notes) * 2] != 0xFF:
        notes.append((data[len(notes) * 2], data[len(notes) * 2 + 1]))
    return notes


def test_silence_when_nothing_plays(sound):
    assert set(mix(sound.lib)) == {0}


@pytest.mark.parametrize("name", ["lead", "harmony", "bass"])
def test_tracks_have_the_same_length(lib, name):
    notes = track(lib, name)
    assert sum(steps for _, steps in notes) == 16 * 8
    assert all(note < 60 or note == 0xFE for note, _ in notes)


@pytest.mark.parametrize("effect, voice", [
    (1, 3), (2, 3), (3, 3), (4, 3), (5, 3), (6, 3), (8, 3), (10, 3), (7, 4), (9, 4), (11, 4),
])
def test_effects_play_then_stop(sound, effect, voice):
    sound.lib.play_sfx(effect)
    sound.lib.audio_tick()
    assert amplitude(sound.lib, voice) > 0
    assert len(set(mix(sound.lib))) > 1
    for _ in range(60):
        sound.lib.audio_tick()
    assert amplitude(sound.lib, voice) == 0


def test_the_flash_does_not_cut_the_tetris_jingle(sound):
    sound.lib.play_sfx(TETRIS)
    sound.lib.play_sfx(FLASH)
    sound.lib.audio_tick()
    assert amplitude(sound.lib, 3) and amplitude(sound.lib, 4)


def test_noise_pitch_is_stable_while_held(sound):
    sound.lib.play_sfx(GAME_OVER)
    sound.lib.audio_tick()
    first = increment(sound.lib, 4)
    sound.lib.audio_tick()
    assert increment(sound.lib, 4) == first


def test_effect_pitch(sound):
    sound.lib.play_sfx(CURSOR)
    sound.lib.audio_tick()
    samples = mix(sound.lib, 44100)
    rising = sum(a < 0 < b for a, b in zip(samples, samples[1:]))
    assert rising == pytest.approx(1046.5, abs=2)


def test_music_plays_loops_and_speeds_up(sound):
    sound.game_mode = PLAY

    def song_length(fast):
        sound.music_playing = 0
        sound.fast_music = fast
        history = []
        for _ in range(2 * 128 * 8):
            sound.lib.audio_tick()
            history.append(tuple(increment(sound.lib, v) for v in range(3)))
        length = 128 * (5 if fast else 8)
        assert history[:length] == history[length:2 * length]
        assert history[:length // 2] != history[length // 2:length]

    song_length(0)
    song_length(1)
    assert max(map(abs, mix(sound.lib))) <= MAX_AMPLITUDE


@pytest.mark.parametrize("change", [
    {"game_mode": PAUSED}, {"game_mode": MENU}, {"play_state": CURTAIN_STATE}, {"music_on": 0},
])
def test_music_is_silent_outside_play(sound, change):
    sound.game_mode = PLAY
    sound.lib.audio_tick()
    assert amplitude(sound.lib, 0) > 0
    for name, value in change.items():
        setattr(sound, name, value)
    sound.lib.audio_tick()
    assert [amplitude(sound.lib, voice) for voice in range(3)] == [0, 0, 0]


def test_works_without_an_audio_device(sound, monkeypatch):
    monkeypatch.setenv("SDL_AUDIODRIVER", "nonexistent")
    sound.lib.audio_open()
    assert ctypes.c_uint32.in_dll(sound.lib, "audio_device").value == 0
    sound.lib.audio_frame()
    sound.lib.audio_close()
