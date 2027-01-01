"""Watch the bot play: python -m bot [--level N] [--seed HEX]."""

import argparse
import ctypes
import signal
from pathlib import Path

from bot import planner
from bot.pilot import Game, Pilot

LIBRARY = Path(__file__).resolve().parent.parent / "build" / "libtetris.so"


def parse_arguments(arguments=None):
    parser = argparse.ArgumentParser(prog="bot", description="Plays TetrisASM forever, for the highest score.")
    parser.add_argument("--level", type=int, default=18, choices=range(20), metavar="0-19",
                        help="starting level (default: 18)")
    parser.add_argument("--seed", type=bytes.fromhex, default=bytes(3), help="six hex digits (default: random)")
    options = parser.parse_args(arguments)
    if len(options.seed) != 3:
        parser.error("the seed needs exactly six hex digits")
    return options


class Scoreboard:
    def __init__(self):
        self.games = self.best = 0

    def __call__(self, game):
        self.games += 1
        self.best = max(self.best, game.score)
        print(f"game {self.games}: score {game.score:,}  lines {game.lines}  "
              f"level {game['level_number']}  best {self.best:,}", flush=True)


def main(arguments=None, library=LIBRARY):
    options = parse_arguments(arguments)
    game = Game(ctypes.CDLL(str(library)))
    pilot = Pilot(game, options.level, on_game_over=Scoreboard())
    print("compiling the planner...", flush=True)
    planner.warm_up()

    started = False

    @ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int)
    def hook(buttons):
        nonlocal started
        if not started:
            # The game clears its settings on start, so the seed goes in now.
            started = True
            game.raw("seed_input")[:] = options.seed
        return pilot.frame(buttons)

    # Let SDL turn Ctrl+C into a clean exit.
    previous = signal.signal(signal.SIGINT, signal.SIG_DFL)
    pointer = ctypes.c_void_p.in_dll(game.library, "input_hook")
    pointer.value = ctypes.cast(hook, ctypes.c_void_p).value
    try:
        return game.library.main()
    finally:
        pointer.value = None
        signal.signal(signal.SIGINT, previous)


if __name__ == "__main__":
    raise SystemExit(main())
