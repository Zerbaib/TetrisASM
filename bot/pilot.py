"""Turns the planner's choices into controller input, one video frame at a time."""

import ctypes

import numpy as np

from bot import planner

A, B, SELECT, START = 0x80, 0x40, 0x20, 0x10
UP, DOWN, LEFT, RIGHT = 8, 4, 2, 1
TITLE, MENU, PLAY, PAUSED = range(4)
ACTIVE, CURTAIN = 1, 10
EMPTY = 0xEF

SIZES = {"playfield": 200, "score": 4, "lines": 2, "seed_input": 3}


class Game:
    """Read access to the variables of the running game."""

    def __init__(self, library):
        self.library = library
        self.data = {}

    def raw(self, name):
        if name not in self.data:
            self.data[name] = (ctypes.c_uint8 * SIZES.get(name, 1)).in_dll(self.library, name)
        return self.data[name]

    def __getitem__(self, name):
        return self.raw(name)[0]

    def board(self):
        cells = np.frombuffer(self.raw("playfield"), np.uint8).reshape(planner.HEIGHT, planner.WIDTH)
        rows = (cells != EMPTY) @ (1 << np.arange(planner.WIDTH))
        return np.concatenate([np.zeros(planner.MARGIN, np.int64), rows.astype(np.int64)])

    @property
    def lines(self):
        low, hundreds = self.raw("lines")
        return hundreds * 100 + int(f"{low:x}")

    @property
    def score(self):
        return int(bytes(self.raw("score"))[::-1].hex())


class Pilot:
    """Plays A-type games one after the other, aiming for the highest score."""

    def __init__(self, game, level=18, beam=planner.BEAM, on_game_over=None):
        self.game = game
        self.level = level
        self.beam = beam
        self.on_game_over = on_game_over
        self.pressed = 0
        self.reset()

    def reset(self):
        self.was_active = False
        self.target = None                  # (orientation, x)
        self.over = False

    def frame(self, user_buttons=0):
        """Return the buttons for the coming frame. The user can still pause."""
        mode = self.game["game_mode"]
        if mode == PAUSED:
            buttons = user_buttons & START
        elif mode == PLAY:
            buttons = self.play() | user_buttons & START
        else:
            self.reset()
            buttons = self.start_game(mode)
        self.pressed = buttons
        return buttons

    def tap(self, button):
        """A press only counts when the button was up on the previous frame."""
        return button & ~self.pressed

    def start_game(self, mode):
        if mode == TITLE:
            return self.tap(START)
        column, wanted = self.game["start_level"], self.level % 10
        if column != wanted:
            return self.tap(RIGHT if column < wanted else LEFT)
        if self.level < 10:
            return self.tap(START)
        return A | START if self.pressed == A else A

    def play(self):
        state = self.game["play_state"]
        if state == CURTAIN:
            if not self.over and self.on_game_over:
                self.on_game_over(self.game)
            self.over = True
            return self.tap(START)
        active = state == ACTIVE
        if active and not self.was_active:
            self.target = self.choose()
        self.was_active = active
        return self.steer() if active else 0

    def choose(self):
        game = self.game
        level, fast = game["level_number"], game["super_killscreen"]
        gravity = 0 if fast else planner.frames_per_row(level)
        # The next piece may already fall faster if this one clears lines.
        near = not fast and game.lines % 10 >= 6
        next_gravity = planner.frames_per_row(level + 1) if near else gravity
        careful = fast or level >= planner.SURVIVAL_LEVEL
        return planner.choose(
            game.board(), planner.PIECE_OF[game["current_piece"]], planner.PIECE_OF[game["next_piece"]],
            gravity, next_gravity, planner.SURVIVAL if careful else planner.SCORING, self.beam)

    def steer(self):
        orientation, target_x = self.target
        if orientation < 0:
            return 0
        current, x = self.game["current_piece"], self.game["tetrimino_x"]
        if (current, x) == (orientation, target_x):
            # Soft drop, for the extra points, while it is faster than gravity.
            slow = planner.frames_per_row(self.game["level_number"]) > 2
            return DOWN if slow and not self.game["super_killscreen"] else 0
        buttons = 0
        if x != target_x:
            buttons |= self.tap(RIGHT if x < target_x else LEFT)
        if current != orientation:
            counter = planner.COUNTER_CLOCKWISE[current] == orientation != planner.CLOCKWISE[current]
            buttons |= self.tap(B if counter else A)
        return buttons
