#!/usr/bin/env python3
"""Check everything rebuild.cmd needs and say how to fix what is missing.

    python check_env.py [--game FOLDER] [--font FILE] [--oodle DLL]

checkenv.cmd is the same for double-clicking. The Path of Building in pob/ is a copy of the
official portable build; the program keeps itself up to date, and the check warns when it has
moved on from the release the overlay was last verified against. The Oodle decoder,
build/ooz/libooz.dll, is downloaded from the ooz release when it is not there yet. The exit
code is 0 when the rebuild can run.
"""

import argparse
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I leaves the folder of the script out of sys.path
import env  # noqa: E402
import poe_bundles  # noqa: E402
import version  # noqa: E402


class Report:
    """One line per item: name, OK/WARN/FAIL, what was found, and for FAIL the ways to fix it."""

    def __init__(self):
        self.failed = 0

    def item(self, name, ok, detail, fix=(), warn=False):
        state = "OK" if ok else ("WARN" if warn else "FAIL")
        if not ok and not warn:
            self.failed += 1
        print(f"{name:<28} {state:<5} {detail}")
        if not ok:
            for line in fix:
                print(f"{'':34}-> {line}")

    def finish(self):
        print()
        if self.failed:
            print(f"Not ready: fix the {self.failed} item(s) marked FAIL.")
            return 1
        print("Ready: run rebuild.cmd")
        return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--game", help="game installation folder or its Bundles2 folder")
    ap.add_argument("--font", help="TTF, OTF or TTC file for the glyph atlases")
    ap.add_argument("--oodle", help="decoder DLL to check instead of the one that would be used")
    args = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")  # a pipe gets the locale's code page otherwise
    report = Report()

    pyver = sys.version_info
    report.item("Python", pyver >= (3, 10), f"{pyver.major}.{pyver.minor}.{pyver.micro}", ["the tools need 3.10 or later: https://www.python.org/downloads"])
    try:
        import PIL
        report.item("Pillow", True, PIL.__version__)
    except ImportError:
        report.item("Pillow", False, "not installed", ["python -m pip install Pillow"])
    report.item("PoB release", (env.ROOT / "Launch.lua").is_file() and (env.ROOT / env.LAUNCHER).is_file(), f"pob\\{env.LAUNCHER}", ["unpack the official portable build into pob\\"])
    report.item("Lua host", (env.ROOT / "Update.exe").is_file(), "pob\\Update.exe", ["the rebuild works without it, only its final syntax check of the Lua is skipped"], warn=True)
    if env.is_unpacked(env.ROOT):
        pob = env.pob_version(env.ROOT)
        verified = version.VERIFIED_POB.lstrip("v")
        moved = pob is not None and pob != verified
        report.item("Overlay fit", not moved, f"PoB {pob or '?'}, the overlay was verified on {verified}",
                    ["the hooks may lag behind the program's own update; run the self-test after rebuilds, and report what came out untranslated"],
                    warn=True)

    try:
        game = env.find_game(args.game)
        report.item("Game installation", True, str(game))
    except env.Missing as err:
        game = None
        report.item("Game installation", False, "not found", str(err).splitlines())

    try:
        dll, note = env.get_decoder(args.oodle)
    except env.Missing as err:
        report.item("Oodle decoder", False, "not available", [str(err)])
    else:
        try:
            export = poe_bundles.Oodle(dll).export
        except (OSError, ValueError) as err:
            fix = ["delete it and run this again to download it afresh"] if dll == env.DECODER else []
            report.item("Oodle decoder", False, f"{dll}: does not load", [str(err), *fix])
        else:
            report.item("Oodle decoder", True, f"{note}  ({export})")

    try:
        font, note = env.pick_font(args.font)
        report.item("Font", True, note)
    except env.Missing as err:
        report.item("Font", False, "none found", [str(err)])
    free = shutil.disk_usage(env.TRANSLATE).free / 2 ** 30
    report.item("Free space", free >= 1, f"{free:.0f} GB on {env.TRANSLATE.drive}; the rebuild writes about 0.3 GB", [f"free a GB on {env.TRANSLATE.drive}"])
    return report.finish()


if __name__ == "__main__":
    sys.exit(main())
