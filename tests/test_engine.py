import pytest

from helpers import *

GRAVITY = [48, 43, 38, 33, 28, 23, 18, 13, 8, 6, 5, 5, 5, 4, 4, 4, 3, 3, 3] + [2] * 10 + [1] * 10
SPAWN_ORDER = [T, J, Z, O, S, L, I]


def lfsr(state):
    value = state[0] << 8 | state[1]
    bit = (value >> 9 ^ value >> 1) & 1
    value = value >> 1 | bit << 15
    return [value >> 8, value & 0xFF]


def clear_lines(engine, count):
    """Lock a vertical I piece into a well so that it completes count rows."""
    for row in range(20):
        engine.fill_row(row, holes=range(10))
    for row in range(16, 20):
        engine.fill_row(row, holes=(9,) if row >= 20 - count else (0, 9))
    engine.place(I_VERTICAL, 9, 18)
    engine.play_state = ACTIVE
    engine.fall_timer = 60
    engine.run_until(SPAWN)


# Random generator

def test_rng_matches_the_reference_lfsr(engine):
    state = [0x89, 0x88]
    engine.rng_seed = bytes(state)
    for _ in range(2000):
        state = lfsr(state)
        engine.lib.rng_next(engine.raw("rng_seed"))
        assert list(engine.rng_seed) == state


def reference_pick(state, last):
    state[2] = (state[2] + 1) & 0xFF
    index = (state[0] + state[2]) & 7
    if index == 7 or SPAWN_ORDER[index] == last:
        state[:2] = lfsr(state)
        index = ((state[0] & 7) + last) % 7
    return SPAWN_ORDER[index]


@pytest.mark.parametrize("seed", ["123456", "ABCD00", "0200F7", "FFFFFF"])
def test_seeded_sequence(engine, seed):
    engine.new_game(seed=seed)
    engine.set_seed = bytes.fromhex(seed)
    engine.spawn_id = 0
    state, last = list(bytes.fromhex(seed)), 0
    steps = (state[2] >> 4 or 16) + 3
    for _ in range(500):
        for _ in range(steps):
            state[:2] = lfsr(state)
        last = reference_pick(state, last)
        assert engine.lib.choose_piece() == last


def test_seeded_games_get_the_same_pieces_whatever_the_timing(engine):
    def pieces(delay):
        engine.new_game(seed="5EED42")
        result = []
        for _ in range(30):
            for _ in range(delay):
                engine.lib.rng_next(engine.raw("rng_seed"))
            result.append(engine.lib.choose_piece())
        return result

    assert pieces(1) == pieces(7)


@pytest.mark.parametrize("seed, enabled", [("0000FF", 0), ("0001FF", 0), ("000200", 1), ("010000", 1)])
def test_seeds_without_entropy_mean_random(engine, seed, enabled):
    engine.seed_input = bytes.fromhex(seed)
    assert engine.lib.seed_enabled() == enabled


def test_random_mode_uses_the_frame_generator(engine):
    state = list(engine.rng_seed) + [engine.spawn_count]
    engine.lib.choose_piece()
    assert engine.spawn_count == state[2] + 1


# Movement

def test_das_shifts_on_press_then_after_16_frames_then_every_6(engine):
    engine.new_game(level=0)
    engine.place(T, 1, 5)
    moves = []
    for frame in range(40):
        before = engine.tetrimino_x
        engine.frame(RIGHT)
        if engine.tetrimino_x != before:
            moves.append(frame)
    assert moves == [0, 16, 22, 28, 34]


def test_wall_charge_fills_das(engine):
    engine.place(T, 1, 5)
    engine.frame(LEFT)
    assert (engine.tetrimino_x, engine.autorepeat_x) == (1, 16)


def test_das_survives_the_next_piece_and_a_neutral_pad(engine):
    engine.autorepeat_x = 10
    engine.frame()
    assert engine.autorepeat_x == 10


def test_down_blocks_horizontal_moves(engine):
    engine.place(T, 5, 5)
    engine.frame(DOWN | LEFT)
    assert engine.tetrimino_x == 5


@pytest.mark.parametrize("button, expected", [(A, 3), (B, 1), (A | B, 3)])
def test_rotation_direction(engine, button, expected):
    engine.place(T, 5, 5)
    engine.frame(button)
    assert engine.current_piece == expected


def test_holding_rotate_turns_once(engine):
    engine.new_game(level=0)
    engine.place(T, 5, 5)
    engine.frame(A, count=5)
    assert engine.current_piece == 3


def test_there_is_no_wall_kick(engine):
    engine.place(I_VERTICAL, 0, 5)
    engine.frame(A)
    assert engine.current_piece == I_VERTICAL


@pytest.mark.parametrize("piece, x, y, valid", [
    (O, 1, 18, 1), (O, 1, 19, 0), (O, 0, 5, 0), (O, 9, 5, 1), (O, 10, 5, 0),
    (I_VERTICAL, 0, 0, 1), (I, 2, 0, 1), (I, 1, 0, 0), (I, 9, 0, 0),
])
def test_position_bounds(engine, piece, x, y, valid):
    engine.place(piece, x, y)
    assert engine.lib.is_position_valid() == valid


# Falling

@pytest.mark.parametrize("level, frames", list(enumerate(GRAVITY)))
def test_gravity(engine, level, frames):
    engine.new_game(level=level)
    engine.place(T, 5, 0)
    engine.frame(count=frames - 1)
    assert engine.tetrimino_y == 0
    engine.frame()
    assert engine.tetrimino_y == 1


def test_level_39_falls_two_cells_per_frame(engine):
    engine.new_game(level=39)
    engine.place(T, 5, 0)
    engine.frame(count=3)
    assert engine.tetrimino_y == 6


def test_reaching_level_39_enables_the_super_killscreen(engine):
    engine.new_game(level=38)
    engine.lines = bytes([0x89, 3])
    clear_lines(engine, 1)
    assert (engine.level_number, engine.super_killscreen) == (39, 1)


def test_first_piece_waits_96_frames(engine):
    engine.new_game(level=29)
    engine.autorepeat_y = 0xA0
    engine.frame(count=96)
    assert engine.tetrimino_y == 0
    engine.frame()
    assert engine.tetrimino_y == 1


def test_down_skips_the_initial_wait(engine):
    engine.new_game(level=0)
    engine.autorepeat_y = 0xA0
    engine.frame(DOWN)
    assert engine.autorepeat_y == 1


def test_soft_drop_moves_every_two_frames_and_scores(engine):
    engine.new_game(level=0)
    engine.place(T, 5, 0)
    engine.frame(DOWN, count=3)
    assert engine.tetrimino_y == 1
    engine.frame(DOWN, count=2)
    assert (engine.tetrimino_y, engine.hold_down_points) == (2, 2)
    engine.frame()
    assert engine.hold_down_points == 0


def test_soft_drop_needs_a_fresh_press_without_direction(engine):
    engine.new_game(level=0)
    engine.place(T, 5, 0)
    engine.buttons_held = DOWN
    engine.frame(DOWN, count=10)
    assert engine.tetrimino_y == 0
    engine.frame(LEFT)
    engine.frame(LEFT | DOWN, count=10)
    assert engine.tetrimino_y == 0


# Locking and entry delay

@pytest.mark.parametrize("bottom_row, delay", [
    (19, 10), (18, 10), (17, 12), (14, 12), (13, 14), (10, 14), (9, 16), (6, 16), (5, 18), (2, 18),
])
def test_entry_delay_depends_on_the_lock_height(engine, bottom_row, delay):
    if bottom_row < 19:
        engine.fill_row(bottom_row + 1, holes=(0,))
    engine.place(I, 5, bottom_row)
    engine.fall_timer = 60
    engine.frame()
    assert engine.play_state == LOCK
    assert engine.run_until(ACTIVE) == delay


def test_lock_writes_the_piece_and_spawns_the_next(engine):
    upcoming = engine.next_piece
    engine.place(O, 5, 18)
    engine.fall_timer = 60
    engine.frame()
    engine.run_until(ACTIVE)
    assert [i for i in range(200) if engine.playfield[i] != EMPTY] == [184, 185, 194, 195]
    assert (engine.current_piece, engine.tetrimino_x, engine.tetrimino_y) == (upcoming, 5, 0)


def test_pieces_keep_their_cells_above_the_field(engine):
    engine.fill_row(2, holes=(0,))
    engine.place(I_VERTICAL, 5, 0)
    engine.fall_timer = 60
    engine.frame()
    engine.run_until(SPAWN)
    assert engine.playfield[5] == WHITE
    assert engine.playfield[251] == WHITE


# Lines, level, score

@pytest.mark.parametrize("count, base", [(1, 40), (2, 100), (3, 300), (4, 1200)])
@pytest.mark.parametrize("level", [0, 18, 29])
def test_line_scores(engine, count, base, level):
    engine.new_game(level=level)
    clear_lines(engine, count)
    assert (engine.points, engine.line_count) == (base * (level + 1), count)


def test_rows_above_a_clear_move_down(engine):
    engine.fill_row(18, holes=(3, 4))
    engine.fill_row(19, holes=(4,))
    engine.place(I_VERTICAL, 4, 18)
    engine.fall_timer = 60
    engine.run_until(SPAWN)
    assert [i for i in range(190, 200) if engine.playfield[i] == EMPTY] == [193]


def test_clearing_the_top_row_moves_the_whole_field(engine):
    # NES quirk: the full row is copied onto row 1 and counted a second time.
    engine.fill_row(0, holes=(4,))
    engine.fill_row(2, holes=(0,))
    engine.place(I_VERTICAL, 4, 0)
    engine.fall_timer = 60
    engine.run_until(SPAWN)
    assert engine.line_count == 2
    assert [i for i in range(30, 40) if engine.playfield[i] == EMPTY] == [30]


def test_line_clear_animation_opens_from_the_centre(engine):
    for row in range(16, 20):
        engine.fill_row(row, holes=(9,))
    engine.vram_row = 0
    engine.lib.update_screen()
    engine.place(I_VERTICAL, 9, 18)
    engine.fall_timer = 60
    engine.run_until(CLEARING)
    widths = set()
    while engine.play_state == CLEARING:
        engine.frame()
        cleared = [i % 10 for i in range(190, 200) if engine.screen_field[i] == 0xFF]
        assert cleared == [c for c in range(10) if min(cleared) <= c <= max(cleared)] if cleared else True
        widths.add(len(cleared))
    assert widths >= {2, 4, 6, 8, 10}


def test_tetris_flashes(engine):
    flashes = 0
    for row in range(16, 20):
        engine.fill_row(row, holes=(9,))
    engine.place(I_VERTICAL, 9, 18)
    engine.fall_timer = 60
    for _ in range(40):
        engine.frame()
        flashes += engine.tetris_flash
    assert flashes >= 4


@pytest.mark.parametrize("start, lines, expected", [
    (0, 9, 1), (9, 99, 10), (18, 129, 19), (18, 119, 18), (19, 139, 20), (19, 129, 19), (28, 229, 29),
])
def test_level_transitions(engine, start, lines, expected):
    engine.new_game(level=start)
    engine.lines = bytes([int(str(lines % 100), 16), lines // 100])
    clear_lines(engine, 1)
    assert engine.level_number == expected
    assert engine.line_count == lines + 1


def test_soft_drop_points(engine):
    engine.score = bcd(1234, 4)
    engine.hold_down_points = 8
    engine.lib.add_points()
    assert (engine.points, engine.hold_down_points) == (1241, 0)


def test_soft_drop_crossing_a_hundred_loses_the_ones_digit(engine):
    engine.score = bcd(8596, 4)
    engine.hold_down_points = 8
    engine.lib.add_points()
    assert engine.points == 8600


def test_score_goes_past_the_maxout(engine):
    engine.score = bcd(999000, 4)
    engine.level_number = 28
    engine.completed_lines = 4
    engine.lib.add_points()
    assert engine.points == 999000 + 1200 * 29


def test_score_rolls_over_in_decimal_past_ten_million(engine):
    engine.score = bcd(9990000, 4)
    engine.level_number = 99
    engine.completed_lines = 4
    engine.lib.add_points()
    assert engine.score == bcd(10110000, 4)


def test_piece_statistics_carry_in_decimal(engine):
    engine.piece_stats = bytes(14)
    for _ in range(123):
        engine.lib.count_piece(I)
    assert engine.piece_stats == bytes(12) + b"\x23\x01"


# Game over

def test_top_out_closes_the_curtain_then_waits_for_start(engine):
    engine.fill_row(0, holes=(0,))
    engine.fill_row(1, holes=(0,))
    engine.place(O, 5, 0)
    engine.fall_timer = 60
    engine.run_until(CURTAIN_STATE)
    engine.frame(count=150)
    assert engine.screen_field[:200] == bytes([CURTAIN]) * 200
    assert engine.play_state == CURTAIN_STATE
    engine.frame(START)
    assert engine.play_state == ENDED
    engine.frame()
    assert engine.play_state == ENDED


def test_music_speeds_up_when_the_stack_is_high(engine):
    engine.fill_row(5, holes=range(9))
    engine.place(O, 2, 18)
    engine.fall_timer = 60
    engine.run_until(SPAWN)
    assert engine.fast_music == 1
