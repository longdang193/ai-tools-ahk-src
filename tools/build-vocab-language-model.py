#!/usr/bin/env python3
"""Regenerate compact data from the pinned Apache-2.0 Optimaize checkout.
No downloads at build time: invoke with local checkout when updating models.
"""
import collections
import json
import math
import pathlib
import subprocess
import sys
import unicodedata

PIN = "1a322c462f977b29eca8d3142b816b7111d3fa19"
REPO = pathlib.Path(__file__).resolve().parents[1]
CODES = "de en vi fr es it nl pt pl da sv no tr id ro cs ru".split()
source = pathlib.Path(sys.argv[1])
if subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip() != PIN:
    raise SystemExit("Use the pinned Optimaize language-detector checkout: " + PIN)
root = source / "src/main/resources"
output = REPO / "res/language-id/model.tsv"

def emit(file, code, counts, size):
    total = sum(counts.values())
    for gram, n in sorted(counts.items(), key=lambda x: (-x[1], x[0]))[:size]:
        file.write(f"{code}\t{gram}\t{round(100 * math.log1p(n / total / .00002))}\n")

def han(c):
    return 0x3400 <= ord(c) <= 0x4DBF or 0x4E00 <= ord(c) <= 0x9FFF

with output.open("w", encoding="utf-8", newline="\n") as file:
    for code in CODES:
        path = root / "languages.shorttext" / code
        if not path.exists():
            path = root / "languages" / code
        counts = collections.Counter()
        for gram, n in json.loads(path.read_text(encoding="utf-8"))["freq"].items():
            gram = unicodedata.normalize("NFC", gram).lower()
            if len(gram) in (2, 3) and all(c == " " or unicodedata.category(c)[0] in "LM" for c in gram):
                counts[gram] += n
        for order in (2, 3):
            emit(file, code, {g: n for g, n in counts.items() if len(g) == order}, 550)

    for code in ("zh-CN", "zh-TW", "ja"):
        counts = json.loads((root / "languages" / code).read_text(encoding="utf-8"))["freq"]
        for order in (1, 2):
            emit(file, code, {g: n for g, n in counts.items() if len(g) == order and all(han(c) for c in g)},
                 1100 if order == 1 else 450)
