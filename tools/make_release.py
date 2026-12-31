"""Builds the ready-to-run release zip: the overlay, its data, and an installer for PoB.

    python make_release.py
    pack.cmd is the same thing for double-clicking.

The zip lands in build/release/ as PathOfBuilding-PoE2-zh-<version>.zip, named after
version.txt. It holds what a player needs and nothing else: the overlay files, the generated
data of build/zh (the Data tables and the glyph atlases; not the review lists), and install.cmd,
which downloads the latest PoB portable build into pob/ with the tools Windows ships. The
player's machine needs no Python and no game installation; rebuilds and probes stay out —
they build, they don't run. What remains afterwards is yours: tag, push, and attach the zip
to the GitHub release.
"""

import zipfile
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
BUILD = ROOT / "build"

# The overlay's own files a player runs; everything else of the repository builds or probes.
# selftest.lua rides along because it is the player-side diagnostic: only loaded with the
# --selftest argument (nothing at normal startup), and the report it writes is what a player
# can send over when their self-updated PoB drifts from what the overlay was verified on.
# update.cmd updates an existing installation in place; the zip holds no pob\, so the program
# a player installed (and their saved builds) survive every update.
OVERLAY_FILES = [
    "version.txt",
    "README.md",
    "CHANGELOG.md",
    "install.cmd",
    "update.cmd",
    "LaunchZh.cmd",
    "LaunchZh.lua",
    "selftest.lua",
    "zh.lua",
    "font.lua",
]


def missing(sources):
    """The files of the list that are not there, so the pack refuses before half a zip."""
    return [str(path.relative_to(ROOT)) for path in sources if not path.is_file()]


def stage(target):
    """The zip's contents under target/: the overlay files, and build/zh's Data and font under
    build/zh/, the layout LaunchZh.lua reads (zhDir is overlayDir/build/zh)."""
    sources = [ROOT / name for name in OVERLAY_FILES]
    sources += [BUILD / "zh" / "Data", BUILD / "zh" / "font"]
    absent = missing([path for path in sources if path.is_file()])
    absent += [str(path.relative_to(ROOT)) for path in sources[-2:] if not path.is_dir()]
    if absent:
        raise SystemExit(f"Missing {', '.join(absent)}: run rebuild.cmd first.")
    target.mkdir(parents=True, exist_ok=True)
    for source in sources:
        if source.is_file():
            target.joinpath(source.name).write_bytes(source.read_bytes())
        else:
            for path in source.rglob("*"):
                if path.is_file():
                    placed = target / "build" / "zh" / path.relative_to(BUILD / "zh")
                    placed.parent.mkdir(parents=True, exist_ok=True)
                    placed.write_bytes(path.read_bytes())


def pack(version):
    """The staged files zipped into build/release/, and the zip's size for the report."""
    target = BUILD / "release" / f"PathOfBuilding-PoE2-zh-{version}"
    if target.exists():
        raise SystemExit(f"{target} exists: delete it or pick a new version.txt.")
    stage(target)
    out = BUILD / "release" / f"PathOfBuilding-PoE2-zh-{version}.zip"
    files = sorted(path for path in target.rglob("*") if path.is_file())
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zip_file:
        for path in files:
            zip_file.write(path, path.relative_to(target))
    return out, len(files), out.stat().st_size


def main():
    version = (ROOT / "version.txt").read_text(encoding="utf-8").strip()
    out, count, size = pack(version)
    print(f"Ready: {out}")
    print(f"  {count} files, {size / 1048576:.1f} MiB; attach it to the {version} release.")


if __name__ == "__main__":
    main()
