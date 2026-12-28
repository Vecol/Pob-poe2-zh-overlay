#!/usr/bin/env python3
"""How the zh client words a term: the English sentences of the game's texts that contain it, with
their official translation. For writing zh.lua with the game's vocabulary instead of guesses.

    python -I tools/term.py [-n N] TERM [TERM ...]

Reads build/zh/csd_pairs.tsv and build/zh/dat_pairs.tsv (make them with translate\\rebuild.cmd).
A term is matched case-insensitively at the start of a word; N sentences per term (default 6).
"""

import argparse
import re
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))  # -I leaves the folder of the script out of sys.path
import build_zh  # noqa: E402
import env  # noqa: E402


def pairs():
    """(English, Chinese) of every translated text, markup stripped, shortest first."""
    out = set()
    for name in ("csd_pairs.tsv", "dat_pairs.tsv"):
        path = env.BUILD / "zh" / name
        if not path.is_file():
            raise env.Missing(f"{path} is missing: run translate\\rebuild.cmd first")
        for row in build_zh.read_tsv(path):
            en, zh = build_zh.plain(row[3]), build_zh.plain(row[4])
            if en and zh and en != zh and re.search(r"[^\x00-\x7f]", zh):
                out.add((en, zh))
    return sorted(out, key=lambda pair: (len(pair[0]), pair[0]))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("-n", type=int, default=6, help="sentences per term (default 6)")
    parser.add_argument("terms", nargs="+")
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    table = pairs()
    for term in args.terms:
        pattern = re.compile(r"(?<![A-Za-z])" + re.escape(term), re.I)
        print(f"== {term}")
        shown = 0
        for en, zh in table:
            if len(en) <= 200 and "\n" not in en and pattern.search(en):
                print(f"   {en}")
                print(f"     -> {zh}")
                shown += 1
                if shown >= args.n:
                    break
        if not shown:
            print("   (not in the game's texts)")


if __name__ == "__main__":
    try:
        main()
    except env.Missing as err:
        raise SystemExit(str(err)) from None
