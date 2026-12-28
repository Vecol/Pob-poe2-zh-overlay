#!/usr/bin/env python3
"""Rebuild translate/build/ from a local Path of Exile 2 installation in one go.

    python build_zh.py [--game FOLDER] [--no-extract] [--font FILE] [--index N] [--oodle DLL]

rebuild.cmd is the same thing for double-clicking.

Steps, each of which the tools next to this file also does on its own:
  1. poe_bundles.py  export data/statdescriptions/, the Simplified Chinese balance tables and
                     their English counterparts                     -> build/gamedata/
  2. csd_export.py   Chinese stat descriptions in PoB's format      -> build/zh/Data/StatDescriptions/
                     English/Chinese review list                    -> build/zh/csd_pairs.tsv
  3. dat_tables.py   English/Chinese strings of the tables          -> build/zh/dat_pairs.tsv
  4. gen_atlas.py    glyph atlases for every character in those     -> build/zh/font/
  5. check_lua.lua   syntax check of the generated Lua with the Lua host in runtime/

The game folder comes from --game, else POB_ZH_GAME, else build/game.txt left by the last run,
else the single WeGame library under <drive>:/WeGameApps/rail_apps. --no-extract keeps what is in
build/gamedata/ and only redoes steps 2 to 5. The font is --font, else Source Han Sans CN Medium,
else Microsoft YaHei, both from the Windows font folder. All output also goes to build/rebuild.log.
"""

import argparse
import ctypes
import glob
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
TRANSLATE = TOOLS.parent
ROOT = TRANSLATE.parent
BUILD = TRANSLATE / "build"
GAMEDATA = BUILD / "gamedata"
ZH = BUILD / "zh"

sys.path.insert(0, str(TOOLS))  # -I leaves the folder of the script out of sys.path
import csd_export  # noqa: E402
import dat_tables  # noqa: E402
import poe_bundles  # noqa: E402

try:
    import gen_atlas  # noqa: E402
except ImportError:
    raise SystemExit("Pillow is required for the glyph atlases: python -m pip install Pillow")

LANG = "Simplified Chinese"
ZH_TABLES = "data/balance/simplified chinese/"
HEIGHTS = (12, 14, 16, 18, 20, 24, 28)  # font heights PoB draws text at; font.lua takes em = 0.86 * height
CJK_EM = 0.86
# Punctuation and symbols that show up next to the translations but are not part of the tables.
EXTRA_CHARACTERS = "，。、：；！？“”‘’（）《》【】…—－·×÷→←↑↓°é"
FONT_FOLDER = Path(os.environ.get("WINDIR", r"C:\Windows")) / "Fonts"
FONTS = ("SourceHanSansCN-Medium.otf", "msyh.ttc")  # Source Han Sans CN Medium, then Microsoft YaHei
OVERLAY_LUA = ("LaunchZh.lua", "font.lua", "selftest.lua", "selftest/fontprobe.lua")
LAUNCH = "runtime\\Path{space}of{space}Building-PoE2.exe translate\\LaunchZh.lua"


class Tee:
    """Everything printed goes to the console and to the log."""

    def __init__(self, console, log):
        self.console, self.log = console, log

    def write(self, text):
        self.console.write(text)
        self.log.write(text)
        self.log.flush()

    def flush(self):
        self.console.flush()
        self.log.flush()


def holds_index(folder):
    """True for a game folder, or for its Bundles2 folder, that has the bundle index."""
    return (folder / "_.index.bin").is_file() or (folder / "Bundles2" / "_.index.bin").is_file()


def find_game(explicit):
    """The folder to read: --game, else POB_ZH_GAME, else the one the last run used, else the only
    WeGame library on this machine. More than one candidate needs --game."""
    chosen = explicit or os.environ.get("POB_ZH_GAME")
    if chosen:
        if holds_index(Path(chosen)):
            return Path(chosen)
        raise SystemExit(f"{chosen} holds no Bundles2/_.index.bin")
    remembered = BUILD / "game.txt"
    if remembered.is_file():
        folder = Path(remembered.read_text(encoding="utf-8").strip())
        if holds_index(folder):
            return folder
    libraries = set()
    for drive in drives():
        libraries.update(Path(found).parents[1] for found in glob.glob(f"{drive}:/WeGameApps/rail_apps/*/Bundles2/_.index.bin"))
    libraries = sorted(libraries)
    if len(libraries) == 1:
        return libraries[0]
    if libraries:
        raise SystemExit("Several game libraries found; pass --game with the Path of Exile 2 one:\n  " + "\n  ".join(map(str, libraries)))
    raise SystemExit("No game installation found. Pass --game <folder holding Bundles2>, or set POB_ZH_GAME.")


def drives():
    """Letters of the drives that exist; asking Windows, so empty removable drives are not touched."""
    mask = ctypes.windll.kernel32.GetLogicalDrives()
    return [chr(ord("A") + bit) for bit in range(26) if mask >> bit & 1]


def export_game_data(game, oodle_dll):
    """Step 1: everything the other steps read, straight out of the bundles."""
    try:
        decoder = poe_bundles.find_decoder(game, oodle_dll)
    except FileNotFoundError as err:
        raise SystemExit(str(err))
    print(f"  decoder: {decoder}")
    index = poe_bundles.GameIndex(game, poe_bundles.Oodle(decoder))
    paths = [p for p in index.paths if p.startswith("data/statdescriptions/") or p.startswith(ZH_TABLES)]
    names = {p.rsplit("/", 1)[1][:-7] for p in paths if p.endswith(".datc64")}
    paths += [p for p in index.paths if p.startswith("data/balance/") and p.count("/") == 2 and p.endswith(".datc64") and p.rsplit("/", 1)[1][:-7] in names]
    if GAMEDATA.is_dir():
        shutil.rmtree(GAMEDATA)  # a rebuild: files the game no longer has must not linger
    total = 0
    for p in sorted(paths):
        target = GAMEDATA / p
        target.parent.mkdir(parents=True, exist_ok=True)
        with open(target, "wb") as f:
            f.write(index.read(p))
        total += target.stat().st_size
    (BUILD / "game.txt").write_text(str(game), encoding="utf-8")
    return f"{len(paths)} files, {total:,} bytes -> {GAMEDATA}"


def pick_font(explicit):
    """Step 4's font: --font, else the first of FONTS that is installed."""
    if explicit:
        if not Path(explicit).is_file():
            raise SystemExit(f"Font not found: {explicit}")
        return Path(explicit), None
    for name in FONTS:
        if (FONT_FOLDER / name).is_file():
            return FONT_FOLDER / name, name
    raise SystemExit(f"No font for the glyph atlases: install one of {', '.join(FONTS)} or pass --font.")


def characters():
    """Every character outside ASCII in the translations, plus EXTRA_CHARACTERS, in atlas order."""
    chars = set(EXTRA_CHARACTERS)
    for name in ("csd_pairs.tsv", "dat_pairs.tsv"):
        chars.update(ch for ch in (ZH / name).read_text(encoding="utf-8") if ord(ch) >= 0x80 and ch.isprintable())
    return "".join(sorted(chars))


def build_atlases(font, index):
    """Step 4: one atlas per font height, named sh<em> as font.lua expects."""
    folder = ZH / "font"
    folder.mkdir(parents=True, exist_ok=True)
    for stale in folder.glob("sh*"):
        stale.unlink()
    chars = folder / "chars.txt"
    chars.write_text(characters(), encoding="utf-8", newline="\n")
    print(f"  {len(chars.read_text(encoding='utf-8'))} glyphs from {font}")
    for height in HEIGHTS:
        em = round(CJK_EM * height)
        gen_atlas.build(argparse.Namespace(font=str(font), index=index or 0, weight=None, em=em, chars=str(chars), out=str(folder / f"sh{em}"), cols=64, pad=2, baseline=CJK_EM))


def check_lua():
    """Step 5: loadfile() every generated Lua file with PoB's own host, which only reports through files."""
    unchecked = "the generated Lua was not syntax-checked"
    host = ROOT / "runtime" / "Update.exe"
    if not host.is_file():
        return f"runtime/Update.exe not found, {unchecked}"
    files = sorted((ZH / "Data").rglob("*.lua")) + sorted((ZH / "font").glob("*.lua")) + [TRANSLATE / name for name in OVERLAY_LUA]
    folder = BUILD / "check"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "files.txt").write_text("\n".join(p.resolve().as_posix() for p in files), encoding="utf-8")
    report = folder / "report.txt"
    report.unlink(missing_ok=True)
    try:
        subprocess.run([host.as_posix(), (TOOLS / "check_lua.lua").resolve().as_posix(), (folder / "files.txt").as_posix(), report.as_posix()], timeout=300)
    except subprocess.TimeoutExpired:
        return f"runtime/Update.exe did not finish, {unchecked}"
    if not report.is_file():
        return f"runtime/Update.exe wrote no report, {unchecked}"
    lines = report.read_text(encoding="utf-8").strip().splitlines()
    for line in lines[:-1]:
        print("  " + line)
    return lines[-1]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--game", help="game installation folder or its Bundles2 folder (default: found as described above)")
    ap.add_argument("--no-extract", action="store_true", help="keep build/gamedata and only redo the generated files")
    ap.add_argument("--font", help="TTF, OTF or TTC file for the glyph atlases (default: Source Han Sans CN, else Microsoft YaHei)")
    ap.add_argument("--index", type=int, help="face inside a TTC (default 0)")
    ap.add_argument("--oodle", help="path to oo2core*.dll or libooz.dll, when the game folder holds no Oodle decoder")
    args = ap.parse_args()

    BUILD.mkdir(parents=True, exist_ok=True)
    log = open(BUILD / "rebuild.log", "w", encoding="utf-8")
    sys.stdout.reconfigure(encoding="utf-8")  # a pipe gets the locale's code page otherwise
    sys.stdout = Tee(sys.stdout, log)
    started = time.time()

    def step(number, text):
        print(f"[{number}/5] {text} ... ", end="", flush=True)
        return time.time()

    def done(mark):
        print(f"  done, {time.time() - mark:.0f} s")

    if args.no_extract:
        if not (GAMEDATA / "data" / "statdescriptions").is_dir():
            raise SystemExit("build/gamedata is missing: run once without --no-extract")
        print("[1/5] keeping build/gamedata")
    else:
        mark = step(1, "exporting game data")
        game = find_game(args.game)
        print("\n  game: " + str(game))
        print("  " + export_game_data(game, args.oodle))
        done(mark)

    mark = step(2, "building stat descriptions")
    print()
    scopes = csd_export.load_scopes(GAMEDATA)
    csd_export.write_lua_scopes(scopes, ZH / "Data" / "StatDescriptions", LANG, ROOT / "src" / "Data" / "StatDescriptions")
    csd_export.write_pairs(scopes, ZH / "csd_pairs.tsv", LANG)
    done(mark)

    mark = step(3, "pairing the table strings")
    print()
    # PoB's specs are out of date for some tables; that is known, so only the summary is wanted.
    dat_tables.write_pairs(GAMEDATA, ZH / "dat_pairs.tsv", dat_tables.load_spec(ROOT / "src" / "Export" / "spec.lua"), report_skips=False)
    done(mark)

    mark = step(4, "baking glyph atlases")
    font, installed = pick_font(args.font)
    print("\n  font: " + str(font) + ("" if args.font or installed == FONTS[0] else f"  ({FONTS[0]} is not installed, using {installed})"))
    build_atlases(font, args.index)
    done(mark)

    mark = step(5, "syntax-checking the Lua")
    print()
    result = check_lua()
    print("  " + result)
    done(mark)
    if "syntax-checked" in result:
        print("warning: " + result)
    elif not result.endswith("0 with syntax errors"):
        raise SystemExit("The generated Lua has syntax errors, see above and build/check/report.txt")
    log.write(f"\nRebuilt translate/build in {time.time() - started:.0f} s.\n")
    log.close()
    sys.stdout = sys.stdout.console
    print(f"Rebuilt translate/build in {time.time() - started:.0f} s. Log: {BUILD / 'rebuild.log'}")
    print("Launch:  " + LAUNCH + "   (add --selftest to run the checks once)")


if __name__ == "__main__":
    main()
