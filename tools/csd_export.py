#!/usr/bin/env python3
"""Turn the game's stat description files (.csd) into PoB's StatDescriptions Lua, in any language.

A .csd file holds every language: the English lines come first, then one `lang "<Language>"` block
per language. PoB's exporter (src/Export/Scripts/statdesc.lua) keeps only the lines before the first
`lang`, so the same parsing with another language selected gives a drop-in replacement for
src/Data/StatDescriptions/ that the overlay can serve through LoadModule().

    python csd_export.py pairs <gamedata dir> <out.tsv> [--lang NAME]
    python csd_export.py lua   <gamedata dir> <out dir> --lang NAME [--pob-data src/Data/StatDescriptions]

pairs  one line per description with its English and translated text, for review
lua    one .lua per .csd, laid out like src/Data/StatDescriptions/; descriptions without a
       translation in that language keep their English lines

build_zh.py also calls write_keyword_words(): the word a stat description shows for a keyword
([id|word], linked to its popup) in English and in the language, by the keyword's id.
"""

import argparse
import collections
import re
import sys
from pathlib import Path

STAT = r"[A-Za-z0-9_%+\-%]+"  # the characters Lua's %w class covers in a stat id
SPECIFIC = "specific_skill_stat_descriptions/"
TAG = re.compile(r"\[([^|\]]+)\|?([^\]]*)\]")  # a keyword the game links to its popup: [id] or [id|shown]


def escape_ggg(text):
    """escapeGGGString: <tag>{text} keeps text, [Tag] and [Tag|shown] keep what the game displays."""
    text = re.sub(r"<[^>]+>\{([^}]+)\}", r"\1", text)
    text = re.sub(r"\[([^|\]]+)\]", r"\1", text)
    return re.sub(r"\[[^|]+\|([^|]+)\]", r"\1", text)


def sanitise(text):
    """sanitiseText, minus its last rule, which rewrites every non-ASCII byte to '?'."""
    text = re.sub(r"<[^<>]*>", "", text)
    for dash in "\u2010\u2011\u2012\u2013\u2014\u2015\u2212":
        text = text.replace(dash, "-")
    text = text.replace("\u2022 ", "").replace("\u2022", "")
    for src, dst in (("\u00e4", "a"), ("\u00f6", "o"), ("\u00ed", "i"), ("\u00f3", "o")):
        text = text.replace(src, dst)
    return text


def number_or_text(token):
    return int(token) if re.fullmatch(r"-?\d+", token) else token


def parse_text_line(line):
    """`<limits> [<quality>] "<text>" [<special token> <value>...]` -> the desc table PoB builds and
    the keyword tags of the text as (id, word shown), or None."""
    m = re.search(r'([\d\-#| !]+)\s*([A-Za-z0-9_]*)\s*"(.*?)"\s*(.*)', line)
    if not m:
        return None
    limits, quality, text, special = m.groups()
    desc = {}
    tokens = re.findall(r"[A-Za-z0-9_%]+", special)
    i = 0
    while i < len(tokens):
        if tokens[i] == "canonical_line":
            spec, i = {"k": "canonical_line", "v": True}, i + 1
        elif i + 1 < len(tokens):
            spec, i = {"k": tokens[i], "v": number_or_text(tokens[i + 1])}, i + 2
        else:
            break
        desc[len(desc) + 1] = spec
    limit = {}
    for n, token in enumerate(re.findall(r"[!\d\-#|]+", limits), 1):
        if token == "#":
            entry = {1: "#", 2: "#"}
        elif re.fullmatch(r"-?\d+", token):
            entry = {1: int(token), 2: int(token)}
        elif negated := re.fullmatch(r"!(-?\d+)", token):
            entry = {1: "!", 2: int(negated.group(1))}
        else:
            low, high = re.match(r"([\d\-#]+)\|([\d\-#]+)", token).groups()
            entry = {1: number_or_text(low), 2: number_or_text(high)}
        limit[n] = entry
    desc["limit"] = limit
    if "gem_quality" in quality:
        desc["gem_quality"] = True
    desc["text"] = re.sub(r"\\([^nb])", r"\\n\1", sanitise(escape_ggg(text)))
    return desc, [(id_, shown or id_) for id_, shown in TAG.findall(text)]


def parse_csd(text):
    """-> (parent scope or None, descriptors); each descriptor has stats, and language blocks by
    language name with None for the lines before the first `lang` line (the English ones)."""
    parent = None
    descriptors = []
    current = None
    prepend = ""
    for raw in text.splitlines():
        line = prepend + raw
        prepend = ""
        if m := re.search(r'include "Data/StatDescriptions/(.+)\.csd"$', line):
            parent = m.group(1).replace("\\", "/").replace("/statset", "_statset")
        elif m := re.search("no_description (" + STAT + ")", line):
            descriptors.append({"stats": [m.group(1)], "langs": None})
        elif "handed_description" in line or ("description" in line and "_description" not in line):
            m = re.search(r"description ([A-Za-z0-9_]+)", line)
            current = {"stats": None, "name": m and m.group(1), "lang": None, "langs": {None: []}, "tags": {None: []}}
            descriptors.append(current)
        elif current is None:
            continue
        elif current["stats"] is None:
            if m := re.search(r"\d+\s+([A-Za-z0-9_%+\-% ]+)", line):
                current["stats"] = re.findall(STAT, m.group(1))
            else:
                prepend = line
        elif m := re.search(r'lang "(.+)"', line):
            current["lang"] = m.group(1)
            current["langs"].setdefault(m.group(1), [])
            current["tags"].setdefault(m.group(1), [])
        elif "table_only" not in line:
            if parsed := parse_text_line(line):
                current["langs"][current["lang"]].append(parsed[0])
                current["tags"][current["lang"]].append(parsed[1])
    return parent, descriptors


def scope_table(parent, descriptors, lang):
    """The table PoB writes for one scope: descriptors by index, stats by name, parent scope."""
    table = {}
    for index, descriptor in enumerate(descriptors, 1):
        langs = descriptor["langs"] or {}
        block = langs.get(lang) or langs.get(None) or []
        entry = {1: dict(enumerate(block, 1)), "stats": dict(enumerate(descriptor["stats"], 1))}
        if descriptor.get("name"):
            entry["name"] = descriptor["name"]
        table[index] = entry
        for stat in descriptor["stats"]:
            table[stat] = index
    if parent:
        table["parent"] = parent
    return table


def quote(text):
    return '"' + text.replace("\n", "\\n").replace('"', '\\"') + '"'


def write_lua(out, value, indent):
    """writeLuaTable: numeric keys first, identifier keys bare, strings in double quotes."""
    keys = sorted(value, key=lambda k: (0, k) if isinstance(k, int) else (1, k))
    if not keys:
        out.write("{\n\n" + "\t" * (indent - 1) + "}")
        return
    out.write("{\n")
    for i, key in enumerate(keys):
        out.write("\t" * indent)
        if isinstance(key, str) and re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", key) and key not in ("hexproof", "in"):
            out.write(key + "=")
        else:
            out.write("[" + (str(key) if isinstance(key, int) else quote(key)) + "]=")
        item = value[key]
        if isinstance(item, dict):
            write_lua(out, item, indent + 1)
        elif isinstance(item, bool):
            out.write("true" if item else "false")
        elif isinstance(item, int):
            out.write(str(item))
        else:
            out.write(quote(item))
        out.write(",\n" if i < len(keys) - 1 else "\n")
    out.write("\t" * (indent - 1) + "}")


def output_name(scope):
    if scope.startswith(SPECIFIC):
        return "Specific_Skill_Stat_Descriptions/" + scope[len(SPECIFIC):].replace("/", "_") + ".lua"
    return scope + ".lua"


def load_scopes(gamedata):
    root = Path(gamedata, "data", "statdescriptions")
    scopes = {}
    for file in sorted(root.rglob("*.csd")):
        scope = file.relative_to(root).as_posix()[:-4]
        scopes[scope] = parse_csd(file.read_bytes().decode("utf-16"))
    return scopes


def write_pairs(scopes, path, lang):
    translated = missing = mismatched = 0
    with open(path, "w", encoding="utf-8", newline="\n") as out:
        out.write("scope\tstats\tnotes\tenglish\ttranslated\n")
        for scope, (_, descriptors) in scopes.items():
            for d in descriptors:
                langs = d["langs"] or {}
                english = [x["text"] for x in langs.get(None) or []]
                other = [x["text"] for x in langs.get(lang) or []]
                if not english and not other:
                    continue
                if not other:
                    missing, notes = missing + 1, "no translation"
                elif len(english) != len(other):
                    mismatched += 1
                    notes = f"line count differs: {len(english)} vs {len(other)}"
                else:
                    translated, notes = translated + 1, ""
                for n in range(max(len(english), len(other))):
                    en = english[n] if n < len(english) else ""
                    zh = other[n] if n < len(other) else ""
                    out.write(f"{scope}\t{' '.join(d['stats'])}\t{notes if n == 0 else ''}\t{en}\t{zh}\n")
    print(f"{len(scopes)} files: {translated} descriptions translated, {missing} English only, {mismatched} with differing line counts -> {path}")


def write_keyword_words(scopes, path, lang):
    """zh_keywords.lua: {keyword id: {English word shown: {Chinese word shown, ...}}}, from the tags
    the game puts on one stat description in English and in the language. The Chinese varies with
    the text for some words; the most frequent comes first, and four are kept. Returns how many
    words were written."""
    counts = { }
    for _, descriptors in scopes.values():
        for d in descriptors:
            langs, tags = d["langs"] or { }, d.get("tags") or { }
            english, other = tags.get(None) or [ ], tags.get(lang) or [ ]
            if len(english) != len(other):
                continue
            for en_tags, zh_tags in zip(english, other):
                shown = { id_: word for id_, word in zh_tags }
                for id_, word in en_tags:
                    if id_ in shown:
                        counts.setdefault(id_, { }).setdefault(word, collections.Counter())[shown[id_]] += 1
    words = 0
    with open(path, "w", encoding="utf-8", newline="\n") as out:
        out.write("-- Generated by translate/tools/csd_export.py from the game's .csd files; do not edit.\n"
                  "-- The words a stat description shows for a keyword, English -> the language's, by the\n"
                  "-- keyword's id, the most frequent first; the keywords a node has in PoB's tree data are\n"
                  "-- these English words.\nreturn {\n")
        for id_ in sorted(counts):
            out.write("\t[" + quote(id_) + "] = {\n")
            for word, tally in sorted(counts[id_].items()):
                out.write("\t\t[" + quote(word) + "] = { " + ", ".join(quote(shown) for shown, _ in tally.most_common(4)) + " },\n")
                words += 1
            out.write("\t},\n")
        out.write("}\n")
    return words


def write_lua_scopes(scopes, out_dir, lang, pob_data):
    out_dir = Path(out_dir)
    stats_in_game = set()
    for scope, (parent, descriptors) in scopes.items():
        target = out_dir / output_name(scope)
        target.parent.mkdir(parents=True, exist_ok=True)
        with open(target, "w", encoding="utf-8", newline="\n") as out:
            out.write("-- Generated by translate/tools/csd_export.py from the game's .csd files; do not edit.\n")
            out.write("-- Item data (c) Grinding Gear Games\n\nreturn ")
            write_lua(out, scope_table(parent, descriptors, lang), 1)
        for d in descriptors:
            stats_in_game.update(d["stats"])
    print(f"wrote {len(scopes)} scopes to {out_dir}")
    if pob_data:
        pob = set()
        for file in Path(pob_data).rglob("*.lua"):
            with open(file, encoding="utf-8") as f:
                pob.update(re.findall(r'^\t\["(.+)"\]=\d+,', f.read(), re.M))
        covered = len(pob & stats_in_game)
        print(f"PoB knows {len(pob)} stat ids; {covered} ({covered / len(pob):.1%}) are in this game data, {len(pob - stats_in_game)} are not")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=("pairs", "lua"))
    ap.add_argument("gamedata", help="folder holding data/statdescriptions/, e.g. translate/build/gamedata")
    ap.add_argument("out", help="pairs: .tsv file; lua: output folder")
    ap.add_argument("--lang", default="Simplified Chinese", help='language as written in the lang "..." line')
    ap.add_argument("--pob-data", help="lua: PoB\'s src/Data/StatDescriptions, to report stat coverage")
    args = ap.parse_args()

    scopes = load_scopes(args.gamedata)
    if args.command == "pairs":
        write_pairs(scopes, args.out, args.lang)
    else:
        write_lua_scopes(scopes, args.out, args.lang, args.pob_data)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
