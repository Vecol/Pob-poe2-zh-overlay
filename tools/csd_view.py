#!/usr/bin/env python3
"""Print a Path of Exile 2 .csd file (UTF-16LE with a BOM) as clean UTF-8 text.

Byte tools such as `head -c` and `grep` copy the raw UTF-16 bytes into the terminal. Decoded as
UTF-8 those become NUL bytes, U+FFFD and unpaired surrogates; a model request carrying them is
rejected by the provider (HTTP 400 "no low surrogate in string") and so is every later request of
the same session. This tool decodes the file first and never emits such characters.

    python csd_view.py <file.csd> [--lines N]
    python csd_view.py <file.csd> --grep REGEX [--context K] [--max N]

Output is always UTF-8.
"""

import argparse
import re
import sys
from pathlib import Path


def decode(data):
    """UTF-16 by BOM, UTF-16LE when the ASCII-looking prefix is NUL-padded, else UTF-8."""
    if data[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return data.decode("utf-16", "replace")
    head = data[:4096]
    if head[1::2] and head[1::2].count(0) > len(head[1::2]) * 0.8:
        return data.decode("utf-16-le", "replace")
    return data.decode("utf-8", "replace")


def clean(text):
    """Drop unpaired surrogates and control characters other than tab and line breaks."""
    text = "".join(ch for ch in text if not 0xD800 <= ord(ch) <= 0xDFFF)
    return "".join(ch for ch in text if ch in "\t\n\r" or 0x20 <= ord(ch) != 0x7F)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file", help=".csd file, or any text file")
    ap.add_argument("--lines", type=int, default=40, help="print the first N lines (default 40)")
    ap.add_argument("--grep", help="print only lines matching this regular expression")
    ap.add_argument("--context", type=int, default=0, help="--grep: also print K lines before and after a match")
    ap.add_argument("--max", type=int, default=20, help="--grep: stop after N matches (default 20)")
    args = ap.parse_args()

    sys.stdout.reconfigure(encoding="utf-8")
    lines = clean(decode(Path(args.file).read_bytes())).splitlines()
    if not args.grep:
        for n, line in enumerate(lines[: args.lines], 1):
            print(f"{n}\t{line}")
        return
    pattern = re.compile(args.grep)
    shown, last = 0, -1  # last: index of the last line already printed
    for i, line in enumerate(lines):
        if not pattern.search(line):
            continue
        if shown >= args.max:
            break
        for k in range(max(i - args.context, last + 1), min(i + args.context + 1, len(lines))):
            print(f"{k + 1}\t{lines[k]}")
        last = i + args.context
        shown += 1


if __name__ == "__main__":
    main()
