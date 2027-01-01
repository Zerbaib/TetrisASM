import pytest

from helpers import *


def open_menu(game):
    game.press(START)
    assert game.game_mode == MENU


def start(game, held=0):
    open_menu(game)
    game.press(START, held)
    assert game.game_mode == PLAY


def test_default_level_is_8_and_18_with_a(game):
    start(game)
    assert game.level_number == 8
    game.lib.game_reset()
    start(game, held=A)
    assert game.level_number == 18


@pytest.mark.parametrize("level, button, expected", [
    (0, RIGHT, 1), (9, RIGHT, 9), (1, LEFT, 0), (0, LEFT, 0), (2, DOWN, 7), (7, DOWN, 7),
    (7, UP, 2), (2, UP, 2), (3, A, 3),
])
def test_level_grid(game, level, button, expected):
    open_menu(game)
    game.start_level = level
    game.press(button)
    assert game.start_level == expected


def test_b_goes_back_to_the_title(game):
    open_menu(game)
    game.press(B)
    assert game.game_mode == TITLE


def test_title_ignores_other_buttons(game):
    game.press(A)
    assert game.game_mode == TITLE


@pytest.mark.parametrize("presses, seed", [
    ([UP], "100000"), ([DOWN], "F00000"), ([RIGHT, UP], "010000"), ([RIGHT, DOWN], "0F0000"),
    ([LEFT, UP, UP], "000002"), ([RIGHT] * 6 + [UP], "100000"), ([LEFT, LEFT, UP], "000010"),
    ([A], "000000"),
])
def test_seed_editor(game, presses, seed):
    open_menu(game)
    game.press(SELECT)
    for button in presses:
        game.press(button)
    assert game.seed_input.hex().upper() == seed


def test_seed_editor_draws_a_random_seed(game):
    open_menu(game)
    game.press(SELECT)
    game.press(B)
    assert game.game_mode == MENU
    assert game.lib.seed_enabled()


def test_two_players_with_one_seed_get_the_same_pieces(game):
    def play(wait):
        game.lib.game_reset()
        for _ in range(wait):
            game.lib.game_frame(0)
        open_menu(game)
        game.seed_input = bytes.fromhex("C0FFEE")
        game.press(START)
        pieces = [game.current_piece, game.next_piece]
        for _ in range(8):
            game.play_state = SPAWN
            game.vram_row = 32
            game.lib.game_frame(0)
            pieces.append(game.next_piece)
        return pieces

    assert play(0) == play(37)


def test_pause_freezes_the_game_and_hides_the_board(game):
    start(game)
    game.press(START)
    assert game.game_mode == PAUSED
    before = (game.tetrimino_y, game.fall_timer, game.autorepeat_y)
    for _ in range(50):
        game.lib.game_frame(0)
    assert (game.tetrimino_y, game.fall_timer, game.autorepeat_y) == before
    assert set(game.pixels()) == {0xFF000000, 0xFFECEEEC}
    game.press(START)
    assert game.game_mode == PLAY


def test_no_pause_during_the_curtain(game):
    start(game)
    game.play_state = CURTAIN_STATE
    game.press(START)
    assert game.game_mode == PLAY


def test_select_toggles_the_next_piece(game):
    start(game)
    game.press(SELECT)
    assert game.hide_next == 1
    hidden = list(game.pixels())
    game.press(SELECT)
    assert game.hide_next == 0
    assert list(game.pixels()) != hidden


def test_reset_combo_returns_to_the_title(game):
    start(game)
    game.press(START, held=A | B | SELECT)
    assert game.game_mode == TITLE


def test_leaving_during_a_tetris_flash_stops_the_flash(game):
    start(game)
    game.tetris_flash = 1
    game.press(START, held=A | B | SELECT)
    assert (game.game_mode, game.tetris_flash) == (TITLE, 0)


def test_game_over_saves_the_top_score_and_returns_to_the_menu(game):
    start(game)
    game.score = bcd(1234567, 4)
    game.play_state = ENDED
    game.press(0)
    assert game.game_mode == MENU
    assert game.top_score == bcd(1234567, 4)
    game.press(START)
    assert game.game_mode == PLAY
    game.score = bcd(10, 4)
    game.play_state = ENDED
    game.press(0)
    assert game.top_score == bcd(1234567, 4)


def test_opposite_directions_cancel_out(game):
    game.lib.game_frame(LEFT | RIGHT | A)
    assert game.buttons_held == A
    game.lib.game_frame(UP | DOWN | B)
    assert game.buttons_held == B
