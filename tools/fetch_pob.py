"""Fetches the Path of Building release the overlay runs against, into pob/.

    fetch_pob.py               download and unpack, unless pob/ is populated already
    fetch_pob.py --force       download and unpack again
    fetch_pob.py --zip FILE    unpack a release archive that was downloaded by hand

The release is pinned: the tag, the archive's size and its SHA-256 stand in this file, so
an upstream release never lands here unannounced. To move to a new one, bump the three
and run fetchpob.cmd. pob/ is not part of the repository; the folder can be thrown away
and fetched again at any time. POB_ZH_APP moves it elsewhere.
"""

import argparse
import hashlib
import http.client
import sys
import urllib.request
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I leaves the folder of the script out of sys.path
import env

RELEASE_TAG = "v0.28.0"
RELEASE_URL = "https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/v0.28.0/PathOfBuildingCommunity-PoE2-Portable.zip"
RELEASE_SIZE = 495745946
RELEASE_SHA256 = "c16c5187a75c4ebab14875ec69bd3e67941423b14cc9077f838d424d90a71d60"


def is_unpacked(root):
    """True when root holds the program: the source tree with its Launch.lua."""
    return (root / "src" / "Launch.lua").is_file()


def verify(archive):
    """The pinned size and SHA-256 of an archive, read in one pass."""
    size = archive.stat().st_size
    if size != RELEASE_SIZE:
        raise env.Missing(f"{archive} holds {size:,} bytes, the pinned release is {RELEASE_SIZE:,}")
    digest = hashlib.sha256()
    with archive.open("rb") as file:
        for chunk in iter(lambda: file.read(1 << 20), b""):
            digest.update(chunk)
    if digest.hexdigest() != RELEASE_SHA256:
        raise env.Missing(f"{archive} is not the release expected: its SHA-256 differs from the pinned one ({RELEASE_SHA256})")


def unpack(archive, root):
    """The archive's files under root, one wrapping folder stripped if the archive has one."""
    with zipfile.ZipFile(archive) as zip_file:
        infos = [info for info in zip_file.infolist() if not info.filename.endswith("/")]
        if not infos:
            raise env.Missing(f"{archive} holds no files")
        # A portable archive wraps its files in one folder named after the release; the folder
        # is the archive's, not the layout's, and comes off.
        tops = {info.filename.replace("\\", "/").split("/", 1)[0] for info in infos}
        prefix = ""
        if len(tops) == 1:
            top = tops.pop()
            wrapped = any(info.filename.replace("\\", "/") != top for info in infos)
            if wrapped and all(info.filename.replace("\\", "/") == top or info.filename.replace("\\", "/").startswith(top + "/") for info in infos):
                prefix = top + "/"
        for info in infos:
            name = info.filename.replace("\\", "/")
            if prefix:
                if not name.startswith(prefix):
                    raise env.Missing(f"{archive} holds {name} outside its wrapping folder {prefix}")
                name = name[len(prefix):]
            if name.startswith("/") or ".." in name.split("/"):
                raise env.Missing(f"{archive} holds a path that leaves the target folder: {info.filename}")
            target = root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(zip_file.read(info))


def describe(root):
    """What landed in root, for the line that says what the fetch did: the launchers, the Lua
    host, and where the program's own files sit, which the overlay's paths point at."""
    exes = sorted(path.name for path in root.glob("*.exe") if path.name != "Update.exe")
    marks = [
        ("launcher", exes),
        ("Update.exe (the Lua host)", ["Update.exe"] if (root / "Update.exe").is_file() else []),
        ("src/Launch.lua", ["src/Launch.lua"] if is_unpacked(root) else []),
        ("manifest.xml", ["manifest.xml"] if (root / "manifest.xml").is_file() else []),
    ]
    return "; ".join(f"{what}: {', '.join(found)}" for what, found in marks if found)


def fetch(archive, root, force):
    """The unpacked release in root, and a line saying which: an existing one is kept unless
    --force, a download goes through the pinned size and SHA-256 before it is unpacked."""
    downloaded = archive is None
    if is_unpacked(root) and not force:
        print(f"Path of Building {RELEASE_TAG} is already in {root}; --force fetches it again.")
        return
    root.mkdir(parents=True, exist_ok=True)
    if downloaded:
        archive.parent.mkdir(parents=True, exist_ok=True)
        archive = env.BUILD / f"PathOfBuildingCommunity-PoE2-{RELEASE_TAG}.zip"
        try:
            with urllib.request.urlopen(RELEASE_URL, timeout=120) as response, archive.open("wb") as file:
                while True:
                    chunk = response.read(1 << 20)
                    if not chunk:
                        break
                    file.write(chunk)
        except (OSError, http.client.HTTPException) as err:
            raise env.Missing(f"Could not download {RELEASE_URL}: {err}") from None
    verify(archive)
    unpack(archive, root)
    # The host writes the self-test's screenshots under SimpleGraphic/Screenshots and never
    # makes the folder itself, and a release archive ships no empty folder to speak of.
    (root / "SimpleGraphic" / "Screenshots").mkdir(parents=True, exist_ok=True)
    summary = describe(root)
    if not is_unpacked(root):
        raise env.Missing(f"{archive} unpacked into {root}, but it holds no src/Launch.lua: not a Path of Building portable archive? ({summary})")
    if downloaded:
        archive.unlink()  # unpacked and checked; the archive itself is dead weight
    print(f"Path of Building {RELEASE_TAG} in {root}: {summary}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--force", action="store_true", help="download and unpack again even if pob\\ is populated")
    parser.add_argument("--zip", help="unpack this release archive instead of downloading it")
    args = parser.parse_args()
    fetch(Path(args.zip).resolve() if args.zip else None, env.ROOT, args.force)


if __name__ == "__main__":
    main()
