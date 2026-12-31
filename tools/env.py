"""Where the rebuild finds what it needs; build_zh.py, check_env.py, poe_bundles.py and
gui.py share this.

    ROOT            the Path of Building the overlay runs against, in pob/ (POB_ZH_APP or the
                    folder the window picked in build/app.txt move it); it is a copy of the
                    official portable build, and the program keeps itself up to date
    is_unpacked()   whether ROOT holds the program
    pob_version()   the version the program words for itself (changelog.txt's VERSION line)
    find_game()     the Path of Exile 2 installation
    get_decoder()   libooz.dll, the Oodle decoder, downloaded on first use
    pick_font()     the font the glyph atlases are baked from

Whatever is not found raises Missing, whose message says what to do.
"""

import ctypes
import ctypes.wintypes
import hashlib
import http.client
import io
import os
import urllib.request
import xml.etree.ElementTree
import zipfile
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
TRANSLATE = TOOLS.parent  # the repository: LaunchZh.lua, zh.lua, tools\, build\, pob\
BUILD = TRANSLATE / "build"


def remembered_app():
    """The PoB folder the window last picked, from build/app.txt; None when there is none."""
    file = BUILD / "app.txt"
    if file.is_file():
        folder = file.read_text(encoding="utf-8").strip()
        if folder:
            return Path(folder)
    return None


# The Path of Building the overlay runs against: POB_ZH_APP points at it, else the folder the
# window picked (remembered_app), else the pob\ folder the user puts the portable build in.
ROOT = Path(os.environ["POB_ZH_APP"]) if os.environ.get("POB_ZH_APP") else (remembered_app() or TRANSLATE / "pob")
GAMEDATA = BUILD / "gamedata"
ZH = BUILD / "zh"

# The decoder is libooz.dll from the zao/ooz release, the binary CONTRIBUTING.md points PoB's own
# exporter at. It is GPL-3.0-or-later, so it only ever lands in the ignored ooz/ folder — a
# dependency of the project like pob/, not a product of the rebuild like build/.
OOZ_RELEASE = "https://github.com/zao/ooz/releases/download/v0.2.4/bun-0.2.4-x64-Release.zip"
OOZ_RELEASE_SHA256 = "e6d7e728a8b02d2203a80f41bdf8f13c524afda2d393773930b8dfc0afd94af4"
DECODER = TRANSLATE / "ooz" / "libooz.dll"

FONT_FOLDER = Path(os.environ.get("WINDIR", r"C:\Windows")) / "Fonts"
FONTS = ("SourceHanSansCN-Medium.otf", "msyh.ttc")  # Source Han Sans CN Medium, then Microsoft YaHei
LAUNCHER = "Path of Building-PoE2.exe"  # the release's own name; the program files sit beside it
LAUNCH = "LaunchZh.cmd"  # passes the overlay's absolute path; the launcher crashes on a relative one

# The PoB state the overlay's hooks were last verified against (selftest with 0 FAIL, a clean
# rebuild). PoB keeps itself up to date afterwards, so this is what the hooks were written for,
# not a promise; check_env warns when pob has moved on from it.
VERIFIED_POB = "v0.28.1"


class Missing(LookupError):
    """Something the rebuild needs is not there; the message says what to do."""


def holds_index(folder):
    """True for a game folder, or for its Bundles2 folder, that has the bundle index."""
    return (folder / "_.index.bin").is_file() or (folder / "Bundles2" / "_.index.bin").is_file()


def is_unpacked(root):
    """True when root holds the program: its Launch.lua at the program root."""
    return (root / "Launch.lua").is_file()


def pob_version(root):
    """The program's own word of its version: the number in the PoBVersion element of
    manifest.xml, which Launch.lua reads into its title and the updater rewrites on every
    self-update. The changelog's VERSION line is no guide — it lists the dev cycle ahead of
    the release. None when manifest.xml is missing or names no version."""
    try:
        node = xml.etree.ElementTree.parse(Path(root) / "manifest.xml").getroot().find(".//Version")
    except (OSError, xml.etree.ElementTree.ParseError):
        return None
    if node is None:
        return None
    number = node.attrib.get("number")
    return number or None


def game_root(folder):
    """The game folder itself, whatever half of it was picked: the one the Bundles2 folder sits in."""
    if (folder / "_.index.bin").is_file() and not (folder / "Bundles2" / "_.index.bin").is_file():
        return folder.parent
    return folder


def file_version(path):
    """The four numbers of a Windows file-version resource, or None. Works without a string
    table, which the Tencent client exe has none of."""
    size = ctypes.windll.version.GetFileVersionInfoSizeW(str(path), None)
    if not size:
        return None
    info = ctypes.create_string_buffer(size)
    if not ctypes.windll.version.GetFileVersionInfoW(str(path), 0, size, info):
        return None
    value = ctypes.c_void_p()
    length = ctypes.wintypes.UINT()
    if not ctypes.windll.version.VerQueryValueW(info, "\\", ctypes.byref(value), ctypes.byref(length)) or length.value < 52:
        return None
    fields = ctypes.cast(value, ctypes.POINTER(ctypes.c_uint32 * 13)).contents
    return (fields[2] >> 16, fields[2] & 0xFFFF, fields[3] >> 16, fields[3] & 0xFFFF)


def game_version(folder):
    """The game's patch number, worded the way the login screen words it: the client exe's file
    version carries it in the first three numbers (1.0.1.149 -> 1.0.1). None when there is no
    exe to read, which is where a foreign installation leaves it."""
    exe = game_root(Path(folder)) / "PathOfExile_x64.exe"
    if not exe.is_file():
        return None
    numbers = file_version(exe)
    if not numbers:
        return None
    return ".".join(str(n) for n in numbers[:3])


def find_game(explicit):
    """The folder to read: --game, else POB_ZH_GAME, else the one the window picked into
    build/game.txt. Nothing is searched: with none of those, the Missing message says how
    to name the folder."""
    chosen = explicit or os.environ.get("POB_ZH_GAME")
    if chosen:
        if holds_index(Path(chosen)):
            return Path(chosen)
        raise Missing(f"{chosen} holds no Bundles2/_.index.bin")
    remembered = BUILD / "game.txt"
    if remembered.is_file():
        folder = Path(remembered.read_text(encoding="utf-8").strip())
        if holds_index(folder):
            return folder
    raise Missing("No game folder given: pass --game with it, set POB_ZH_GAME, or pick one in the window.")


def get_decoder(explicit):
    """The DLL the bundles are decoded with and a line saying which: --oodle, else POB_ZH_OODLE, else
    ooz/libooz.dll, downloaded from the ooz release when it is not there yet."""
    chosen = explicit or os.environ.get("POB_ZH_OODLE")
    if chosen:
        return Path(chosen), chosen
    if DECODER.is_file():
        return DECODER, str(DECODER)
    download_decoder()
    return DECODER, f"{DECODER}   (downloaded just now)"


def download_decoder():
    """Fetch the ooz release archive, make sure it is the pinned one, and keep only libooz.dll."""
    try:
        with urllib.request.urlopen(OOZ_RELEASE, timeout=120) as response:
            archive = response.read()
    except (OSError, http.client.HTTPException) as err:
        raise Missing(f"Could not download {OOZ_RELEASE}: {err}") from None
    if hashlib.sha256(archive).hexdigest() != OOZ_RELEASE_SHA256:
        raise Missing(f"{OOZ_RELEASE} is not the archive expected: its SHA-256 differs from the pinned one")
    DECODER.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(archive)) as zip_file:
        DECODER.write_bytes(zip_file.read("libooz.dll"))


def pick_font(explicit):
    """The font for the glyph atlases and a line saying which: --font, else the first of FONTS that is installed."""
    if explicit:
        if not Path(explicit).is_file():
            raise Missing(f"Font not found: {explicit}")
        return Path(explicit), explicit
    for index, name in enumerate(FONTS):
        if (FONT_FOLDER / name).is_file():
            font = FONT_FOLDER / name
            note = str(font) + (f"   ({FONTS[0]} is not installed, using {name})" if index else "")
            return font, note
    raise Missing(f"No font for the glyph atlases: install one of {', '.join(FONTS)}, or pass --font.")
