import ctypes
import random
import threading
import time

import numpy as np
import pytest

import bot.__main__ as launcher
from bot import planner
from bot.pilot import Game, Pilot
from helpers import *


@pytest.fixture
def board():
    return np.zeros(planner.ROWS, np.int64)


@pytest.fixture
def playing(game):
    game.new_game(level=18)
    game.game_mode = PLAY
    return game


def fill(board, rows, hole):
    for row in rows:
        board[planner.MARGIN + row] = planner.FULL & ~(1 << hole)


def test_piece_shapes_match_the_game(lib):
    table = (ctypes.c_int8 * (19 * 12)).in_dll(lib, "orientation_table")
    for orientation, cells in enumerate(planner.CELLS):
        entry = table[orientation * 12:orientation * 12 + 12]
        assert sorted(cells) == sorted(zip(entry[0::3], entry[2::3]))


def test_rotations_match_the_game(lib):
    table = (ctypes.c_uint8 * (19 * 2)).in_dll(lib, "rotation_table")
    for orientation in range(19):
        assert planner.COUNTER_CLOCKWISE[orientation] == table[orientation * 2]
        assert planner.CLOCKWISE[orientation] == table[orientation * 2 + 1]


@pytest.mark.parametrize("level, frames", [(0, 48), (18, 3), (19, 2), (28, 2), (29, 1), (38, 1), (39, 0), (200, 0)])
def test_gravity(level, frames):
    assert planner.frames_per_row(level) == frames


@pytest.mark.parametrize("level", [9, 18, 19, 29, 39])
def test_predicted_landings_are_what_the_game_does(playing, level):
    """Steer to random targets on random boards and compare the locked field."""
    rng = random.Random(level)
    checked = 0
    for _ in range(60):
        playing.new_game(level=level)
        playing.game_mode = PLAY
        holes = [rng.randrange(10) for _ in range(20)]
        top = rng.randrange(8, 20)
        for row in range(20):
            playing.fill_row(row, holes=range(10) if row < top else {holes[row], rng.randrange(10)})
        piece = rng.randrange(7)
        turns = rng.randrange(planner.TURNS[piece])
        orientation = planner.CYCLE[piece, turns]
        x = rng.randint(planner.MIN_X[orientation], planner.MAX_X[orientation])
        playing.place(int(planner.CYCLE[piece, 0]), 5, 0)
        pilot = Pilot(Game(playing.lib))
        board = pilot.game.board()
        gravity = planner.frames_per_row(level)
        y = planner.landing_row(board, piece, turns, x, gravity)
        pilot.was_active, pilot.target = True, (orientation, x)
        while playing.play_state == ACTIVE:
            playing.lib.game_frame(pilot.frame())
        landed = playing.current_piece, playing.tetrimino_x
        if y >= 0:
            checked += 1
            assert (*landed, playing.tetrimino_y) == (orientation, x, y)
        else:
            assert landed != (orientation, x)
    assert checked > 15


def test_out_of_reach_spots_are_rejected(board):
    # Ten rows high on the left: five taps take too long at two rows per frame.
    fill(board, range(10, 20), hole=9)
    assert planner.landing_row(board, 6, 1, 0, 0) == -1
    assert planner.landing_row(board, 6, 1, 0, 3) >= 0
    board[planner.MARGIN] = planner.FULL
    assert planner.landing_row(board, 0, 0, 5, 3) == -1


def test_place_clears_lines(board):
    fill(board, range(16, 20), hole=9)
    board[planner.MARGIN + 15] = 1
    after = np.empty_like(board)
    assert planner.place(board, 17, 9, 18, after) == (4, 4)
    assert after[-1] == 1 and after[:-1].sum() == 0


def test_evaluation_prefers_clean_boards(board):
    clean, holed, tall = board.copy(), board.copy(), board.copy()
    fill(clean, [19], hole=9)
    fill(holed, [18], hole=9)
    fill(tall, range(6, 20), hole=9)
    for weights in (planner.SCORING, planner.SURVIVAL):
        assert planner.evaluate(clean, weights) > planner.evaluate(holed, weights)
    assert planner.evaluate(clean, planner.SCORING) > planner.evaluate(tall, planner.SCORING)


@pytest.mark.parametrize("beam", [0, 2])
def test_takes_the_tetris(board, beam):
    fill(board, range(16, 20), hole=9)
    assert planner.choose(board, 6, 0, 3, 3, planner.SCORING, beam) == (17, 9)


def test_topped_out_board_has_no_move(board):
    board[:] = planner.FULL & ~1
    assert planner.choose(board, 0, 1, 1, 1, planner.SCORING, 0)[0] == -1


def test_keeps_the_best_current_spot_when_the_next_piece_is_doomed(board):
    fill(board, range(1, 20), hole=0)
    assert planner.choose(board, 6, 0, 1, 1, planner.SCORING, 2)[0] in (17, 18)


@pytest.mark.parametrize("level, lines, cleared, expected", [
    (18, 129, 1, 19), (18, 119, 1, 18), (0, 8, 4, 1), (38, 329, 1, 39), (18, 130, 0, 18),
])
def test_level_rule_matches_the_game(level, lines, cleared, expected):
    assert planner.level_after(level, lines, cleared) == expected


def test_simulated_games():
    score, lines, pieces, _ = planner.simulate(1, 18, 25, 10 ** 6, planner.SCORING, planner.SURVIVAL, 0)
    assert pieces == 25 and lines <= 10 and score <= 1200 * 19 * 2
    assert planner.simulate(1, 39, 25, 1, planner.SCORING, planner.SURVIVAL, 0)[1] <= 4
    doomed = np.zeros(planner.FEATURES)
    doomed[0] = 1.0                 # reward high landings
    assert planner.simulate(1, 29, 200, 10 ** 6, doomed, doomed, 0)[2] < 200


def run(game, pilot, frames):
    for _ in range(frames):
        game.lib.game_frame(pilot.frame())


@pytest.mark.parametrize("level", [0, 9, 18, 15])
def test_starts_at_the_requested_level(game, level):
    pilot = Pilot(Game(game.lib), level, beam=0)
    for _ in range(40):
        run(game, pilot, 1)
        if game.game_mode == PLAY:
            break
    assert (game.game_mode, game.level_number) == (PLAY, level)


def test_plays_cleanly_from_the_start(game):
    pilot = Pilot(Game(game.lib), 19, beam=0)
    run(game, pilot, 1200)
    statistics = sum(int(f"{game.piece_stats[i * 2]:x}") for i in range(7))
    assert statistics > 20
    assert game.play_state != CURTAIN_STATE
    board = pilot.game.board()
    heights = planner.ROWS - np.flatnonzero(board)[0]
    assert heights < 12


def test_hurries_when_the_next_level_is_near(playing):
    playing.lines = bytes([0x28, 1])
    pilot = Pilot(Game(playing.lib), beam=0)
    assert pilot.choose()[0] >= 0


def test_restarts_after_a_game_over(playing):
    results = []
    pilot = Pilot(Game(playing.lib), beam=0, on_game_over=lambda game: results.append(game.lines))
    playing.play_state = CURTAIN_STATE
    playing.curtain_row = 19
    playing.lines = bytes([0x42, 3])
    run(playing, pilot, 30)
    assert results == [342]
    assert playing.game_mode == PLAY and playing.line_count == 0


def test_gives_up_quietly_when_nothing_fits(playing):
    pilot = Pilot(Game(playing.lib), beam=0)
    pilot.was_active, pilot.target = True, (-1, 0)
    assert pilot.frame() == 0


def test_the_user_can_pause(playing):
    pilot = Pilot(Game(playing.lib), beam=0)
    playing.lib.game_frame(pilot.frame(START) & 0xFF)
    assert playing.game_mode == PAUSED
    assert pilot.frame(LEFT) == 0
    assert pilot.frame(START) == START


def test_the_launcher_plays_in_the_real_loop(lib, capsys):
    engine = Engine(lib)
    running = ctypes.c_int.in_dll(lib, "running")
    seen = []

    def quit_once_playing():
        deadline = time.monotonic() + 40
        while time.monotonic() < deadline and not (running.value and engine.game_mode == PLAY):
            time.sleep(0.01)
        seen.append((engine.game_mode, engine.level_number, engine.seed_input.hex()))
        running.value = 0

    running.value = 0
    engine.game_mode = TITLE
    watcher = threading.Thread(target=quit_once_playing)
    watcher.start()
    assert launcher.main(["--level", "19", "--seed", "C0FFEE"]) == 0
    watcher.join()
    assert seen == [(PLAY, 19, "c0ffee")]
    assert ctypes.c_void_p.in_dll(lib, "input_hook").value is None


@pytest.mark.parametrize("arguments", [["--level", "20"], ["--seed", "12"], ["--seed", "xyz"]])
def test_bad_arguments(arguments):
    with pytest.raises(SystemExit):
        launcher.parse_arguments(arguments)


def test_scoreboard(playing, capsys):
    board = launcher.Scoreboard()
    playing.score = bcd(1234567, 4)
    board(Game(playing.lib))
    playing.score = bcd(1000, 4)
    board(Game(playing.lib))
    output = capsys.readouterr().out
    assert "game 1: score 1,234,567" in output and "game 2: score 1,000" in output
    assert output.count("best 1,234,567") == 2
