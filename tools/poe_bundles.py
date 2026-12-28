#!/usr/bin/env python3
"""Read files out of a Path of Exile 2 "Bundles2" folder without the standalone extractor.

PoE 2 ships its content as Oodle-compressed bundles described by one index file,
Bundles2/_.index.bin. The exporter in src/Export shells out to bun_extract_file.exe for
this; this module does the same job with an Oodle decoder loaded through ctypes, so the
localization pipeline needs nothing but Python.

The decoder is libooz.dll from the zao/ooz release; tools/env.py get_decoder() downloads it into
build/ooz on first use. Any DLL with Oodle's decompression entry point (OodleLZ_Decompress, or
Ooz_Decompress as libooz.dll exports it) can be used instead with --oodle.

    python poe_bundles.py info  <game folder or _.index.bin>
    python poe_bundles.py list  <game folder> [prefix] [--oodle DLL]
    python poe_bundles.py extract <game folder> <out dir> <regex> [--oodle DLL]

Paths inside the index are case-insensitive and use forward slashes ("data/statdescriptions/...").
Format reference: LibBundle3 in https://github.com/aianlinb/LibGGPK3.
"""

import argparse
import ctypes
import re
import struct
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:  # -I leaves the folder of the script out of sys.path
    sys.path.insert(0, str(TOOLS))
import env  # noqa: E402

# uncompressed, compressed, head size, codec, ?, sizes (64-bit), chunk count, chunk size, 4 unused ints
CHUNK_HEADER = struct.Struct("<iiiiiqqii16x")
FILE_RECORD = struct.Struct("<Qiii")  # path hash, bundle index, offset, size
DIRECTORY_RECORD = struct.Struct("<Qiii")  # path hash, offset, size, recursive size
EMPTY_HASH = 0xF42A94E69CFF42FE  # name hash of the root directory, also selects the hash algorithm


class Oodle:
    """ctypes wrapper around the decoder DLLs' decompression entry point."""

    def __init__(self, dll_path):
        self.path = Path(dll_path)
        lib = ctypes.WinDLL(str(self.path))
        # OodleLZ_Decompress and ooz's Ooz_Decompress take the same 14 arguments; ooz ignores the
        # last ten and returns an int.
        for name in ("OodleLZ_Decompress", "Ooz_Decompress"):
            if hasattr(lib, name):
                break
        else:
            raise ValueError(f"{self.path} exports neither OodleLZ_Decompress nor Ooz_Decompress")
        fn = getattr(lib, name)
        self.export = name
        fn.restype = ctypes.c_int if name == "Ooz_Decompress" else ctypes.c_ssize_t
        fn.argtypes = [
            ctypes.c_char_p, ctypes.c_ssize_t, ctypes.c_char_p, ctypes.c_ssize_t,
            ctypes.c_int, ctypes.c_int, ctypes.c_int,
            ctypes.c_char_p, ctypes.c_ssize_t, ctypes.c_void_p, ctypes.c_void_p,
            ctypes.c_void_p, ctypes.c_ssize_t, ctypes.c_int,
        ]
        self._decompress = fn

    def decompress(self, src, expected_size):
        # ooz may write up to 64 bytes past the end of its output, so that room is always reserved.
        out = ctypes.create_string_buffer(expected_size + 64)
        got = self._decompress(src, len(src), out, expected_size, 1, 0, 0, None, 0, None, None, None, 0, 3)
        if got != expected_size:
            raise ValueError(f"{self.path.name}: decompression returned {got} of {expected_size} bytes")
        return out.raw[:expected_size]


class Bundle:
    """One *.bundle.bin (or the same layout in memory): fixed-size chunks, each compressed on its own."""

    def __init__(self, source, oodle):
        self.oodle = oodle
        if isinstance(source, (bytes, bytearray)):
            self._file = None
            self._blob = bytes(source)
        else:
            self._file = Path(source)
            self._blob = None
        head = self._read_at(0, CHUNK_HEADER.size)
        (self.size, _, head_size, self.codec, _, _, _, count, self.chunk_size) = CHUNK_HEADER.unpack(head)
        self.data_offset = 12 + head_size
        self.chunk_sizes = struct.unpack(f"<{count}i", self._read_at(CHUNK_HEADER.size, 4 * count))
        self._chunks = {}

    def _read_at(self, offset, length):
        if self._file is None:
            return self._blob[offset : offset + length]
        with open(self._file, "rb") as f:
            f.seek(offset)
            return f.read(length)

    def chunk(self, index):
        cached = self._chunks.get(index)
        if cached is None:
            start = self.data_offset + sum(self.chunk_sizes[:index])
            raw = self._read_at(start, self.chunk_sizes[index])
            last = index == len(self.chunk_sizes) - 1
            expected = self.size - self.chunk_size * index if last else self.chunk_size
            cached = self.oodle.decompress(raw, expected)
            self._chunks[index] = cached
        return cached

    def read(self, offset, length):
        if length <= 0:
            return b""
        first, last = offset // self.chunk_size, (offset + length - 1) // self.chunk_size
        parts = [self.chunk(i) for i in range(first, last + 1)]
        return b"".join(parts)[offset - first * self.chunk_size : offset - first * self.chunk_size + length]


def name_hash(data):
    """MurmurHash64A of a lowercased UTF-8 path, as used by the game since 3.21.2."""
    if data.endswith(b"/"):
        data = data[:-1]
    if not data:
        return EMPTY_HASH
    mul, rot, mask = 0xC6A4A7935BD1E995, 47, (1 << 64) - 1
    h = (0x1337B33F ^ (len(data) * mul)) & mask
    whole = len(data) // 8
    for i in range(whole):
        k = int.from_bytes(data[8 * i : 8 * i + 8], "little") * mul & mask
        h = ((h ^ ((k ^ (k >> rot)) * mul & mask)) * mul) & mask
    rest = data[8 * whole :]
    if rest:
        h = ((h ^ int.from_bytes(rest.ljust(8, b"\0"), "little")) * mul) & mask
    h = ((h ^ (h >> rot)) * mul) & mask
    return h ^ (h >> rot)


class GameIndex:
    """Bundles2/_.index.bin: which bundle holds which file, and where."""

    def __init__(self, game_dir, oodle):
        self.game_dir = Path(game_dir)
        bundles_dir = self.game_dir if self.game_dir.name.lower() == "bundles2" else self.game_dir / "Bundles2"
        self.oodle = oodle
        index = Bundle(bundles_dir / "_.index.bin", oodle)
        data = index.read(0, index.size)
        pos = 0
        (count,) = struct.unpack_from("<i", data, pos)
        pos += 4
        self.bundles = []
        for _ in range(count):
            (length,) = struct.unpack_from("<i", data, pos)
            pos += 4
            name = data[pos : pos + length].decode("ascii")
            pos += length
            (uncompressed,) = struct.unpack_from("<i", data, pos)
            pos += 4
            self.bundles.append((bundles_dir / (name + ".bundle.bin"), uncompressed))
        (count,) = struct.unpack_from("<i", data, pos)
        pos += 4
        self.records = list(struct.iter_unpack("<Qiii", data[pos : pos + FILE_RECORD.size * count]))
        pos += FILE_RECORD.size * count
        (count,) = struct.unpack_from("<i", data, pos)
        pos += 4
        self.directories = list(struct.iter_unpack("<Qiii", data[pos : pos + DIRECTORY_RECORD.size * count]))
        pos += DIRECTORY_RECORD.size * count
        if self.directories[0][0] != EMPTY_HASH:
            raise ValueError("Unknown path hash algorithm in _.index.bin")
        self.by_hash = {rec[0]: rec for rec in self.records}
        # The path strings are a nested bundle of their own after the directory records.
        self.paths = {}
        nested = Bundle(data[pos:], oodle)
        self._parse_paths(nested.read(0, nested.size))
        self._open = {}

    def _parse_paths(self, text):
        self.paths = {}

        def assign(raw):
            rec = self.by_hash.get(name_hash(raw.lower()))
            if rec is not None:
                self.paths[raw.decode("utf-8", "replace")] = rec

        for _, offset, size, _ in self.directories:
            base = False
            prefixes = []
            p = offset
            while p - offset <= size - 4:
                (index,) = struct.unpack_from("<i", text, p)
                p += 4
                if index == 0:
                    base = not base
                    if base:
                        prefixes = []
                    continue
                index -= 1
                end = text.index(b"\0", p)
                part = text[p:end]
                p = end + 1
                if index < len(prefixes):
                    full = prefixes[index] + part
                    if base:
                        prefixes.append(full)
                    else:
                        assign(full)
                elif base:
                    prefixes.append(part)
                else:
                    assign(part)

    def bundle(self, index):
        handle = self._open.get(index)
        if handle is None:
            handle = self._open[index] = Bundle(self.bundles[index][0], self.oodle)
        return handle

    def read(self, path):
        rec = self.paths.get(path.lower())
        if rec is None:
            raise KeyError(path)
        return self.bundle(rec[1]).read(rec[2], rec[3])

    def __contains__(self, path):
        return path.lower() in self.paths


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=("info", "list", "extract"))
    ap.add_argument("game_dir", help="game installation folder, its Bundles2 folder, or _.index.bin")
    ap.add_argument("target", nargs="?", help="list: path prefix; extract: output folder")
    ap.add_argument("pattern", nargs="?", help="extract: regular expression matched against every path")
    ap.add_argument("--oodle", help="decoder DLL to use instead of build/ooz/libooz.dll")
    ap.add_argument("--limit", type=int, default=50, help="list: stop after this many paths")
    args = ap.parse_args()

    game_dir = Path(args.game_dir)
    if game_dir.is_file():
        game_dir = game_dir.parents[1]
    oodle = Oodle(env.get_decoder(args.oodle)[0])
    index = GameIndex(game_dir, oodle)

    if args.command == "info":
        print(f"decoder   : {oodle.path}")
        print(f"bundles   : {len(index.bundles)}")
        print(f"files     : {len(index.records)} records, {len(index.paths)} with a resolved path")
        roots = sorted({p.split("/", 1)[0] for p in index.paths})
        print(f"top level : {', '.join(roots)}")
        return

    if args.command == "list":
        prefix = (args.target or "").lower()
        shown = 0
        for path in sorted(index.paths):
            if path.startswith(prefix):
                print(path)
                shown += 1
                if shown >= args.limit:
                    break
        print(f"-- {shown} shown", file=sys.stderr)
        return

    out_dir = Path(args.target)
    pattern = re.compile(args.pattern)
    (out_dir / "gamedata").mkdir(parents=True, exist_ok=True)
    count = total = 0
    for path in sorted(index.paths):
        if not pattern.search(path):
            continue
        target = out_dir / "gamedata" / path
        target.parent.mkdir(parents=True, exist_ok=True)
        blob = index.read(path)
        target.write_bytes(blob)
        count += 1
        total += len(blob)
    print(f"extracted {count} files, {total:,} bytes to {out_dir / 'gamedata'}")


if __name__ == "__main__":
    main()
