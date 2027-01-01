"""Chooses where to put a piece. Compiled with Numba.

Only spots that can be reached in time with the fastest input the game accepts
(one tap and one rotation every other frame) are considered. A board is an array
of ROWS ten-bit rows: MARGIN hidden rows, then the 20 visible ones.
"""

import numpy as np
from numba import njit

WIDTH, HEIGHT, MARGIN = 10, 20, 3
ROWS = HEIGHT + MARGIN
FULL = (1 << WIDTH) - 1
SPAWN_X = 5
PIECES = 7
LOST = -1e7
BEAM = 16
SURVIVAL_LEVEL = 37     # stop stacking for tetrises before level 39 strikes

# (row, column) offsets per orientation id of the game.
CELLS = [
    ((0, -1), (0, 0), (0, 1), (-1, 0)), ((-1, 0), (0, 0), (0, 1), (1, 0)),     # T
    ((0, -1), (0, 0), (0, 1), (1, 0)), ((-1, 0), (0, -1), (0, 0), (1, 0)),
    ((-1, 0), (0, 0), (1, -1), (1, 0)), ((-1, -1), (0, -1), (0, 0), (0, 1)),   # J
    ((-1, 0), (-1, 1), (0, 0), (1, 0)), ((0, -1), (0, 0), (0, 1), (1, 1)),
    ((0, -1), (0, 0), (1, 0), (1, 1)), ((-1, 1), (0, 0), (0, 1), (1, 0)),      # Z
    ((0, -1), (0, 0), (1, -1), (1, 0)),                                        # O
    ((0, 0), (0, 1), (1, -1), (1, 0)), ((-1, 0), (0, 0), (0, 1), (1, 1)),      # S
    ((-1, 0), (0, 0), (1, 0), (1, 1)), ((0, -1), (0, 0), (0, 1), (1, -1)),     # L
    ((-1, -1), (-1, 0), (0, 0), (1, 0)), ((-1, 1), (0, -1), (0, 0), (0, 1)),
    ((-2, 0), (-1, 0), (0, 0), (1, 0)), ((0, -2), (0, -1), (0, 0), (0, 1)),    # I
]
# Clockwise cycles; the first orientation is the one that spawns.
CYCLES = [(2, 3, 0, 1), (7, 4, 5, 6), (8, 9), (10,), (11, 12), (14, 15, 16, 13), (18, 17)]
CLOCKWISE = {o: c[(i + 1) % len(c)] for c in CYCLES for i, o in enumerate(c)}
COUNTER_CLOCKWISE = {after: before for before, after in CLOCKWISE.items()}
PIECE_OF = {orientation: piece for piece, cycle in enumerate(CYCLES) for orientation in cycle}

CYCLE = np.array([cycle + (-1,) * (4 - len(cycle)) for cycle in CYCLES], np.int64)
TURNS = np.array([len(cycle) for cycle in CYCLES], np.int64)
TOP = np.array([min(row for row, _ in cells) for cells in CELLS], np.int64)
SPAN = np.array([max(r for r, _ in cells) - min(r for r, _ in cells) + 1 for cells in CELLS], np.int64)
MIN_X = np.array([-min(column for _, column in cells) for cells in CELLS], np.int64)
MAX_X = np.array([WIDTH - 1 - max(column for _, column in cells) for cells in CELLS], np.int64)
# SHAPE[orientation, x, i]: bits of the i-th occupied row with the centre at x.
SHAPE = np.zeros((len(CELLS), WIDTH, 4), np.int64)
for _o, _cells in enumerate(CELLS):
    for _x in range(MIN_X[_o], MAX_X[_o] + 1):
        for _row, _column in _cells:
            SHAPE[_o, _x, _row - TOP[_o]] |= 1 << (_x + _column)
POPCOUNT = np.array([bin(value).count("1") for value in range(1 << 12)], np.int64)
GRAVITY = np.array([48, 43, 38, 33, 28, 23, 18, 13, 8, 6, 5, 5, 5, 4, 4, 4, 3, 3, 3] + [2] * 10, np.int64)
LINE_POINTS = np.array([0, 40, 100, 300, 1200], np.int64)

# Weights: landing height, eroded cells, row changes, column changes, holes,
# wells (right column excluded), highest column, highest of the three left
# columns, cells in the right column, lines cleared without a tetris, tetrises,
# rows with holes, squared height above 8, depth of the right well (up to 4).
# Tuned with the cross-entropy method on simulated games.
FEATURES = 14
SCORING = np.array([-1.84, 1.48, -2.96, -9.7, -14.96, -3.56, 0.88, 1.39, -4.51, -12.34, 19.06, -4.42, -2.38, 3.53])
SURVIVAL = np.array([-0.5, 2.03, -4.37, -8.39, -8.16, -7.93, 0.72, -2.28, 2.95, -2.65, 54.34, -7.73, -3.04, -0.2])


@njit(cache=True)
def frames_per_row(level):
    """Frames per row, or 0 for the two-rows-per-frame super killscreen."""
    if level >= 39:
        return 0
    return GRAVITY[level] if level < 29 else 1


@njit(cache=True)
def fits(board, orientation, x, y):
    if x < MIN_X[orientation] or x > MAX_X[orientation]:
        return False
    first = y + TOP[orientation] + MARGIN
    span = SPAN[orientation]
    if first + span > ROWS:
        return False
    for i in range(span):
        if board[first + i] & SHAPE[orientation, x, i]:
            return False
    return True


@njit(cache=True)
def landing_row(board, piece, turns, target_x, gravity):
    """Row where the piece locks when steered to the target, or -1."""
    count = TURNS[piece]
    index, x, y = 0, SPAWN_X, 0
    orientation = CYCLE[piece, 0]
    if not fits(board, orientation, x, y):
        return -1
    turn = 1
    if turns == 3:
        turns, turn = 1, -1
    step = 1 if target_x > x else -1
    frame = timer = 0
    while x != target_x or turns:
        if frame % 2 == 0:
            if x != target_x:
                x += step
                if not fits(board, orientation, x, y):
                    return -1
            if turns:
                index = (index + turn) % count
                orientation = CYCLE[piece, index]
                turns -= 1
                if not fits(board, orientation, x, y):
                    return -1
        frame += 1
        timer += 1
        if timer >= gravity:
            timer = 0
            for _ in range(1 if gravity else 2):
                if not fits(board, orientation, x, y + 1):
                    return y if x == target_x and not turns else -1
                y += 1
    while fits(board, orientation, x, y + 1):
        y += 1
    return y


@njit(cache=True)
def place(board, orientation, x, y, out):
    """Write the board after the move to out. Returns (lines, piece cells cleared)."""
    out[:] = board
    first = y + TOP[orientation] + MARGIN
    lines = eroded = 0
    for i in range(SPAN[orientation]):
        out[first + i] |= SHAPE[orientation, x, i]
    for i in range(SPAN[orientation]):
        row = first + i
        if out[row] == FULL:
            lines += 1
            eroded += POPCOUNT[SHAPE[orientation, x, i]]
            for above in range(row, 0, -1):
                out[above] = out[above - 1]
            out[0] = 0
    return lines, eroded


@njit(cache=True)
def evaluate(board, weights):
    """Score a resting board. Higher is better."""
    covered = previous = 0
    row_changes = column_changes = holes = hole_rows = wells = 0
    highest = left = right_cells = right_well = 0
    for r in range(ROWS):
        row = board[r]
        height = ROWS - r
        if row and not highest:
            highest = height
        if row & 7 and not left:
            left = height
        covered |= row
        if covered:
            walled = row << 1 | 1 | 1 << (WIDTH + 1)
            row_changes += POPCOUNT[(walled ^ walled >> 1) & 0x7FF]
            gaps = POPCOUNT[covered & ~row]
            holes += gaps
            hole_rows += gaps > 0
            right_cells += row >> (WIDTH - 1)
            if not covered >> (WIDTH - 1) and row == FULL >> 1:
                right_well += 1
        column_changes += POPCOUNT[row ^ previous]
        previous = row
        # Cells with both neighbours filled, weighted by their depth.
        narrow = ~row & (row << 1 | 1) & (row >> 1 | 1 << (WIDTH - 1)) & (FULL >> 1)
        depth = 0
        while narrow:
            depth += 1
            wells += POPCOUNT[narrow]
            if r + depth >= ROWS:
                break
            narrow &= ~board[r + depth]
    column_changes += POPCOUNT[previous ^ FULL]
    tall = max(0, highest - 8)
    return (weights[2] * row_changes + weights[3] * column_changes + weights[4] * holes
            + weights[5] * wells + weights[6] * highest + weights[7] * left
            + weights[8] * right_cells + weights[11] * hole_rows + weights[12] * tall * tall
            + weights[13] * min(right_well, 4))


@njit(cache=True)
def reward(orientation, y, lines, eroded, weights):
    """Value of the move itself, apart from the board it leaves."""
    height = HEIGHT - y - TOP[orientation] - (SPAN[orientation] - 1) / 2
    value = weights[0] * height + weights[1] * lines * eroded
    if lines == 4:
        return value + weights[10]
    return value + weights[9] * lines


@njit(cache=True)
def best_move(board, piece, gravity, weights, scratch):
    """Best value over every reachable spot, looking no further."""
    best = LOST
    for turns in range(TURNS[piece]):
        orientation = CYCLE[piece, turns]
        for x in range(MIN_X[orientation], MAX_X[orientation] + 1):
            y = landing_row(board, piece, turns, x, gravity)
            if y >= 0:
                lines, eroded = place(board, orientation, x, y, scratch)
                value = reward(orientation, y, lines, eroded, weights) + evaluate(scratch, weights)
                best = max(best, value)
    return best


@njit(cache=True)
def choose(board, piece, following, gravity, next_gravity, weights, beam):
    """Return (orientation, x), or (-1, 0) when nothing is reachable.

    Every pair of spots for the current and the next piece is ranked. The best
    `beam` pairs are then judged by their average outcome over the seven pieces
    that may come third. A beam of zero skips that last step.
    """
    first, second, scratch = np.empty((3, ROWS), np.int64)
    keep = max(beam, 1)
    values = np.full(keep, -np.inf)
    totals = np.zeros(keep)
    moves = np.zeros((keep, 2), np.int64)
    boards = np.zeros((keep, ROWS), np.int64)
    fallback, fallback_value = (-1, 0), -np.inf
    for turns in range(TURNS[piece]):
        orientation = CYCLE[piece, turns]
        for x in range(MIN_X[orientation], MAX_X[orientation] + 1):
            y = landing_row(board, piece, turns, x, gravity)
            if y < 0:
                continue
            lines, eroded = place(board, orientation, x, y, first)
            own = reward(orientation, y, lines, eroded, weights)
            value = own + evaluate(first, weights)
            if value > fallback_value:
                fallback, fallback_value = (orientation, x), value
            for next_turns in range(TURNS[following]):
                next_orientation = CYCLE[following, next_turns]
                for next_x in range(MIN_X[next_orientation], MAX_X[next_orientation] + 1):
                    next_y = landing_row(first, following, next_turns, next_x, next_gravity)
                    if next_y < 0:
                        continue
                    lines, eroded = place(first, next_orientation, next_x, next_y, second)
                    total = own + reward(next_orientation, next_y, lines, eroded, weights)
                    value = total + evaluate(second, weights)
                    worst = np.argmin(values)
                    if value > values[worst]:
                        values[worst], totals[worst] = value, total
                        moves[worst, 0], moves[worst, 1] = orientation, x
                        boards[worst] = second
    if values.max() == -np.inf:
        return fallback
    if beam > 0:
        for i in range(keep):
            if values[i] > -np.inf:
                outcome = 0.0
                for third in range(PIECES):
                    outcome += best_move(boards[i], third, next_gravity, weights, scratch)
                values[i] = totals[i] + outcome / PIECES
    best = np.argmax(values)
    return moves[best, 0], moves[best, 1]


@njit(cache=True)
def level_after(level, lines, cleared):
    """Level once more lines are cleared, following the quirky NES rule."""
    for count in range(lines + 1, lines + cleared + 1):
        if count % 10 == 0:
            tens = count // 100 * 16 + count // 10 % 10
            if (level - tens) & 0x80:
                level = (level + 1) & 0xFF
    return level


@njit(cache=True)
def simulate(seed, level, max_pieces, max_lines, scoring, survival, beam, switch=SURVIVAL_LEVEL):
    """Play a whole game without the real engine. Returns (score, lines, pieces, tetrises)."""
    np.random.seed(seed)
    board, out = np.zeros((2, ROWS), np.int64)
    score = lines = tetrises = 0
    fast = level >= 39
    piece = np.random.randint(PIECES)
    following = np.random.randint(PIECES)
    for count in range(max_pieces):
        fast = fast or level >= 39
        gravity = 0 if fast else frames_per_row(level)
        next_gravity = gravity
        if not fast and lines % 10 >= 6:
            next_gravity = frames_per_row(level + 1)
        weights = survival if fast or level >= switch else scoring
        orientation, x = choose(board, piece, following, gravity, next_gravity, weights, beam)
        if orientation < 0:
            return score, lines, count, tetrises
        turns = 0
        while CYCLE[piece, turns] != orientation:
            turns += 1
        y = landing_row(board, piece, turns, x, gravity)
        cleared, _ = place(board, orientation, x, y, out)
        board[:] = out
        level = level_after(level, lines, cleared)
        lines += cleared
        tetrises += cleared == 4
        score += LINE_POINTS[cleared] * (level + 1)
        if lines >= max_lines:
            return score, lines, count, tetrises
        piece = following
        # One reroll on a repeat, as in the game.
        following = np.random.randint(PIECES + 1)
        if following == PIECES or following == piece:
            following = np.random.randint(PIECES)
    return score, lines, max_pieces, tetrises


def warm_up():
    """Compile everything now rather than during the first piece."""
    choose(np.zeros(ROWS, np.int64), 0, 1, 1, 1, SCORING, BEAM)
