import pytest

from helpers import *

INK = 0xFFECEEEC
LIGHT_18, DARK_18 = 0xFF982220, 0xFF3032EC


@pytest.fixture
def board(game):
    game.new_game(level=18)
    game.game_mode = PLAY
    game.current_piece = HIDDEN
    return game


def region(pixels, x, y, width, height):
    return [pixels[(y + j) * 256 + x + i] for j in range(height) for i in range(width)]


@pytest.mark.parametrize("tile, colors", [
    (WHITE, {INK, DARK_18, 0xFF000000}), (LIGHT, {INK, LIGHT_18, 0xFF000000}),
    (DARK, {INK, DARK_18, 0xFF000000}), (CURTAIN, {INK, LIGHT_18, DARK_18, 0xFF000000}),
    (EMPTY, {0xFF000000}), (0xFF, {0xFF000000}),
])
def test_tiles_use_the_level_palette(board, tile, colors):
    board.raw("screen_field")[57] = tile
    assert set(region(board.pixels(), 96 + 7 * 8, 48 + 5 * 8, 8, 8)) == colors


def test_palette_repeats_every_ten_levels(board):
    board.raw("screen_field")[0] = DARK
    first = region(board.pixels(), 96, 48, 8, 8)
    board.level_number = 28
    assert region(board.pixels(), 96, 48, 8, 8) == first
    board.level_number = 19
    assert region(board.pixels(), 96, 48, 8, 8) != first


def test_active_piece_is_drawn_at_its_position(board):
    board.place(O, 5, 10)
    pixels = board.pixels()
    lit = {(x, y) for y in range(20) for x in range(10)
           if pixels[(48 + y * 8 + 3) * 256 + 96 + x * 8 + 3] != 0xFF000000}
    assert lit == {(4, 10), (5, 10), (4, 11), (5, 11)}


def test_cells_above_the_field_are_not_drawn(board):
    board.place(I_VERTICAL, 5, 0)
    frame_row = region(board.pixels(), 96, 40, 80, 4)
    board.current_piece = HIDDEN
    assert region(board.pixels(), 96, 40, 80, 4) == frame_row


@pytest.mark.parametrize("piece", [T, J, Z, O, S, L, I])
def test_next_piece_stays_inside_its_box(board, piece):
    board.next_piece = piece
    shown = list(board.pixels())
    board.hide_next = 1
    hidden = list(board.pixels())
    changed = [i for i in range(256 * 240) if shown[i] != hidden[i]]
    assert changed
    assert all(187 <= i % 256 < 229 and 112 <= i // 256 < 141 for i in changed)


def test_score_shows_seven_digits(board):
    first = list(board.pixels())
    board.score = bcd(1000000, 4)
    second = list(board.pixels())
    changed = {i % 256 for i in range(256 * 240) if first[i] != second[i]}
    assert changed and min(changed) >= 191 and max(changed) < 199


def test_long_games_fit_the_panels(board):
    board.lines = bytes([0x99, 99])
    board.level_number = 200
    pixels = board.pixels()
    assert set(region(pixels, 181, 20, 2, 16)) == {0xFF38B4CC}
    assert INK in region(pixels, 200, 180, 8, 8)
    wide = region(pixels, 92, 24, 88, 8)
    board.lines = bytes([0x99, 9])
    assert region(board.pixels(), 92, 24, 88, 8) != wide


def test_scores_past_ten_million_show_every_digit(board):
    board.score = bcd(23456789, 4)
    pixels = board.pixels()
    assert INK in region(pixels, 187, 62, 5, 8)
    assert set(region(pixels, 251, 20, 2, 56)) == {0xFF38B4CC}


def test_seed_is_shown_when_active(board):
    plain = region(board.pixels(), 8, 44, 76, 32)
    board.seed_input = bytes.fromhex("ABCDEF")
    assert region(board.pixels(), 8, 44, 76, 32) != plain


def test_tetris_flash_lights_the_wall(board):
    assert board.pixels()[256 * 230 + 130] != INK
    board.tetris_flash = 1
    assert board.pixels()[256 * 230 + 130] == INK


@pytest.mark.parametrize("focus", [0, 1])
def test_menu_highlights_the_focused_field(game, focus):
    game.game_mode = MENU
    game.menu_focus = focus
    cursor = 0xFF38B4CC
    pixels = game.pixels()
    assert (cursor in region(pixels, 80, 72, 96, 34)) == (focus == 0)
    assert (cursor in region(pixels, 80, 142, 96, 13)) == (focus == 1)


def test_title_blinks(game):
    game.frame_counter = bytes([0, 0])
    shown = list(game.pixels())
    game.frame_counter = bytes([32, 0])
    assert list(game.pixels()) != shown


@pytest.mark.parametrize("mode", [TITLE, MENU])
def test_text_stays_inside_the_panels(game, mode):
    game.lib.game_frame(0)
    game.game_mode = mode
    pixels = game.pixels()
    walls = {0xFF545454, 0xFF3C3C3C}
    assert set(region(pixels, 0, 0, 12, 240)) <= walls
    assert set(region(pixels, 244, 0, 12, 240)) <= walls
