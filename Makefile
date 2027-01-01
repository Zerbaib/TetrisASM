CC      := gcc
AS      := as
ASFLAGS := --64 -g -I src
SDL     := $(shell pkg-config --libs sdl2)
SRCS    := $(wildcard src/*.s)
OBJS    := $(SRCS:src/%.s=build/%.o)

.PHONY: all run test coverage clean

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

test: build/tetris build/libtetris.so .venv
	.venv/bin/python -m pytest -q tests

coverage: build/tetris build/libtetris.so build/libtrace.so .venv
	ASM_COVERAGE=95 .venv/bin/python -m pytest -q tests

clean:
	rm -rf build
