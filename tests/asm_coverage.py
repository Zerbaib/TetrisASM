"""Instruction coverage of build/libtetris.so, grouped by source file."""

import collections
import ctypes
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIBRARY = ROOT / "build" / "libtetris.so"


def read_instructions():
    """Return [(address, source file, line)] for the whole .text section."""
    listing = subprocess.run(
        ["objdump", "-dl", "--no-show-raw-insn", "-j", ".text", str(LIBRARY)],
        check=True, capture_output=True, text=True,
    ).stdout
    source, line = "?", 0
    instructions = []
    for text in listing.splitlines():
        location = re.match(r"^(\S+\.s):(\d+)", text)
        code = re.match(r"^\s+([0-9a-f]+):\t(\S+)", text)
        if location:
            source, line = Path(location[1]).name, int(location[2])
        elif code:
            instructions.append((int(code[1], 16), source, line))
    return instructions


class Coverage:
    def __init__(self, library):
        self.tracer = ctypes.CDLL(str(ROOT / "build" / "libtrace.so"))
        self.instructions = read_instructions()
        symbols = subprocess.run(
            ["nm", str(LIBRARY)], check=True, capture_output=True, text=True
        ).stdout
        main_offset = int(re.search(r"^([0-9a-f]+) T main$", symbols, re.M)[1], 16)
        load_base = ctypes.cast(library.main, ctypes.c_void_p).value - main_offset
        self.start = self.instructions[0][0]
        size = self.instructions[-1][0] - self.start + 1
        offsets = [address - self.start for address, _, _ in self.instructions]
        array = (ctypes.c_uint32 * len(offsets))(*offsets)
        result = self.tracer.trace_start(
            ctypes.c_void_p(load_base + self.start), ctypes.c_size_t(size),
            array, ctypes.c_size_t(len(offsets)),
        )
        if result:
            raise RuntimeError("could not arm the coverage breakpoints")

    def report(self):
        """Return (total percentage, printable report)."""
        files = collections.defaultdict(lambda: [0, 0, set()])
        for address, source, line in self.instructions:
            entry = files[source]
            entry[1] += 1
            if self.tracer.trace_hit(address - self.start):
                entry[0] += 1
            else:
                entry[2].add(line)
        rows = []
        for source, (hit, count, missing) in sorted(files.items()):
            lines = ", ".join(map(str, sorted(missing))) or "-"
            rows.append(f"{source:<12} {hit:>5}/{count:<5} {100 * hit / count:6.1f}%  missing: {lines}")
        hit = sum(entry[0] for entry in files.values())
        count = len(self.instructions)
        total = 100 * hit / count
        rows.append(f"{'TOTAL':<12} {hit:>5}/{count:<5} {total:6.1f}%")
        return total, "\n".join(rows)
