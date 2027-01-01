"""Thin Python view of the assembly engine."""

import ctypes

A, B, SELECT, START = 0x80, 0x40, 0x20, 0x10
UP, DOWN, LEFT, RIGHT = 8, 4, 2, 1

WHITE, LIGHT, DARK, CURTAIN, EMPTY = 0x7B, 0x7C, 0x7D, 0x4F, 0xEF
T, J, Z, O, S, L, I_VERTICAL, I = 2, 7, 8, 10, 11, 14, 17, 18
HIDDEN = 0x13

ENDED, ACTIVE, LOCK, ROWS, CLEARING, STATS, SPAWN, CURTAIN_STATE = 0, 1, 2, 3, 4, 5, 8, 10

ARRAYS = {
    "playfield": 272, "screen_field": 208, "piece_stats": 14, "completed_row": 4,
    "score": 4, "top_score": 4, "lines": 2, "rng_seed": 2, "seed_input": 3,
    "set_seed": 3, "frame_counter": 2,
}


def bcd(value, size):
    digits = f"{value:0{size * 2}d}"
    return bytes.fromhex(digits)[::-1]


class Engine:
    """Attribute access maps to the exported variables of the library."""

    def __init__(self, library):
        object.__setattr__(self, "lib", library)
        library.pick_piece.restype = ctypes.c_uint8
        library.choose_piece.restype = ctypes.c_uint8

    def raw(self, name):
        return (ctypes.c_uint8 * ARRAYS.get(name, 1)).in_dll(self.lib, name)

    def __getattr__(self, name):
        data = self.raw(name)
        return bytes(data) if name in ARRAYS else data[0]

    def __setattr__(self, name, value):
        data = self.raw(name)
        if name in ARRAYS:
            data[:] = list(value)
        else:
            data[0] = value & 0xFF

    def new_game(self, level=18, seed="000000"):
        self.seed_input = bytes.fromhex(seed)
        self.rng_seed = b"\x89\x88"
        self.spawn_count = 0
        self.frame_counter = b"\0\0"
        self.buttons_held = 0
        self.buttons_new = 0
        self.autorepeat_x = 0
        self.lib.init_game(level)
        for _ in range(6):
            self.lib.update_screen()
        self.autorepeat_y = 0

    def frame(self, buttons=0, count=1):
        for _ in range(count):
            counter = int.from_bytes(self.frame_counter, "little") + 1
            self.frame_counter = (counter & 0xFFFF).to_bytes(2, "little")
            self.lib.rng_next(self.raw("rng_seed"))
            self.buttons_new = buttons & ~self.buttons_held
            self.buttons_held = buttons
            self.lib.play_step()
            self.lib.update_screen()

    def place(self, piece, x, y):
        self.current_piece, self.tetrimino_x, self.tetrimino_y = piece, x, y
        self.fall_timer = 0

    def fill_row(self, row, holes=()):
        field = self.raw("playfield")
        for column in range(10):
            field[row * 10 + column] = EMPTY if column in holes else WHITE

    def run_until(self, state, buttons=0, limit=400):
        for count in range(1, limit):
            self.frame(buttons)
            if self.play_state == state:
                return count
        raise AssertionError(f"state {state} not reached")

    def press(self, buttons, held=0):
        """One fresh press through the full game loop, then release."""
        self.lib.game_frame(held)
        self.lib.game_frame(held | buttons)

    def pixels(self):
        self.lib.render_frame()
        return (ctypes.c_uint32 * (256 * 240)).in_dll(self.lib, "framebuffer")

    @property
    def points(self):
        return int(self.score[::-1].hex())

    @property
    def line_count(self):
        return self.lines[1] * 100 + int(f"{self.lines[0]:x}")


TITLE, MENU, PLAY, PAUSED = range(4)
