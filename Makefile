CC      := gcc
AS      := as
ASFLAGS := --64 -g -I src
SDL     := $(shell pkg-config --libs sdl2)
SRCS    := $(wildcard src/*.s)
OBJS    := $(SRCS:src/%.s=build/%.o)

.PHONY: all run bot test coverage coverage-asm coverage-bot clean

all: build/tetris

build/tetris: $(OBJS)
	$(CC) -pie -Wl,-z,noexecstack -o $@ $^ $(SDL)

# Same objects as the game, exposed as a library so the tests can call them.
build/libtetris.so: $(OBJS)
	$(CC) -shared -nostartfiles -Wl,-Bsymbolic -Wl,-z,noexecstack -o $@ $^ $(SDL)

build/libtrace.so: tools/trace.c
	@mkdir -p build
	$(CC) -shared -fPIC -O2 -Wall -Wextra -o $@ $<

build/%.o: src/%.s src/constants.inc
	@mkdir -p build
	$(AS) $(ASFLAGS) -o $@ $<

.venv: tests/requirements.txt
	uv venv -q --clear .venv
	uv pip install -q -p .venv -r tests/requirements.txt
	@touch .venv

run: build/tetris
	./build/tetris

# Watch the bot play. Example: make bot ARGS="--level 9"
bot: build/libtetris.so .venv
	.venv/bin/python -m bot $(ARGS)

test: build/tetris build/libtetris.so .venv
	.venv/bin/python -m pytest -q tests

coverage: coverage-asm coverage-bot

coverage-asm: build/tetris build/libtetris.so build/libtrace.so .venv
	ASM_COVERAGE=95 .venv/bin/python -m pytest -q tests

# Compiled code is invisible to coverage.py, so this run interprets the planner.
coverage-bot: build/libtetris.so .venv
	NUMBA_DISABLE_JIT=1 .venv/bin/python -m pytest -q tests/test_bot.py \
		--cov=bot --cov-report=term-missing --cov-fail-under=95

clean:
	rm -rf build
