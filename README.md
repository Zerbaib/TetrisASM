# TetrisASM

A native Linux x86-64 assembly recreation of the NES Tetris ruleset played at
the Classic Tetris World Championship (CTWC). Graphics, sounds and music are
original; SDL2 provides the window, input and audio device.

## Build and run

Requires `gcc`, `binutils`, `make`, `pkg-config` and the SDL2 development files.

```sh
make run
```

## Controls

| NES pad | Keyboard (US key positions) | Gamepad |
| --- | --- | --- |
| D-pad | Arrows | D-pad |
| A (rotate clockwise) | X | A |
| B (rotate counter-clockwise) | Z (the W key on AZERTY) | B or X |
| Start (confirm, pause) | Enter | Start |
| Select (hide next piece, switch menu field) | Shift | Back |

`M` toggles the music, `F11` toggles fullscreen and `Esc` quits. Holding
A + B + Select and pressing Start returns to the title screen.

For a CTWC match, keep level 8 selected and press **A + Start** to begin on
level 18. Press Select to edit the seed: both players enter the same six hex
digits to get the same pieces. `0000xx` and `0001xx` mean random.

## Rules

- A-type, NTSC timing at 60.0988 Hz, with the original gravity table.
- DAS of 16 then 6 frames, including wall charge; no wall kick, hold or hard drop.
- Entry delay of 10 to 18 frames depending on the lock height, and the original
  line clear timing.
- The original piece generator, scoring and level transitions, quirks included.
- CTWC cartridge changes: seven-digit score without a cap, seeded pieces
  (compatible with TetrisGYM) and a super killscreen at level 39 (two cells per
  frame).

Left out: B-type, two-player mode, the demo, high score names and the ending
rocket. The top score is kept until the program exits, as on the NES.

## Bot

`make bot` opens the game and lets a Python bot play one game after another,
aiming for the highest score. Options go through `ARGS`:

```sh
make bot ARGS="--level 18 --seed 5EED42"
```

Enter pauses, `Esc` quits, and each finished game prints its score. The bot only
presses buttons, at most every other frame, and only knows what is on screen:
the field, the current piece and the next one. It looks three pieces ahead,
stacks for tetrises first, then switches to survival shortly before the level 39
super killscreen. The planner is compiled with Numba, so the first start takes
a few seconds more. The evaluation weights were tuned with the cross-entropy
method on simulated games.

## Tests

`make test` runs the suite and `make coverage` also fails below 95 % coverage of
either the assembly instructions or the bot. Both need [`uv`](https://docs.astral.sh/uv/), which
creates a local `.venv`.

## References

- [TetrisNESDisasm](https://github.com/CelestialAmber/TetrisNESDisasm)
- [TetrisGYM](https://github.com/kirjavascript/TetrisGYM)
- [CTWC rules](https://thectwc.com/rules/)
