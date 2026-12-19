#!/usr/bin/env python3
"""
nasm_to_json.py

Assemble a flat x86-64 NASM file and emit the JSON program description used
by the in-browser step debugger (posts/lea-and-imul/asmdbg.js).

    python3 scripts/nasm_to_json.py posts/lea-and-imul/lea_imul.asm --stop done

The .asm file must use `bits 64` and `org <addr>`, and is assembled with
`nasm -f bin`, so the bytes the reader steps through are exactly what NASM
produced. Output: <file>.json next to the .asm file (or --out).

JSON layout:
  org      load address (from the `org` directive)
  code     hex string of the whole flat binary
  stop     address where execution is considered finished
  source   list of source lines
  insns    [{addr, size, line}]  one entry per instruction (1-based line)
  symbols  {name: {addr, size}}  labels; size > 0 for labelled data lines
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

# "    12 0000000C 488D0C76                lea rcx, [rsi + rsi*2]"
# continuation lines end the hex with '-' and repeat the line number.
LST_RE = re.compile(r"^\s*(\d+)\s+([0-9A-F]{8})\s+([0-9A-F]+)-?\s*(.*)$")
LABEL_RE = re.compile(r"^\s*([A-Za-z_.$?@][\w.$?@#~]*):\s*(.*)$")
DATA_RE = re.compile(r"^\s*(d[bwdqto]|dy|dz|times|align|alignb|res[bwdqto])\b", re.I)
ORG_RE = re.compile(r"^\s*org\s+(\S+)", re.I)


def strip_comment(s: str) -> str:
    return s.split(";", 1)[0].rstrip()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("asm", type=Path)
    ap.add_argument("--stop", required=True, help="label where execution ends")
    ap.add_argument("--out", type=Path)
    args = ap.parse_args()

    source = args.asm.read_text().splitlines()
    org = None
    for line in source:
        m = ORG_RE.match(strip_comment(line))
        if m:
            org = int(m.group(1), 0)
            break
    if org is None:
        sys.exit("error: the .asm file needs an `org` directive")

    with tempfile.TemporaryDirectory() as tmp:
        lst, binf = Path(tmp, "out.lst"), Path(tmp, "out.bin")
        subprocess.run(["nasm", "-f", "bin", "-l", str(lst), "-o", str(binf),
                        str(args.asm)], check=True)
        code = binf.read_bytes()
        listing = lst.read_text().splitlines()

    # Bytes emitted per source line, keyed by first offset.
    emitted: dict[int, list[int]] = {}   # line -> [offset, size]
    for row in listing:
        m = LST_RE.match(row)
        if not m:
            continue
        line, off, hexbytes = int(m.group(1)), int(m.group(2), 16), m.group(3)
        if line in emitted:
            emitted[line][1] += len(hexbytes) // 2
        else:
            emitted[line] = [off, len(hexbytes) // 2]

    insns, symbols, pending = [], {}, []
    for idx, raw in enumerate(source, start=1):
        text = strip_comment(raw)
        m = LABEL_RE.match(text)
        body = text
        if m:
            pending.append(m.group(1))
            body = m.group(2)
        if idx not in emitted:
            continue
        off, size = emitted[idx]
        addr = org + off
        is_data = bool(DATA_RE.match(body))
        own_label = m.group(1) if m else None
        for name in pending:   # labels resolve to the next emitted byte
            # "table: dq ..." -> the label covers that line's data
            sized = name == own_label and is_data
            symbols[name] = {"addr": addr, "size": size if sized else 0}
        pending = []
        if body and not is_data:
            insns.append({"addr": addr, "size": size, "line": idx})
    for name in pending:       # trailing labels point past the end
        symbols[name] = {"addr": org + len(code), "size": 0}

    if args.stop not in symbols:
        sys.exit(f"error: stop label {args.stop!r} not found")

    out = args.out or args.asm.with_suffix(".json")
    out.write_text(json.dumps({
        "org": org,
        "code": code.hex(),
        "stop": symbols[args.stop]["addr"],
        "source": source,
        "insns": insns,
        "symbols": symbols,
    }, indent=1) + "\n")
    print(f"wrote {out} ({len(code)} bytes, {len(insns)} instructions)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
