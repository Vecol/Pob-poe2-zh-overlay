#!/usr/bin/env python3
"""Rebuild build/ from a local Path of Exile 2 installation in one go.

    python build_zh.py [--game FOLDER] [--no-extract] [--font FILE] [--index N] [--oodle DLL]

rebuild.cmd is the same thing for double-clicking.

Steps, each of which the tools next to this file also does on its own:
  1. poe_bundles.py  export data/statdescriptions/, the Simplified Chinese balance tables and
                     their English counterparts                     -> build/gamedata/
  2. csd_export.py   Chinese stat descriptions in PoB's format      -> build/zh/Data/StatDescriptions/
                     English/Chinese review list                    -> build/zh/csd_pairs.tsv
                     the word a stat shows for each keyword, English -> Chinese, by the keyword's id
                                                                     -> build/zh/Data/zh_keywords.lua
                     (a node's keywords are English words; LaunchZh.lua looks for the Chinese ones)
  3. dat_tables.py   English/Chinese strings of the tables          -> build/zh/dat_pairs.tsv
                     the game's names and labels as one lookup table -> build/zh/Data/zh_names.lua
                     the stats of every passive skill, by its node id   -> build/zh/Data/zh_passives.lua
                     (PoB's tree data holds the nodes' lines in English only; LaunchZh.lua has PoB's
                     describeStats() word them in Chinese from these when a tree is loaded)
                     the stats of the mods an item can have, by their stats -> build/zh/Data/zh_mods.lua
                     (an item's modifier lines are English text too; LaunchZh.lua has describeStats()
                     word these in English and in Chinese and matches the lines against the English)
                     the keyword popups of the tree, what a keyword means -> build/zh/Data/KeywordPopups.lua
                     (PoB keeps them in Data/KeywordPopups.lua in English; LaunchZh.lua serves these)
                     the description of every granted effect, by its id    -> build/zh/Data/zh_descriptions.lua
                     (a gem's tooltip shows it under the skill's stats; LaunchZh.lua puts it in place)
  4. gen_atlas.py    glyph atlases for every character in those     -> build/zh/font/
                     and in zh.lua. LaunchZh.lua looks drawn text up in zh.lua first and then in
                     zh_names.lua, so item, skill and passive names and many labels of the game
                     show in Chinese without a line in zh.lua.
  5. check_lua.lua   syntax check of the generated Lua with PoB's Lua host, Update.exe in pob/

The game folder comes from --game, else POB_ZH_GAME, else build/game.txt left by the last run;
with none of those the rebuild stops and says so. --no-extract keeps what is in
build/gamedata/ and only redoes steps 2 to 5. The Oodle decoder is --oodle, else POB_ZH_OODLE, else
build/ooz/libooz.dll, which is downloaded from the zao/ooz release the first time it is needed. The
font is --font, else Source Han Sans CN Medium, else Microsoft YaHei, both from the Windows font
folder. checkenv.cmd checks all of this before the first run. All output also goes to build/rebuild.log.
"""

import argparse
import collections
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))  # -I leaves the folder of the script out of sys.path
import csd_export  # noqa: E402
import dat_tables  # noqa: E402
import env  # noqa: E402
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
OVERLAY_LUA = ("LaunchZh.lua", "font.lua", "zh.lua", "selftest.lua", "selftest/fontprobe.lua", "selftest/matchprobe.lua")
# What the game names things, for the lookup LaunchZh.lua does on drawn text. The game translates the
# same English differently depending on where it shows, so its own labels and the item classes come
# first and the name fragments last; the first translation of a text wins.
NAME_COLUMNS = (
    ("characterpanelstats", "Text"), ("itemclasses", "Name"), ("itemclasscategories", "Name"),
    ("characters", "Name"), ("ascendancy", "Name"), ("gemtags", "Name"), ("activeskills", "DisplayName"),
    ("baseitemtypes", "Name"), ("passiveskills", "Name"), ("passiveskills", "FlavourText"),
    ("alternatepassiveskills", "Name"), ("mods", "Name"),
    ("blightcraftingitems", "NameShort"), ("leaguenames", "Name1"), ("leaguenames", "Name2"),
    ("monstervarieties", "Name"), ("flavourtext", "Text"), ("affinities", "Name"),
    ("grantedeffectlabels", "Label"), ("alternatequalitytypes", "Description"),
    ("supportgemfamily", "Name"), ("clientstrings", "Text"), ("words", "Text2"),
)
MARKUP = re.compile(r"\[([^\]|]*)\|?([^\]]*)\]")  # the game shows [tag|text] as text and [tag] as tag
BRACKETED = re.compile(r"(?<=[^\x00-\x7f]) *\([A-Za-z0-9, .'&/+%-]+\)")  # English the game keeps after a Chinese term


def read_tsv(path):
    """Rows of a review list in build/zh: table, id, column, English, translation. A text may hold
    line breaks, which are written as they are, so a row can span several lines: a line with three
    tabs or more starts one, a line without them continues the last field, and where the English text
    itself breaks, the tab that ends its last line is the one the translation follows (a reader that
    took every continuation for the translation's lost "Manifold Master" to the flavour text of its
    passive). Tabs inside the translation stay in it."""
    rows, current = [], None
    for line in path.read_text(encoding="utf-8").splitlines()[1:]:
        if current is None or (len(current) == 5 and line.count("\t") >= 3):
            current = line.split("\t", 4)
        elif len(current) < 5:  # the English text is still open: it goes on until the next tab
            head, tab, rest = line.partition("\t")
            current[-1] += "\n" + head
            if tab:
                current.append(rest)
        else:
            current[4] += "\n" + line
        if len(current) == 5 and (not rows or rows[-1] is not current):
            rows.append(current)
    return rows


def lua(text):
    """A string as a Lua literal. A no-break space, which no glyph atlas holds, becomes a space."""
    return '"' + text.replace("\u00a0", " ").replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def write_keyword_popups(target, spec):
    """Data/KeywordPopups.lua in PoB's format, in Chinese: the name and the text the game shows for a
    keyword of the tree, links ([tag|text]) as the game writes them; from the zh client's table, a
    keyword only the English table holds left as it is. Returns how many were written."""
    columns = spec["keywordpopups"]
    rows = { }
    for table in (dat_tables.load_table(env.GAMEDATA, "keywordpopups", columns),
                  dat_tables.load_table(env.GAMEDATA, "keywordpopups", columns, dat_tables.LANG_DIR)):
        for row in range(table.row_count) if table else ():
            id_, name, description = (table.cell(row, i) or "" for i in range(3))
            rows[id_] = (name, description.replace("\r", ""))
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's tables: the keyword popups in Simplified\n"
                  "-- Chinese, by the keyword's id, in the format of PoB's Data/KeywordPopups.lua; a keyword\n"
                  "-- the zh client does not hold stays English.\nreturn {\n")
        for id_ in sorted(rows):
            name, description = rows[id_]
            out.write('\t[' + lua(id_) + '] = {\n\t\t["description"] = ' + lua(description) + ',\n\t\t["name"] = ' + lua(name) + ',\n\t},\n')
        out.write("}\n")
    return len(rows)


def write_descriptions(target, spec):
    """zh_descriptions.lua: the description of every skill of the game in Simplified Chinese, by the
    id of its granted effect, which is also the key of PoB's Data/Skills; a gem's tooltip shows it
    under the skill's stats. An active skill keeps its description in its own table, a gem (a support
    gem's "Supports ... Skills, causing ...") in the table of gem effects. The links the game puts in
    it ([id|text]) are shown as their text. Returns how many were written."""
    def column(table, name):
        return {col["name"]: i for i, col in enumerate(spec[table])}[name]
    effects = dat_tables.load_table(env.GAMEDATA, "grantedeffects", spec["grantedeffects"])
    skills = dat_tables.load_table(env.GAMEDATA, "activeskills", spec["activeskills"], dat_tables.LANG_DIR)
    gems = dat_tables.load_table(env.GAMEDATA, "gemeffects", spec["gemeffects"], dat_tables.LANG_DIR)
    # what a gem effect describes, by the row of the granted effect it is (or is an additional effect of)
    gem_texts = { }
    if gems:
        granted, additional, text = column("gemeffects", "GrantedEffect"), column("gemeffects", "AdditionalGrantedEffects"), column("gemeffects", "Description")
        for gem in range(gems.row_count):
            description = (gems.cell(gem, text) or "").replace("\r", "")
            own = gems.cell(gem, granted)
            for index in ([own] if own is not None else [ ]) + (gems.cell(gem, additional) or [ ]):
                if description and index is not None:
                    gem_texts.setdefault(index, description)
    rows = { }
    for row in range(effects.row_count if effects else 0):
        skill = effects.cell(row, column("grantedeffects", "ActiveSkill"))
        zh = (skills.cell(skill, column("activeskills", "Description")) if skills and skill is not None else None) or gem_texts.get(row, "")
        zh = plain(zh.replace("\r", ""))
        if zh:
            rows[effects.cell(row, column("grantedeffects", "Id"))] = zh
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's tables: the description of every granted effect\n"
                  "-- in Simplified Chinese, by the effect's id, the key of PoB's Data/Skills; a gem's tooltip shows\n"
                  "-- it under the skill's stats.\nreturn {\n")
        for id_ in sorted(rows):
            out.write(f"\t[{lua(id_)}] = {lua(rows[id_])},\n")
        out.write("}\n")
    return len(rows)


def plain(text):
    return BRACKETED.sub("", MARKUP.sub(lambda m: m.group(2) or m.group(1), text))


def write_names(target):
    """zh_names.lua: one flat table from the English text to the Chinese one; returns its size."""
    columns = collections.defaultdict(dict)
    ids = {}
    for table, row_id, column, english, chinese in read_tsv(env.ZH / "dat_pairs.tsv"):
        if "\n" not in english and "\n" not in chinese:  # multi-line text is never drawn as one string
            english, chinese = plain(english), plain(chinese)  # some of the game's strings keep the English in brackets, "力量(Strength,Str):"
            if english and english != chinese:
                columns[(table, column)].setdefault(english, chinese)
            if table == "tags" and column == "DisplayText":
                # the game's own display name of a tag, keyed by the tag's Id, which is what PoB's
                # craft browser draws ("Tags: physical_damage, …"); most ids have no display name
                # at all. The Id, not the display text, is the key ("energy_shield", not
                # "energy shield").
                if row_id and english and chinese:
                    ids.setdefault(row_id, chinese)
        elif "\n" in english and "\n" in chinese and english.count("\n") == chinese.count("\n"):
            # PoB stores multi-line text (flavours, tooltip paragraphs) as one entry per line and
            # draws the lines separately; the game's rows break at the same points, so key each line.
            for english, chinese in zip(english.split("\n"), chinese.split("\n")):
                english, chinese = plain(english), plain(chinese)
                if english and english != chinese:
                    columns[(table, column)].setdefault(english, chinese)
    names = {}
    for column in NAME_COLUMNS:
        for english, chinese in columns.get(column, {}).items():
            names.setdefault(english, chinese)
    names.update(ids)
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's tables: what the game names things.\nreturn {\n")
        for english in sorted(names):
            out.write(f"\t[{lua(english)}] = {lua(names[english])},\n")
        out.write("}\n")
    return len(names)


PLACEHOLDER = re.compile(r"\{(\d*)(:[^{}]*)?\}")
NUMBER = re.compile(r"[+\-]?\d[\d,]*\.?\d*")
RANGE = re.compile(r"\((\+?-?\d+\.?\d*)\s*-\+?-?\d+\.?\d*\)")


def write_flavours(target):
    """zh_flavours.lua: the game's own flavour text by the flavour's id (PoB's FlavourText entries
    carry the same id), a list of the lines the game breaks the text into. Some of the game's
    flavour texts are not translations of PoB's at all but rewrites (Ashrend's PoE1 quote is a new
    Kalguuran one in Chinese), so a text keyed by its English could never match them. LaunchZh
    replaces each entry's text in data.flavourText while the Data module loads, and PoB draws the
    game's lines as it draws its own. Returns the number of flavours."""
    flavours = { }
    for table, row_id, column, english, chinese in read_tsv(env.ZH / "dat_pairs.tsv"):
        if table == "flavourtext" and column == "Text" and row_id:
            lines = chinese.split("\n")
            while lines and lines[-1].strip() == "":
                lines.pop()
            if lines and any(line.strip() for line in lines):
                flavours.setdefault(row_id, lines)
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's flavour texts, keyed by the flavour id;\n"
                  "-- each value is the list of lines the game words. LaunchZh.lua replaces the text of\n"
                  "-- data.flavourText's entries with them while the Data module loads.\nreturn {\n")
        for row_id in sorted(flavours):
            out.write(f"\t[{lua(row_id)}] = {{ {', '.join(lua(line) for line in flavours[row_id])} }},\n")
        out.write("}\n")
    return len(flavours)


def write_hash_lines(target, forms_target):
    """zh_hashlines.lua: the game's stat-description lines with their {0} placeholders (and their
    formats, "{0:+d}") replaced by PoB's "#" (the affix drop-downs show every number as "#"),
    English line -> Chinese line.

    zh_hashforms.lua: the same lines keyed by their skeleton — lower case, every number and every
    "(a-b)" range "#", a "+" or "-" that leans on a "#" dropped — so a line drawn with real numbers
    or ranges ("(12-16)% increased Spirit Reservation Efficiency") finds its wording. The value
    puts the line's numbers back with "%1$d"-style markers, at the places and in the order the
    Chinese words them; a marker "%2$+d" takes the sign from just before the number in the line
    ("+(1-3) to Level of all Attack Skills"). The drop-down labels keep matching zh_hashlines
    directly."""
    lines, forms = { }, { }

    def tokens_of(text):
        """The placeholders and the plain numbers of a line, in the order they stand in it:
        (start, end, kind, index, format), a kind of "ph" for a "{0}" placeholder and "num" for a
        number. A placeholder without an index ("{}") pairs with the one at the same position on
        the other side, so it gets the negative of its ordinal for an index."""
        blank = PLACEHOLDER.sub(lambda m: "\x00" * len(m.group(0)), text)
        found = [ ]
        for ordinal, m in enumerate(PLACEHOLDER.finditer(text), 1):
            index = int(m.group(1)) if m.group(1) else -ordinal
            found.append((m.start(), m.end(), "ph", index, m.group(2) or ""))
        found += [(m.start(), m.end(), "num", None, "") for m in NUMBER.finditer(blank)]
        found.sort(key=lambda t: t[0])
        return found

    def add(en, zh, advanced=False):
        if advanced:
            # the time-lost jewels' rows name the jewel pair they belong to in a bracket behind the
            # line ("… tribute to Amanamu(Amanamu-Ulaman)", the Chinese the same, in full width);
            # PoB's lines carry no such bracket
            en = re.sub(r"\([A-Za-z][A-Za-z' -]*-[A-Za-z][A-Za-z' -]*\)$", "", en)
            zh = re.sub(r"（[^（）]*-[^（）]*）", "", zh)
        # the drop-down labels: PoB draws the whole number, format and all, as "#"
        key = PLACEHOLDER.sub("#", en)
        value = PLACEHOLDER.sub("#", zh)
        if key and value and key != value:
            lines.setdefault(key, value)
        # the tooltip lines: real numbers and ranges, so a skeleton key with markers. A placeholder
        # a skill's name stands in ("+{0} to Level of all {1} Skills") is skipped: the name is no
        # number, and the gem-level lines get their own rule in LaunchZh.lua.
        if re.search(r"\{\d+[^{}]*\} Skills", en):
            return
        en_toks, zh_toks = tokens_of(en), tokens_of(zh)
        en_ph = {t[3]: k for k, t in enumerate(en_toks) if t[2] == "ph"}
        zh_ph = {t[3] for t in zh_toks if t[2] == "ph"}
        en_nums = [t for t in en_toks if t[2] == "num"]
        zh_nums = [t for t in zh_toks if t[2] == "num"]
        if not en_toks or en_ph.keys() != zh_ph or len(en_nums) != len(zh_nums):
            return
        pieces, pos = [ ], 0
        for t in zh_toks:
            start, end = t[0], t[1]
            if t[2] == "ph":
                # a "+d" or "-d" format carries the sign of the value, which the runtime takes from
                # the sign before the line's number ("-(2-1) seconds to Cooldown"), so the
                # Chinese's own sign is dropped
                signed = "+" in t[4] or "-" in t[4]
                mark = f"%{en_ph[t[3]] + 1}$+d" if signed else f"%{en_ph[t[3]] + 1}$d"
                if signed and start > 0 and zh[start - 1] in "+-":
                    start -= 1
            else:
                mark = f"%{en_toks.index(en_nums[zh_nums.index(t)]) + 1}$d"
            pieces.append(zh[pos:start])
            pieces.append(mark)
            pos = end
        pieces.append(zh[pos:])
        key = RANGE.sub(lambda m: m.group(1), PLACEHOLDER.sub("#", en))
        key = NUMBER.sub("#", key)
        key = re.sub(r"[+\-]#", "#", key).lower().strip()
        value = "".join(pieces)
        if key and value and key != value:
            forms.setdefault(key, value)

    rows = [ ]
    for table, _, _, english, chinese in read_tsv(env.ZH / "csd_pairs.tsv"):
        if english and chinese:
            if "\\n" in english and "\\n" in chinese and english.count("\\n") == chinese.count("\\n"):
                # rows that word several lines at once (the file keeps the break as a literal
                # "\n"); PoB draws the lines one by one, so key each of them
                enLines, zhLines = english.split("\\n"), chinese.split("\\n")
            else:
                enLines, zhLines = [english], [chinese]
            if len(enLines) == len(zhLines):
                for enLine, zhLine in zip(enLines, zhLines):
                    rows.append((table == "stat_descriptions", enLine.strip(), zhLine.strip(), table))
    advanced = "advanced_mod_stat_descriptions"
    rows = [(preferred, en, zh, table == advanced) for preferred, en, zh, table in rows]
    for preferred in (True, False):  # the item-mod wording wins over the gem-skill variant
        for preferredRow, english, chinese, isAdvanced in rows:
            if preferredRow == preferred:
                add(english, chinese, isAdvanced)
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's stat descriptions: the lines as the affix\n"
                  "-- drop-downs draw them, with every number replaced by PoB's \"#\".\nreturn {\n")
        for en in sorted(lines):
            out.write(f"\t[{lua(en)}] = {lua(lines[en])},\n")
        out.write("}\n")
    with open(forms_target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's stat descriptions: the lines keyed by their\n"
                  "-- skeleton (lower case, every number or range \"#\"), each value putting the line's numbers\n"
                  "-- back with \"%1$d\"-style markers. LaunchZh.lua's hashLine() fills them.\nreturn {\n")
        for en in sorted(forms):
            out.write(f"\t[{lua(en)}] = {lua(forms[en])},\n")
        out.write("}\n")
    return len(lines), len(forms)


def camel(name):
    """The variant display names of PoB's generated uniques (Data/Uniques/Special/Generated.lua):
    the mod id without its prefix, camel-split with the digits set apart."""
    name = re.sub(r"([a-z])([A-Z])", r"\1 \2", name)
    name = re.sub(r"(\d+)([A-Za-z])", r" \1 \2", name)
    name = re.sub(r"([A-Za-z])(\d+)", r"\1 \2", name)
    return name


def write_variant_names(target):
    """zh_variantnames.lua: the drop-down values of the generated uniques' variant selectors —
    "Prefix Crit Chance For Jewel" and the like. PoB words them by camel-splitting the mod's id
    (UniqueHeartPrefix…, PassageUnique…, UniqueJewelRadius…), the game words them nowhere, and a
    hand key per name would be 190 entries that rot with every mod change. So each name maps to
    the mod's own line, and LaunchZh.lua words the line through the normal pipeline instead.
    Mirrors Generated.lua's transformations exactly, including its Gained As swap and its Strenth
    typo fix. Returns the number of names."""
    heart, passage, radius = {}, {}, {}
    text = (env.ROOT / "Data" / "ModVeiled.lua").read_text(encoding="utf-8")
    for mod_id, body in re.findall(r'\["(UniqueHeart[A-Za-z0-9]+)"\] = \{(.*?)\},\n', text):
        head = body.split("statOrder", 1)[0]
        lines = re.findall(r'"((?:[^"\\]|\\.)*)"', re.sub(r'\w+ = "(?:[^"\\]|\\.)*"', "", head))
        if lines:
            name = camel(mod_id[len("UniqueHeart"):])
            # the data's stat mismatch, which Generated.lua words around: what the id calls
            # Lightning is drawn as Cold, and its Chaos as Lightning
            name = name.replace("Gained As Lightning", "__TEMP__").replace("Gained As Chaos", "Gained As Lightning").replace("__TEMP__", "Gained As Cold")
            heart.setdefault(name, "/".join(lines))
    text = (env.ROOT / "Data" / "ModItemExclusive.lua").read_text(encoding="utf-8")
    for mod_id, body in re.findall(r'\["(PassageUnique[A-Za-z0-9]+)"\] = \{(.*?)\},\n', text):
        tail = mod_id[len("PassageUnique"):]
        if tail in ("AmanamuReducedMovementPenalty", "KurgalAbyssalWastingVolatility"):
            continue
        head = body.split("statOrder", 1)[0]
        lines = re.findall(r'"((?:[^"\\]|\\.)*)"', re.sub(r'\w+ = "(?:[^"\\]|\\.)*"', "", head))
        if lines:
            passage.setdefault(camel(tail), "/".join(lines))
    for mod_id, body in re.findall(r'\["(UniqueLoreweave[A-Za-z0-9]+)"\] = \{(.*?)\},\n', text):
        head = body.split("statOrder", 1)[0]
        lines = re.findall(r'"((?:[^"\\]|\\.)*)"', re.sub(r'\w+ = "(?:[^"\\]|\\.)*"', "", head))
        if lines:
            passage.setdefault(camel(mod_id[len("UniqueLoreweave"):]), "/".join(lines))
    for mod_id, body in re.findall(r'\["(UniqueJewelRadius[A-Za-z0-9]+)"\] = \{(.*?)\},\n', text):
        body_block = body.split("nodeType", 1)
        if len(body_block) < 2:  # the generated list only takes the mods a node type words
            continue
        head = body.split("statOrder", 1)[0]
        lines = re.findall(r'"((?:[^"\\]|\\.)*)"', re.sub(r'\w+ = "(?:[^"\\]|\\.)*"', "", head))
        if lines:
            name = re.sub(r"([a-z])([A-Z])", r"\1 \2", mod_id[len("UniqueJewelRadius"):]).replace("Strenth", "Strength")
            radius.setdefault(name, "/".join(lines))
    names = {}
    names.update(heart)
    names.update(passage)
    names.update(radius)
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py: the generated uniques' variant names (the mod ids camel-\n"
                  "-- split, per Data/Uniques/Special/Generated.lua) mapped to the mods' own lines, which\n"
                  "-- LaunchZh.lua words through the normal pipeline. The game words these names nowhere.\nreturn {\n")
        for name in sorted(names):
            out.write(f"\t[{lua(name)}] = {lua(names[name])},\n")
        out.write("}\n")
    return len(names)


def tree_options(root):
    """PoB's tree data, for every node whose options are passive skills of their own (an attribute
    node's "+5 to Strength"): {node id: {option name: node id of the skill}}. PassiveTree.lua gives
    such an option its node's id when it loads the tree, so the skill is only known by name there."""
    options = { }
    node = re.compile(r'\n\t\t\[(\d+)\]=\{\n(.*?)\n\t\t\},', re.S)
    entry = re.compile(r'\n\t{4}(?:\[\d+\]|\["[^"\n]*"\])=\{\n(.*?)\n\t{4}\},?', re.S)
    for path in sorted((root / "TreeData").glob("*/tree.lua")):
        for node_id, block in node.findall(path.read_text(encoding="utf-8")):
            if "\n\t\t\toptions={" not in block:
                continue
            skills = { }
            for body in entry.findall(block.split("\n\t\t\toptions={", 1)[1]):
                id_, name = re.search(r'\n\t{5}id=(\d+),', body), re.search(r'\n\t{5}name="((?:[^"\\]|\\.)*)",', body)
                if id_ and name:
                    skills[re.sub(r"\\(.)", r"\1", name.group(1))] = int(id_.group(1))
            if skills:
                options[int(node_id)] = skills
    return options


def write_passives(target, spec):
    """zh_passives.lua: the stats of every passive skill that has any, by its node id, which is the
    id of a node of PoB's tree data and of the options a node offers; a flat list of alternating
    stat id and value. Under the key "options" comes, per node, the node id of the skill behind
    each of its options. Returns how many skills were written and how many were left out because
    one of their stats has no id."""
    stats = dat_tables.load_table(env.GAMEDATA, "stats", spec["stats"])
    passives = dat_tables.load_table(env.GAMEDATA, "passiveskills", spec["passiveskills"])
    columns = {col["name"]: i for i, col in enumerate(spec["passiveskills"])}
    written = skipped = 0
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's tables: the stats of the passive skills by their\n"
                  "-- node id, the id of a node of PoB's tree data and of the options a node offers; alternating\n"
                  "-- stat id and value. Under \"options\": per node, the node id of the skill behind each of its\n"
                  "-- options, from PoB's tree data.\nreturn {\n")
        for row in range(passives.row_count):
            pairs = []
            keys = passives.cell(row, columns["Stats"]) or []
            for i, key in enumerate(keys):
                stat = key is not None and stats.cell(key, 0)
                value = passives.cell(row, columns[f"Stat{i + 1}"])
                if stat is None or value is None:
                    break
                pairs.append((stat, value))
            if not pairs:
                continue
            if len(pairs) < len(keys):
                skipped += 1
                continue
            out.write(f"\t[{passives.cell(row, columns['PassiveSkillNodeId'])}] = {{" + ", ".join(f"{lua(stat)}, {value:g}" for stat, value in pairs) + "},\n")
            written += 1
        options = tree_options(env.ROOT)
        out.write('\toptions = {\n')
        for node_id, skills in sorted(options.items()):
            out.write(f"\t\t[{node_id}] = {{" + ", ".join(f"[{lua(name)}] = {skill}" for name, skill in skills.items()) + "},\n")
        out.write("\t},\n}\n")
    return written, skipped


# The domains of the mods table (counted from 1, as the exporter's enum lists them) whose mods PoB
# shows as lines of an item: Generic Modifiers, Flasks and Charms, Crafted, Jewel, Fragments &
# Scarabs, Unique Jewel, Veiled Prefixes.
ITEM_MOD_DOMAINS = (1, 2, 10, 11, 15, 22, 23)


def write_mods(target, spec):
    """zh_mods.lua: the stats of the mods an item can have, grouped by their stats, each group with
    the widest range any of its mods has per stat: { "stat id", lowest, highest, ... }. PoB keeps an
    item's modifier lines as English text; LaunchZh.lua has PoB's describeStats() word these stats
    in English and in Chinese and matches the lines against the English. Returns (groups, mods)."""
    stats = dat_tables.load_table(env.GAMEDATA, "stats", spec["stats"])
    mods = dat_tables.load_table(env.GAMEDATA, "mods", spec["mods"])
    scols = {col["name"]: i for i, col in enumerate(spec["mods"])}
    groups = { }
    count = 0
    for row in range(mods.row_count):
        if mods.cell(row, scols["Domain"]) not in ITEM_MOD_DOMAINS:
            continue
        cells = []
        for i in range(1, 7):
            key = mods.cell(row, scols[f"Stat{i}"])
            if key is None:
                continue
            stat, value = stats.cell(key, 0), mods.cell(row, scols[f"Stat{i}Value"])
            if stat is None or value is None:
                break
            cells.append((stat, value[0], value[1]))
        if not cells or len(cells) < sum(1 for i in range(1, 7) if mods.cell(row, scols[f"Stat{i}"]) is not None):
            continue
        count += 1
        group = groups.setdefault(tuple(stat for stat, _, _ in cells), { })
        for n, (_, low, high) in enumerate(cells):
            widest = group.setdefault(n, [low, high])
            widest[0], widest[1] = min(widest[0], low), max(widest[1], high)
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by tools/build_zh.py from the game's tables: the stats of the mods an item can have, by their\n"
                  "-- stats, each with the widest range any of them has; alternating stat id, lowest and highest value.\nreturn {\n")
        for signature, ranges in sorted(groups.items()):
            out.write("\t{" + ", ".join(f"{lua(stat)}, {ranges[n][0]:g}, {ranges[n][1]:g}" for n, stat in enumerate(signature)) + "},\n")
        out.write("}\n")
    return len(groups), count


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


def export_game_data(game, oodle_dll):
    """Step 1: everything the other steps read, straight out of the bundles."""
    decoder, note = env.get_decoder(oodle_dll)
    print(f"  decoder: {note}")
    index = poe_bundles.GameIndex(game, poe_bundles.Oodle(decoder))
    paths = [p for p in index.paths if p.startswith("data/statdescriptions/") or p.startswith(ZH_TABLES)]
    names = {p.rsplit("/", 1)[1][:-7] for p in paths if p.endswith(".datc64")}
    names.add("stats")  # the stat ids of the passive skills; the Chinese client has no copy of this table
    names.add("grantedeffects")  # the ids of the skills, which the descriptions are written by; as stats
    paths += [p for p in index.paths if p.startswith("data/balance/") and p.count("/") == 2 and p.endswith(".datc64") and p.rsplit("/", 1)[1][:-7] in names]
    if env.GAMEDATA.is_dir():
        shutil.rmtree(env.GAMEDATA)  # a rebuild: files the game no longer has must not linger
    total = 0
    for p in sorted(paths):
        target = env.GAMEDATA / p
        target.parent.mkdir(parents=True, exist_ok=True)
        with open(target, "wb") as f:
            f.write(index.read(p))
        total += target.stat().st_size
    (env.BUILD / "game.txt").write_text(str(game), encoding="utf-8")
    return f"{len(paths)} files, {total:,} bytes -> {env.GAMEDATA}"


def characters():
    """Every character outside ASCII in the translations, in zh.lua and the review lists, plus
    EXTRA_CHARACTERS, in atlas order."""
    chars = set(EXTRA_CHARACTERS)
    for name in (env.TRANSLATE / "zh.lua", env.ZH / "csd_pairs.tsv", env.ZH / "dat_pairs.tsv"):
        chars.update(ch for ch in name.read_text(encoding="utf-8") if ord(ch) >= 0x80 and ch.isprintable())
    return "".join(sorted(chars))


def build_atlases(font, index):
    """Step 4: one atlas per font height, named sh<em> as font.lua expects."""
    folder = env.ZH / "font"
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
    host = env.ROOT / "Update.exe"
    if not host.is_file():
        return f"runtime/Update.exe not found, {unchecked}"
    files = sorted((env.ZH / "Data").rglob("*.lua")) + sorted((env.ZH / "font").glob("*.lua")) + [env.TRANSLATE / name for name in OVERLAY_LUA]
    folder = env.BUILD / "check"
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
    ap.add_argument("--oodle", help="decoder DLL to use instead of build/ooz/libooz.dll")
    args = ap.parse_args()

    if not (env.ROOT / "Launch.lua").is_file():
        raise env.Missing(f"No Path of Building in {env.ROOT}: unpack the official portable build there")
    env.BUILD.mkdir(parents=True, exist_ok=True)
    log = open(env.BUILD / "rebuild.log", "w", encoding="utf-8")
    sys.stdout.reconfigure(encoding="utf-8")  # a pipe gets the locale's code page otherwise
    sys.stdout = Tee(sys.stdout, log)
    started = time.time()

    def step(number, text):
        print(f"[{number}/5] {text} ... ", end="", flush=True)
        return time.time()

    def done(mark):
        print(f"  done, {time.time() - mark:.0f} s")

    if args.no_extract:
        if not (env.GAMEDATA / "data" / "statdescriptions").is_dir():
            raise SystemExit("build/gamedata is missing: run once without --no-extract")
        if not (env.GAMEDATA / "data" / "balance" / "stats.datc64").is_file():
            raise SystemExit("build/gamedata/data/balance/stats.datc64 is missing (it was added later): run once without --no-extract")
        print("[1/5] keeping build/gamedata")
    else:
        mark = step(1, "exporting game data")
        print()
        game = env.find_game(args.game)
        print("  game: " + str(game))
        print("  " + export_game_data(game, args.oodle))
        done(mark)

    mark = step(2, "building stat descriptions")
    print()
    scopes = csd_export.load_scopes(env.GAMEDATA)
    csd_export.write_lua_scopes(scopes, env.ZH / "Data" / "StatDescriptions", LANG, env.ROOT / "Data" / "StatDescriptions")
    csd_export.write_pairs(scopes, env.ZH / "csd_pairs.tsv", LANG)
    target = env.ZH / "Data" / "zh_keywords.lua"
    print(f"  {csd_export.write_keyword_words(scopes, target, LANG)} keyword words -> {target}")
    done(mark)

    mark = step(3, "pairing the table strings")
    print()
    # PoB's specs are out of date for some tables; that is known, so only the summary is wanted.
    spec = dat_tables.load_spec(TOOLS / "spec.lua")  # the release ships no Export folder; tools\ holds a copy of the pin's
    dat_tables.write_pairs(env.GAMEDATA, env.ZH / "dat_pairs.tsv", spec, report_skips=False)
    target = env.ZH / "Data" / "zh_names.lua"
    print(f"  {write_names(target)} names -> {target}")
    target = env.ZH / "Data" / "zh_hashlines.lua"
    targetForms = env.ZH / "Data" / "zh_hashforms.lua"
    lines, forms = write_hash_lines(target, targetForms)
    print(f"  {lines} #-form mod lines -> {target}")
    print(f"  {forms} skeleton mod lines -> {targetForms}")
    target = env.ZH / "Data" / "zh_flavours.lua"
    print(f"  {write_flavours(target)} flavour texts -> {target}")
    target = env.ZH / "Data" / "zh_variantnames.lua"
    print(f"  {write_variant_names(target)} variant names -> {target}")
    target = env.ZH / "Data" / "zh_passives.lua"
    written, skipped = write_passives(target, spec)
    print(f"  {written} passive skills with stats -> {target}" + (f", {skipped} left out because a stat of them has no id" if skipped else ""))
    target = env.ZH / "Data" / "zh_mods.lua"
    groups, mods = write_mods(target, spec)
    print(f"  {mods} item mods as {groups} groups of stats -> {target}")
    target = env.ZH / "Data" / "KeywordPopups.lua"
    print(f"  {write_keyword_popups(target, spec)} keyword popups -> {target}")
    target = env.ZH / "Data" / "zh_descriptions.lua"
    print(f"  {write_descriptions(target, spec)} skill descriptions -> {target}")
    done(mark)

    mark = step(4, "baking glyph atlases")
    font, note = env.pick_font(args.font)
    print("\n  font: " + note)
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
    log.write(f"\nRebuilt build in {time.time() - started:.0f} s.\n")
    log.close()
    sys.stdout = sys.stdout.console
    print(f"Rebuilt build in {time.time() - started:.0f} s. Log: {env.BUILD / 'rebuild.log'}")
    print("Launch:  " + env.LAUNCH + "   (add --selftest to run the checks once)")


if __name__ == "__main__":
    try:
        main()
    except env.Missing as err:
        raise SystemExit(str(err))
