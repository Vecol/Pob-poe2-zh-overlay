#!/usr/bin/env python3
"""Read Path of Exile 2 .datc64 tables with the column specs PoB's exporter maintains (src/Export/spec.lua).

File layout (verified on the Simplified Chinese client, 2026-12):
    uint32 rowCount | rows: rowCount * rowSize bytes from offset 4 | 0xBB x 8 | data
The 0xBB marker is the base of the data region: a String column holds a uint64 offset to UTF-16 text
counted from there, a list column a uint64 count plus the offset of an array of elements, and
0xFEFEFEFEFEFEFEFE is a null key.

The Simplified Chinese client adds a translated copy of some tables under data/balance/simplified
chinese/, row for row with the English one, which is where the names of items, skills and passives in
Chinese come from.

    python dat_tables.py check <gamedata dir> [--spec src/Export/spec.lua]
    python dat_tables.py dump  <gamedata dir> <table> [--lang-dir "simplified chinese"] [--limit N]
    python dat_tables.py pairs <gamedata dir> <out.tsv> [--spec src/Export/spec.lua] [--tables a,b,...]
"""

import argparse
import re
import struct
import sys
from pathlib import Path

SIZES = {"Bool": 1, "Int": 4, "UInt16": 2, "UInt": 4, "Interval": 8, "Float": 4, "String": 8, "Enum": 4, "ShortKey": 8, "Key": 16}
REFS = {"Enum", "ShortKey", "Key"}
NULL = 0xFEFEFEFEFEFEFEFE
LANG_DIR = "simplified chinese"


def load_spec(path):
    """spec.lua, as written by PoB's writeLuaTable: name={ [n]={ list=..., name="...", refTo="...", type="...` """
    spec = {}
    text = Path(path).read_text(encoding="utf-8")
    for match in re.finditer(r'^\t(\w+)=\{\n(.*?)^\t\},', text, re.M | re.S):
        columns = []
        for col in re.finditer(r'list=(true|false),\s*name="([^"]*)",\s*refTo="([^"]*)",\s*type="([^"]*)"', match.group(2)):
            is_list, name, ref_to, kind = col.groups()
            columns.append({"list": is_list == "true", "name": name, "refTo": ref_to, "type": kind})
        spec[match.group(1).lower()] = columns
    return spec


def spec_size(columns):
    return sum(16 if col["list"] else SIZES[col["type"]] for col in columns)


class Table:
    def __init__(self, path, columns):
        self.path = Path(path)
        self.raw = self.path.read_bytes()
        self.columns = columns
        (self.row_count,) = struct.unpack_from("<I", self.raw)
        marker = self.raw.find(b"\xbb" * 8, 4)
        if marker < 0:
            raise ValueError(f"{path}: no data marker")
        self.row_size, rest = divmod(marker - 4, self.row_count or 1)
        if rest or (columns and self.row_size < spec_size(columns)):
            raise ValueError(f"{path}: row size {self.row_size} (+{rest} bytes) is smaller than its {len(columns)} spec columns ({spec_size(columns)})")
        # The specs list the leading columns only; whatever follows them in the row is left alone.
        self.base = marker
        self.offsets = {}
        offset = 0  # relative to the start of the row
        for i, col in enumerate(columns or []):
            self.offsets[i] = offset
            offset += 16 if col["list"] else SIZES[col["type"]]

    def string(self, offset):
        end = start = self.base + offset
        if offset % 2 or end >= len(self.raw):
            raise ValueError(f"{self.path}: string offset {offset} is outside the data region")
        while struct.unpack_from("<H", self.raw, end)[0]:
            end += 2
        return self.raw[start:end].decode("utf-16-le", "replace")

    def value(self, col, offset):
        kind, size = col["type"], SIZES[col["type"]]
        if kind == "String":
            (ptr,) = struct.unpack_from("<Q", self.raw, offset)
            return None if ptr == NULL else self.string(ptr)
        if kind in REFS:
            raw = self.raw[offset : offset + size]
            return None if raw == b"\xfe" * size else struct.unpack_from("<Q" if size == 8 else "<I", raw)[0]
        if kind == "Bool":
            return self.raw[offset] == 1
        if kind == "Float":
            return struct.unpack_from("<f", self.raw, offset)[0]
        if kind == "UInt16":
            return struct.unpack_from("<H", self.raw, offset)[0]
        if kind == "Interval":
            return struct.unpack_from("<ii", self.raw, offset)
        return struct.unpack_from("<i" if kind == "Int" else "<I", self.raw, offset)[0]

    def cell(self, row, col_index):
        """Value of one cell; lists come back as a list, a table reference as its 0-based row index or None."""
        col = self.columns[col_index]
        offset = 4 + row * self.row_size + self.offsets[col_index]
        if not col["list"]:
            return self.value(col, offset)
        count, start = struct.unpack_from("<QQ", self.raw, offset)
        size = SIZES[col["type"]]
        return [self.value(col, self.base + start + n * size) for n in range(count)]


def load_table(gamedata, name, columns, lang_dir=None):
    file = Path(gamedata, "data", "balance", lang_dir or "", name + ".datc64")
    return Table(file, columns) if file.is_file() else None


def table_names(gamedata):
    return sorted(p.stem for p in Path(gamedata, "data", "balance").glob("*.datc64"))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=("check", "dump", "pairs"))
    ap.add_argument("gamedata", help="folder holding data/balance/, e.g. build/gamedata")
    ap.add_argument("target", nargs="?", help="dump: table name; pairs: .tsv file")
    ap.add_argument("--spec", default="tools/spec.lua", help="PoB's column specs (tools\\ holds a copy of the pinned release's)")
    ap.add_argument("--tables", help="pairs: only these tables, comma separated")
    ap.add_argument("--limit", type=int, default=12, help="dump: rows to print")
    args = ap.parse_args()

    spec = load_spec(args.spec)
    names = table_names(args.gamedata)

    if args.command == "check":
        fitted = nospec = bad = 0
        for name in names:
            columns = spec.get(name)
            try:
                en = Table(Path(args.gamedata, "data", "balance", name + ".datc64"), columns)
            except ValueError as err:
                bad += 1
                print("  ", err)
                continue
            if not columns:
                nospec += 1
                continue
            fitted += 1
            zh = load_table(args.gamedata, name, columns, LANG_DIR)
            if zh and zh.row_count != en.row_count:
                print(f"   {name}: {en.row_count} English rows but {zh.row_count} translated")
        print(f"{len(names)} tables: {fitted} match their spec, {nospec} have no spec in PoB, {bad} do not fit their spec")

    elif args.command == "dump":
        columns = spec[args.target]
        en = load_table(args.gamedata, args.target, columns)
        zh = load_table(args.gamedata, args.target, columns, LANG_DIR)
        print(f"{args.target}: {en.row_count} rows x {en.row_size} bytes; columns: " + ", ".join(c["name"] + ":" + c["type"] + ("[]" if c["list"] else "") for c in columns))
        print(f"translated copy: {'yes' if zh else 'no'}")
        for row in range(min(args.limit, en.row_count)):
            cells = []
            for i, col in enumerate(columns):
                if col["type"] != "String":
                    continue
                a, b = en.cell(row, i), zh.cell(row, i) if zh else None
                if a or b:
                    cells.append(f"{col['name']}={a!r}" + (f" -> {b!r}" if zh else ""))
            print(f"  {row}: " + " | ".join(cells))

    else:
        write_pairs(args.gamedata, args.target, spec, args.tables.split(",") if args.tables else None)


def write_pairs(gamedata, target, spec, wanted=None, report_skips=True):
    """Write every string cell whose translation differs from the English one to target (.tsv)."""
    wanted = wanted and set(wanted)
    count = skipped = 0
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("table\tid\tcolumn\tenglish\ttranslated\n")
        for name in table_names(gamedata):
            if wanted and name not in wanted:
                continue
            columns = spec.get(name)
            if not columns:
                continue
            try:
                en = load_table(gamedata, name, columns)
                zh = load_table(gamedata, name, columns, LANG_DIR)
                if not zh:
                    continue
                if en.row_count != zh.row_count:
                    raise ValueError(f"{en.row_count} English rows but {zh.row_count} translated")
                for row in range(en.row_count):
                    for i, col in enumerate(columns):
                        if col["type"] != "String":
                            continue
                        a, b = en.cell(row, i), zh.cell(row, i)
                        if a and b and a != b:
                            out.write(f"{name}\t{en.cell(row, 0) or ''}\t{col['name']}\t{a}\t{b}\n")
                            count += 1
            except (ValueError, struct.error) as err:
                # A spec that does not describe this version of the table: leave it out.
                skipped += 1
                if report_skips:
                    print(f"  skipped {name}: {err}")
    print(f"{count} differing string pairs -> {target} ({skipped} tables skipped)")
    return count


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
