import ctypes
import os
from pathlib import Path

import pytest

from asm_coverage import LIBRARY, Coverage
from helpers import Engine

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")

_library = ctypes.CDLL(str(LIBRARY))
_threshold = os.environ.get("ASM_COVERAGE")
_coverage = Coverage(_library) if _threshold else None


@pytest.fixture(scope="session")
def lib():
    return _library


@pytest.fixture
def engine(lib):
    engine = Engine(lib)
    engine.new_game()
    return engine


@pytest.fixture
def game(lib):
    engine = Engine(lib)
    lib.game_reset()
    return engine


def pytest_sessionfinish(session):
    if _coverage and session.exitstatus == 0:
        total, _ = _coverage.report()
        if total < float(_threshold):
            session.exitstatus = 1


def pytest_terminal_summary(terminalreporter):
    if _coverage:
        total, report = _coverage.report()
        terminalreporter.section("assembly instruction coverage")
        terminalreporter.write_line(report)
        if total < float(_threshold):
            terminalreporter.write_line(f"FAILED: below {_threshold}%", red=True)
