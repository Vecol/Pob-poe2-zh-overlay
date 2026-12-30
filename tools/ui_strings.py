#!/usr/bin/env python3
"""List the English text Path of Building's own interface is made of, and check zh.lua
against it. This does for PoB what xgettext would do if PoB marked its strings, which it does not.

    python ui_strings.py           summary on screen, review list in build/zh/ui_strings.tsv
    python ui_strings.py --all     also print every text zh.lua does not translate
    python ui_strings.py --file Classes/TreeTab.lua     only those of one source file, as keys
    python ui_strings.py --non-keys    also list the texts that are no key, for selftest/composeprobe.lua

String literals under src/Modules and src/Classes that look like something a user reads are the
candidates (and Data/BossSkills.lua, PoB's notes on the skills of a boss). A single word only counts as the label argument of a control constructor or as the value
of label = / title =, since PoB is full of single-word identifiers; anything with a space counts,
unless it is a table key. The value of label = or defaultText = always counts, whatever it looks
like, and so does a column format of the calcs tab that is plain text (format = "Total:"; the ones
with {placeholders} are filled in at run time). The frame string.format lays a number or a name into
(s_format("x %.2f ^8(increased/reduced)"): a line of a breakdown, a message) counts when it reads
like text, and so do the worded literals of the calculation modules (Calc*.lua), which are lines of
a breakdown or the source of a modifier. A frame PoB joins with .. from its literals and what it
fills in ('" ^8(base "..val.text.." cost)"') counts as one frame, with %s where the filled-in part
stands, and its literals are not listed on their own; such a line is keyed finished, once for each
word PoB fills in ("base mana cost"). A frame PoB joins onto a name or an expression it starts
with ('triggerName .. " has no base cooldown"') counts as one frame too, with %s where that stands,
in the calculation modules and wherever use_of() knows that a text is shown.
Such a frame is translated when every piece between its colour codes is only numbers and operators,
or a key, or a label the tables hold with a number behind it ("Life: %d"), or is held finished, with
what PoB fills into it ("Energy Shield%s" is "Energy Shield"), or when a key with placeholders fits
the whole frame the way translate() matches it with the codes inside dropped ("(Raw ailment DPS is
overcapped by %d : %d%)"); the reasons a breakdown line puts in brackets are keyed without them, with
%d where Lua's %.2f puts a number. Long strings ([[...]]), which PoB keeps its longer help texts in,
count like the others. zh.lua is read as pure data, one ["English"] = "中文" per line; keys are the
text without its colour codes (^7, ^xRRGGBB), and for a text with line breaks one line at a time,
since PoB's tooltips hand their lines to DrawString one by one. A key may hold
a %s for a name or a %d for a number PoB puts into a text ("Are you sure you want to delete '%s?'");
it is known when every part of it is in some text of src/, when it is the frame of a piece of a
format string, or when it is such a piece with what PoB fills into it ("of damage taken from an
Average hit"). A name the game's tables hold (build/zh/Data/zh_names.lua) counts as translated, as
LaunchZh.lua finds it at run time. The exit code is 1 when zh.lua holds a key that src/ does not
contain, and loading stops at a key the table holds twice.
"""

import argparse
import bisect
import json
import re
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))  # -I leaves the folder of the script out of sys.path
import env  # noqa: E402

CODE = re.compile(r"\^(?:x[0-9A-Fa-f]{6}|\d)")
ENTRY = re.compile(r'^\s*\["((?:[^"\\]|\\.)*)"\]\s*=\s*"((?:[^"\\]|\\.)*)"\s*,?\s*$')
LONG_BRACKET = re.compile(r"\[(=*)\[")
NOT_CODE = re.compile(r"[\\{}<>|]")  # a percent sign is not code where the text is known to be shown
FILE_TYPE = re.compile(r"\.(?:lua|png|xml|build|txt|json|html?|csv|zip|dll)\b", re.I)
FORMAT_CALLS = ("s_format", "format")  # the first argument of these is the frame a number or a name is laid into
LOG_CALLS = ("ConPrintf", "error", "assert", "print")  # what these print or raise is for whoever runs the code
PATTERN = re.compile(r"%[adlpsuwy%]|\.[+*?]")  # a Lua pattern ("Many Sources:(.+)"), not a text
SPEC = re.compile(r"%[-+0#]*\d*(?:\.\d*)?[dfgsu]")  # a format spec of Lua's string.format, as PoB uses them ("%.f" too)
REASON = re.compile(r"\^8 ?\(")  # the grey brackets a line of a breakdown puts its reason in
FORMULA = re.compile(r"\b(?:sqrt|min|max|abs|floor|ceil|round|pow)\b")  # the names a formula of a breakdown may hold
LABEL_CALLS = ("ButtonControl", "CheckBoxControl", "LabelControl", "SectionControl")  # label is their third argument
ASSIGNED = re.compile(r"\b(label|title|text|tooltipText|detail|description|format|section|defaultText|disableReason|infoMessage|[A-Za-z]*[Tt]ooltip)\s*=\s*$")
UNESCAPE = {"n": "\n", "t": "\t"}


def unescape(literal):
    return re.sub(r"\\(.)", lambda m: UNESCAPE.get(m.group(1), m.group(1)), literal)


def shape(text):
    """A format string with every spec as what it stands for in the finished text: 0 for a number, X
    for a name, % for %%. "%.2f ^8(base)" is "0 ^8(base)"."""
    return SPEC.sub(lambda m: "X" if m.group().endswith("s") else "0", text).replace("%%", "%")


def key_spelling(piece):
    """A piece of a format string the way it goes into zh.lua: %d where Lua's %.2f or %g puts a number,
    %s where %s puts a name, one % for %%."""
    return SPEC.sub(lambda m: "%s" if m.group().endswith("s") else "%d", piece).replace("%%", "%")


def string_end(source, start):
    """Index just past the string that starts at start."""
    quote, j = source[start], start + 1
    while j < len(source) and source[j] != quote:
        j += 2 if source[j] == "\\" else 1
    return j + 1


def blank_comments(source):
    """The chunk with its comments replaced by spaces: offsets stay valid and quotes inside comments
    no longer look like strings to the scans below."""
    out, i = list(source), 0
    while i < len(source):
        bracket = LONG_BRACKET.match(source, i + 2) if source.startswith("--", i) else LONG_BRACKET.match(source, i)
        if source.startswith("--", i):
            close = "]" + bracket.group(1) + "]" if bracket else "\n"
            found = source.find(close, bracket.end() if bracket else i)
            stop = len(source) if found < 0 else found + (len(close) if bracket else 0)
            out[i:stop] = " " * (stop - i)
            i = stop
        elif source[i] in "\"'":
            i = string_end(source, i)
        elif bracket:
            close = "]" + bracket.group(1) + "]"
            found = source.find(close, bracket.end())
            i = len(source) if found < 0 else found + len(close)
        else:
            i += 1
    return "".join(out)


def literals(source):
    """Yield (offset of the text, text, is long) of every quoted string in a chunk without comments;
    the texts of long strings, which PoB keeps its longer help texts in, are yielded like the others."""
    i = 0
    while i < len(source):
        if source[i] in "\"'":
            yield i + 1, source[i + 1:string_end(source, i) - 1], False
            i = string_end(source, i)
        elif bracket := LONG_BRACKET.match(source, i):
            close = "]" + bracket.group(1) + "]"
            found = source.find(close, bracket.end())
            if found < 0:
                return
            yield bracket.end(), source[bracket.end():found], True
            i = found + len(close)
        else:
            i += 1


def mask_long_strings(source):
    """The chunk with every long string replaced by a quoted string of spaces of the same length, so
    that the scans that tell what a string is used for see a long string as the string it is."""
    out = list(source)
    i = 0
    while i < len(source):
        if source[i] in "\"'":
            i = string_end(source, i)
        elif bracket := LONG_BRACKET.match(source, i):
            close = "]" + bracket.group(1) + "]"
            found = source.find(close, bracket.end())
            if found < 0:
                break
            for k in range(i, found + len(close)):
                out[k] = " "
            out[i] = '"'  # the quotes stand where the brackets did, the text in between is blanked
            out[found + len(close) - 1] = '"'
            i = found + len(close)
        else:
            i += 1
    return "".join(out)


def argument(source, offset):
    """(callee, index, opening parenthesis) when the string starting at offset is a direct argument of
    a call, counting from 1; (None, 0, -1) otherwise."""
    depth, i = 0, offset - 1
    while i >= 0 and not (depth == 0 and source[i] in "({["):
        if source[i] in ")}]":
            depth += 1
        elif source[i] in "({[":
            depth -= 1
        elif source[i] in "\"'":
            i = source.rfind(source[i], 0, i)  # the opening quote of the string ending here
        i -= 1
    if i < 0 or source[i] != "(":
        return None, 0, -1
    callee = re.search(r"(\w+)\s*$", source[max(0, i - 60):i])
    index, depth, j = 1, 0, i + 1
    while j < offset:
        if source[j] in "\"'":
            j = string_end(source, j) - 1
        elif source[j] in "({[":
            depth += 1
        elif source[j] in ")}]":
            depth -= 1
        elif source[j] == "," and depth == 0:
            index += 1
        j += 1
    return callee and callee.group(1), index, i


def inside_table(source, offset):
    """The offset of the "{" of the table literal the string starting at offset is a value of, or -1
    when the string stands directly in a call or elsewhere."""
    depth, i = 0, offset - 2  # offset - 1 is the opening quote
    while i >= 0 and not (depth == 0 and source[i] in "({["):
        if source[i] in ")}]":
            depth += 1
        elif source[i] in "({[":
            depth -= 1
        elif source[i] in "\"'":
            i = source.rfind(source[i], 0, i)
        i -= 1
    return i if i >= 0 and source[i] == "{" else -1


def use_of(source, offset):
    """What the string starting at offset is used as: a control's label, a popup's title or message,
    a tooltip line, the value of label = and the like; "other" when it is none of those."""
    callee, index, _ = argument(source, offset - 1)
    if callee is None:
        # a value of a drop-down's list, written inline: DropDownControl(anchor, position, { "Names", ... })
        table = inside_table(source, offset)
        callee, index, _ = argument(source, table - 1) if table >= 0 else (None, 0, -1)
        if callee == "DropDownControl" and index == 3:
            return "drop-down value"
    if callee in LABEL_CALLS and index == 3:
        return callee
    if callee == "AddLine" and index == 2:
        return "tooltip line"
    if callee == "DrawString" and index == 6:
        return "drawn text"  # drawn straight to the screen, as the title bar's "Current build:  "
    if callee == "t_insert" and index == 2 and "toastMessages" in source[max(0, offset - 80):offset - 1]:
        return "toast"  # a message shown in a box at the bottom left, as the developer mode warning
    if callee and callee.startswith("Open") and index <= 5:
        return callee
    assigned = ASSIGNED.search(source[max(0, offset - 60):offset - 1])  # offset - 1 is the opening quote
    return assigned and assigned.group(1) + " =" or "other"


def chain(source, offset, raw, long):
    """The frame a literal starts when PoB joins it to what it fills in with ..: the parts of the
    chain, its literals as they are and %s where an expression stands ('" ^8(base "..val.text.." cost)"'
    is [" ^8(base ", "%s", " cost)"]), and where each part begins in the source (a literal where its
    text begins, as literals() counts; a filled-in part at -1); None when nothing is joined to the literal."""
    parts, starts, i = [raw], [offset], offset + len(raw) + (2 if long else 1)  # just past the closing quotes
    while True:
        j = i
        while j < len(source) and source[j] in " \t\r\n":
            j += 1
        if not source.startswith("..", j):
            break
        j += 2
        while j < len(source) and source[j] in " \t\r\n":
            j += 1
        if j < len(source) and source[j] in "\"'":
            close = string_end(source, j)
            parts.append(source[j + 1:close - 1])
            starts.append(j + 1)  # as literals() counts: the first character inside the quotes
            i = close
            continue
        bracket = LONG_BRACKET.match(source, j)
        if bracket:  # a long string PoB joins on ('tooltip = [[…]]..tostring(n)..[[…]]')
            close = "]" + bracket.group(1) + "]"
            end = source.find(close, bracket.end())
            if end >= 0:
                parts.append(source[bracket.end():end])
                starts.append(bracket.end())
                i = end + len(close)
                continue
        depth, k = 0, j  # the expression: up to the next .. or the end of the list it stands in
        while k < len(source):
            c = source[k]
            if c in "\"'":
                k = string_end(source, k)
            elif c in "([{":
                depth, k = depth + 1, k + 1
            elif depth == 0 and (c in ",)]}\n" or source.startswith("..", k)):
                break  # a line break ends the operand too: the next line is another statement
            elif c in ")]}":
                depth, k = depth - 1, k + 1
            else:
                k += 1
        parts.append("%s")
        starts.append(-1)
        i = k
    return (parts, starts) if len(parts) > 1 else None


def first_of_chain(source, offset):
    """Whether the literal whose text begins at offset is the first string of a chain that begins with
    an expression, not with a literal ('triggerName .. " has no base cooldown"'): the operands before
    the literal, read backwards over the .., hold no string. The source comes without comments."""
    i = offset - 2  # the character before the opening quote
    first = True
    while True:
        while i >= 0 and source[i] in " \t\r\n":
            i -= 1
        if i < 1 or not source.startswith("..", i - 1):
            return not first  # nothing is joined in front of the literal, or the chain began with an expression
        first = False
        i -= 3  # past the ..
        while i >= 0 and source[i] in " \t\r\n":
            i -= 1
        while i >= 0:  # the operand: a call, an index or a bracketed expression, or a name
            c = source[i]
            if c in ")]":
                depth = 1
                i -= 1
                while i >= 0 and depth:
                    if source[i] in "\"'":
                        i = source.rfind(source[i], 0, i)
                    elif source[i] in ")]":
                        depth += 1
                    elif source[i] in "([":
                        depth -= 1
                    i -= 1
            elif c in "\"'":
                return False  # the chain holds a string before the literal
            elif c == "[" or c == "(":
                break  # the bracketed group was the whole operand
            elif c.isalnum() or c in "_." or (c == ":" and source[i - 1].isalnum()):
                i -= 1
            else:
                break


def load_dictionary(path):
    """zh.lua as {English: Chinese}; anything but data lines is an error, since only data may go there,
    and so is a key that is in the table twice: Lua keeps the latter without a word."""
    entries, lines = {}, {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        stripped = line.strip()
        if not stripped or stripped.startswith("--") or stripped in ("return {", "}"):
            continue
        entry = ENTRY.match(line)
        if not entry:
            raise SystemExit(f'{path}:{number}: not a ["English"] = "中文" line; zh.lua holds data only')
        key, value = unescape(entry.group(1)), unescape(entry.group(2))
        if key in entries:
            wording = "with the same value" if entries[key] == value else "with another value"
            raise SystemExit(f'{path}:{number}: "{key}" is in zh.lua twice (line {lines[key]} holds it {wording}); keep one')
        entries[key], lines[key] = value, number
    return entries


JOINED = { }  # the frame PoB joins with .. -> the parts it is made of, for covering it piece by piece too


def scan(root):
    """Everything under src/Modules and src/Classes, and Data/BossSkills.lua: {literal: [occurrences,
    first "file:line", use]} for the literals that look like text a user reads, and the set of all
    literals. Text with a space always counts, in case it is shown from somewhere use_of() does not
    know; a single word only counts where it is known to be shown, since PoB is full of single-word
    identifiers."""
    texts, every, joined = {}, set(), set()  # joined: where the literals of the registered frames begin
    for folder in ("Modules", "Classes", "Data"):
        for path in sorted((root / folder).rglob("*.lua")):
            if folder == "Data" and path.name != "BossSkills.lua":
                continue  # among PoB's data files only its notes on the skills of a boss are text of the interface
            source = blank_comments(path.read_text(encoding="utf-8", errors="replace"))
            masked = mask_long_strings(source)
            offsets = [0]
            for line in source.splitlines(keepends=True):
                offsets.append(offsets[-1] + len(line))
            for offset, raw, long in literals(source):
                literal = raw if long else unescape(raw)
                every.add(literal)
                callee, index, paren = argument(masked, offset - 1)  # as use_of() does: the character before the quote
                # what stands before the opening quotes; of a long string, before its two brackets
                before = source[max(0, offset - 8):offset - 2 if long else offset - 1].rstrip()
                if (path, offset) in joined:
                    continue  # a literal PoB joins onto the one before it: their frame stands for it
                # A frame PoB joins with .. from its literals and what it fills in ('" ^8(base "..val.text..
                # " cost)"') is one frame, with %s where the filled-in part stands; so is one it joins onto a
                # name or an expression it starts with ('triggerName .. " has no base cooldown"'), with %s
                # standing for that; and so is any other chain in a place that is shown ('"Tip: Press Ctrl+D"
                # ..itemTabHint.." to disable …"'), in the calculation modules and wherever use_of() knows
                # that a text is shown.
                parts = starts = None
                if callee in FORMAT_CALLS and index == 1 or REASON.search(raw):
                    parts, starts = chain(source, offset, raw, long) or (None, None)
                elif (callee not in LOG_CALLS and not before.endswith("[")  # not what these print, nor a table index
                      and (path.name.startswith("Calc") or use_of(masked, offset - 1 if long else offset) != "other")):
                    if not before.endswith(".."):
                        parts, starts = chain(source, offset, raw, long) or (None, None)
                    elif paren >= 0 and first_of_chain(masked, offset):
                        parts, starts = chain(source, offset, raw, long) or ([raw], [offset])
                        parts, starts = ["%s"] + parts, [-1] + starts
                        # a name PoB builds an identifier from ("damageType.."Min"") is no text; a colour
                        # code it puts in front ("colorCodes.TIP.."Tip: …"") is
                        if re.match(r"%s\w", "".join(parts)) and "olorCode" not in source[max(0, offset - 80):offset]:
                            parts = None
                if parts:
                    frame = unescape("".join(parts))
                    every.add(frame)
                    JOINED.setdefault(frame, [unescape(part) for part in parts])
                    frame_text = CODE.sub("", frame.strip())
                    # like a frame written in one piece; a text of several lines may be as long as a long string
                    if (2 <= len(frame_text) <= (1200 if "\n" in frame_text else 400) and re.search("[A-Za-z]{2}", frame_text)
                            and not FILE_TYPE.search(frame_text) and (" " in frame_text or REASON.search(frame))):
                        where = f"{path.relative_to(root).as_posix()}:{bisect.bisect_right(offsets, offset)}"
                        entry = texts.get(frame)
                        if entry is None:
                            texts[frame] = entry = [0, where, "format"]
                        elif entry[2] == "other":
                            entry[2] = "format"
                        entry[0] += 1
                        joined.update((path, start) for start in starts[1:] if start >= 0)
                        continue  # the frame stands for the literal it starts
                text = CODE.sub("", literal.strip())  # a long string usually starts with a line break
                block = long or "\n" in literal  # a text of several lines, however PoB wrote it
                # a tab that indents a line, as the longer tooltips have, is no reason to skip a text
                if (not 2 <= len(text) <= (1200 if block else 400) or not re.search("[A-Za-z]{2}", text)
                        or "\t" in re.sub(r"(?m)^\t+", "", literal)):
                    continue
                use = use_of(masked, offset - 1 if long else offset)  # a masked long string opens a character further left
                if use != "label =" and re.match(r"\s*=(?!=)", source[offset + len(raw) + (2 if long else 0):]):  # a table key, not shown
                    continue
                if callee in FORMAT_CALLS and index == 1:
                    # The frame a number or a name is laid into: a line of a breakdown or a message. It
                    # reads like text when it has words, or puts a reason in grey brackets.
                    outer, _, _ = argument(masked, paren)
                    if outer in LOG_CALLS:  # a message for whoever runs the code, not a text of the interface
                        continue
                    if not (REASON.search(literal) or " " in text) or FILE_TYPE.search(text):
                        continue
                    use = "format"
                elif REASON.search(literal):
                    use = "format"  # the same, joined from pieces: "x "..value.." ^8(more/less)"
                else:
                    # The calculation modules hold nothing a user does not read: lines of a breakdown, and
                    # the source of a modifier, which the breakdown lists. Elsewhere, what looks like code
                    # is code only where the scanner does not know that it is shown.
                    calc = path.name.startswith("Calc")
                    code = (FILE_TYPE.search(text) or NOT_CODE.search(text) or ("/" in text and " " not in text)
                            or callee in LOG_CALLS or before.endswith(("==", "~=")) or before.endswith("[")
                            or not re.search(r"[A-Za-z]{2}", FORMULA.sub("", text)))  # "= (sqrt(R*R*a - r*r*(a-1)) - r) * s + r"
                    if use == "other" and (code or ("%" in text and not calc) or (not calc and not re.match(r"[A-Za-z^(]", text))):
                        continue
                    if " " not in text and not (text[0].isupper() and use != "other"):
                        continue
                    # "VAR BOLD" is a font and "Many Sources:(.+)" a pattern, not texts
                    if use == "other" and calc and not text.isupper() and not PATTERN.search(text):
                        use = "calc"
                entry = texts.get(literal)
                if entry is None:
                    texts[literal] = entry = [0, f"{path.relative_to(root).as_posix()}:{bisect.bisect_right(offsets, offset)}", use]
                elif entry[2] == "other":
                    entry[2] = use
                entry[0] += 1
    return texts, every


def cell(text):
    """A text for one TSV cell: escaped backslashes and line breaks."""
    return text.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", " ")


def shown(text):
    return text.replace("\n", "\\n")[:110]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--all", action="store_true", help="also print every text zh.lua does not translate")
    ap.add_argument("--file", action="append", default=[], metavar="PREFIX",
                    help="instead of the summary: the shown texts without a translation whose first occurrence is in a file starting with PREFIX, one per line; may be given more than once")
    ap.add_argument("--non-keys", action="store_true",
                    help="also write build/zh/nonkeys.txt: every text of src/Modules and src/Classes that is not a key of zh.lua or zh_names.lua, for selftest/composeprobe.lua")
    args = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")  # a pipe gets the locale's code page otherwise

    dictionary = load_dictionary(env.TRANSLATE / "zh.lua")
    # LaunchZh.lua looks a text up in zh.lua and then among the game's names; when that table is built,
    # a name it holds counts as translated here too.
    game_names = { }
    names_path = env.ZH / "Data" / "zh_names.lua"
    if names_path.is_file():
        game_names = {unescape(key.group(1)): key.group(2) for key in re.finditer(r'^\t\["((?:[^"\\]|\\.)*)"\] = "((?:[^"\\]|\\.)*)"', names_path.read_text(encoding="utf-8"), re.M)}
    texts, every = scan(env.ROOT)  # the release lays the program's lua at the program root
    if args.non_keys:
        keys = set(dictionary)
        names = env.ZH / "Data" / "zh_names.lua"
        if names.is_file():
            keys |= {unescape(key.group(1)) for key in re.finditer(r'^\t\["((?:[^"\\]|\\.)*)"\] = ', names.read_text(encoding="utf-8"), re.M)}
        out = [json.dumps(text, ensure_ascii=False) for text in sorted(every)
               if CODE.sub("", text).strip() not in keys and re.search("[A-Za-z]{2}", text)]
        target = env.ZH / "nonkeys.txt"
        target.write_text("\n".join(out) + "\n", encoding="utf-8")
        print(f"{len(out)} texts that are no key of the tables -> {target}; selftest/composeprobe.lua shows what translate() makes of them")
    # LaunchZh.lua looks a text up without the colour codes and without the whitespace around it.
    # A text with line breaks never reaches it whole: PoB's tooltips split one before drawing
    # (TooltipClass:AddLine), so every line of it is a key on its own; and a line with codes inside
    # it is looked up piece by piece, the pieces between the codes.
    known = {text.strip() for text in every}
    for literal in every:
        for line in literal.split("\n"):
            known.add(CODE.sub("", line).strip())
            for piece in CODE.split(line):
                known.add(piece.strip())
                # recolour() looks up the words that follow a code: the start of the piece, as
                # far as it is letters and spaces, cut shorter word by word.
                words = piece.strip().split()
                while words and re.fullmatch(r"[A-Za-z']+", words[0]):
                    known.add(" ".join(words))
                    words.pop()

    # zh.lua may also hold a text PoB puts a name or a number into, with a "%s" or a "%d" where it
    # goes ("Are you sure you want to delete '%s?'"); LaunchZh.lua matches whole texts against those keys.
    PLACE = re.compile(r"%[ds]")
    NUMBER = r"[-+]?\d[\d,]*(?:\.\d+)?%?"  # what LaunchZh.lua lets a %d stand for
    VALUE = re.compile(r"\{[^{}]*\}")  # what a column of the calcs tab fills a number into: "{0:output:FireResist}"
    forms = sorted(key for key in dictionary if PLACE.search(key))

    def form_pattern(key):
        """A key with its %d as a number and its %s as anything, anchored like the pattern LaunchZh.lua matches."""
        out, pos = [], 0
        for held in PLACE.finditer(key):
            out += [re.escape(key[pos:held.start()]), NUMBER if held.group() == "%d" else ".*?"]
            pos = held.end()
        out.append(re.escape(key[pos:]))
        return re.compile("".join(out))

    form_regex = [form_pattern(key) for key in forms]
    formats = [literal for literal, (_, _, use) in texts.items() if use == "format"]
    LABEL_VALUE = re.compile(r"([^\d%X]+): [\d.,%X+\- ]*")  # a shape like "Life: 0"
    NUMBER_LABEL = re.compile(rf"({NUMBER}) ([^\d%X]+)")  # a shape like "0 Spirit": a quantity

    def filled(key):
        """A key as it reads once its %d stands for a number and its %s for a name."""
        return PLACE.sub(lambda held: "0" if held.group() == "%d" else "X", key)

    filled_keys = {filled(key) for key in dictionary} | {filled(key) for key in game_names}  # LaunchZh.lua finds both

    def format_pieces(literal):
        """The pieces between the colour codes of a format string, without the whitespace around them."""
        return [piece.strip() for piece in CODE.split(literal) if piece.strip()]

    def neutral(piece):
        """A piece of a format string that is only numbers, operators and units ("x %.2f", "= %d%%",
        "%.2fs", "min( (1 / %.2f)", "%s%d"): nothing to translate once the numbers are in."""
        filled = shape(piece).replace("X", "").replace("min(", "(").replace("max(", "(").replace("sqrt(", "(")  # X: a name, looked up on its own at run time
        filled = re.sub(r"(?<=\d) to (?=[\d(])", " ", filled)  # the "to" of a range ("+ 5 to 10")
        filled = re.sub(r"(?<![A-Za-z])[A-Za-z](?![A-Za-z])", "", filled)  # a lone letter: the "x" of a multiplier, the units s and m, a symbol of a formula ("R")
        return not re.search(r"[A-Za-z]", filled)

    def bared(text):
        """A piece of a format string, and behind it the reason a breakdown line puts in brackets as
        LaunchZh.lua finds it: without the brackets; keeping a closing one as that of an inner bracket,
        where PoB leaves the outer one unclosed ("(total time of the recoup (survival time + 4 seconds)");
        or without the opening one alone, where PoB forgets the closing one ("^8(overridden from the
        Configuration tab")."""
        out = [text]
        if text.startswith("("):
            if not text.endswith(")"):
                if ")" not in text:
                    out.append(text[1:])
            else:
                out.append(text[1:-1])
                inner = text[1:-1]
                if ")" in inner or inner.count("(") > inner.count(")"):  # the bracket PoB closed on an inner one
                    out.append(text[1:])
        return out

    def bare(text):
        """Such a piece for zh.lua: the reason without the brackets PoB put around it."""
        if text.startswith("(") and text.endswith(")"):
            return text[1:-1]
        if text.startswith("(") and ")" not in text:
            return text[1:]
        return text

    def piece_covered(piece):
        """A piece of a format string that zh.lua holds as it is, or that a key with a placeholder
        fits once Lua's %.2f and %g stand for the numbers they put in; or that is a label zh.lua
        holds with a number behind it ("Life: %d"), or a number in front of a name it holds ("30
        Spirit"), which LaunchZh.lua joins at run time; or that zh.lua holds finished, with what PoB
        fills into it ("Energy Shield%s" is "Energy Shield", "of damage taken from a%s hit" is "of
        damage taken from an Average hit"). A colour code PoB passes as an argument ("%sDPS") stands
        between two pieces at run time, so what follows it is judged on its own."""
        for bare in bared(piece):
            for candidate in (bare, re.sub(r"^(?:\^x)?%s\s*", "", bare)):
                if lookup(candidate) or any(regex.fullmatch(shape(candidate)) for regex in form_regex):
                    return True
                shaped = re.sub(r"X%", "0%", shape(key_spelling(candidate))).replace("X", "")
                label = LABEL_VALUE.fullmatch(shaped)
                if label and lookup(label.group(1) + ":"):
                    return True
                quantity = NUMBER_LABEL.fullmatch(shaped)
                if quantity and lookup(quantity.group(2)):
                    return True
                # the piece as a frame a key has to fit: every stretch of words of the piece is in the key
                spelled = key_spelling(candidate)  # Lua's %.2f and %% as the key spells them
                frame = form_pattern(spelled)
                longest = max((part.strip() for part in PLACE.split(spelled)), key=len, default="")
                for filled_key in filled_keys:
                    if (len(longest) < 3 or longest in filled_key) and frame.fullmatch(filled_key):
                        return True
        return False

    piece_shapes = {shape(candidate) for literal in formats for piece in format_pieces(literal) for candidate in bared(piece)}
    # the frames of src/ with a %s or a %d: zh.lua may hold one finished, with what PoB fills into it
    frames = {key_spelling(candidate) for literal in formats for piece in format_pieces(literal) for candidate in bared(piece)}
    frames |= {CODE.sub("", literal).strip() for literal, (_, _, use) in texts.items() if use == "calc" and PLACE.search(literal)}
    finished = [form_pattern(frame) for frame in frames if PLACE.search(frame)]

    def plain_shapes(literal):
        """A frame as translate() matches it whole, the codes inside it dropped: the specs as what they
        stand for, a %s that stood for a colour code gone, a %s PoB lays a number into ("%s%%", "+%s") as
        that number ('" ^8(with a ^7%s%% ^8%s on the enemy)^7' is "(with a 0%  on the enemy)"); where
        the scanner cannot tell a colour code from a number, each %s both ways ("%s   %s Level from
        Corruption" is "Level from Corruption" and "0 Level from Corruption")."""
        shaped = shape(key_spelling(CODE.sub("", literal)))
        shaped = re.sub(r"X%", "0%", shaped)
        shaped = re.sub(r"(?<=[+\-/*=(])X", "0", shaped)  # the number PoB puts behind an operator ("+%s Level")
        out = {""}
        for char in shaped:
            out = {done + gone for done in out for gone in ("", "0")} if char == "X" else {done + char for done in out}
        return {text.strip() for text in out}

    whole_shapes = {a_shape for literal in formats for a_shape in plain_shapes(literal)}
    # the texts of src/ as they are drawn, for looking a part of a key up in them: without colour
    # codes and the %s/%d PoB fills in, and with the %% of its format strings as the % it stands for
    drawn = {PLACE.sub("", CODE.sub("", text)).replace("%%", "%") for text in every}
    corpus = "\n".join(every | drawn)
    known |= {text.strip() for text in drawn}  # "%s sec" is where sec goes
    # A name PoB words with a space before each capital (CalcBreakdownControl.lua's FormatModName:
    # "LowLife" is "Low Life") reaches the screen that way, in the notes of a modifier's tags. zh.lua
    # holds the spaced form, of these literals and of the skill types of Data/Global.lua, which the
    # code names without quotes (SkillType.Blessing).
    def spaced(text):
        return re.sub(r"([a-z])([0-9])", r"\1 \2", re.sub(r"([a-z0-9]:?)([A-Z])", r"\1 \2", text))

    HUMP = re.compile(r"[A-Z][a-z0-9]+(?:[A-Z][a-z0-9]+)+")
    known |= {spaced(text) for text in every if HUMP.fullmatch(text)}
    global_src = env.ROOT / "Data" / "Global.lua"
    if global_src.is_file():
        block = global_src.read_text(encoding="utf-8", errors="replace")
        block = block[block.index("SkillType = {"):]
        known |= {spaced(name) for name in re.findall(r"^\s*(\w+)\s*=\s*\d+,", block[:block.index("\n}")], re.M)}
    # The lines of a passive tree's nodes (src/TreeData/*/tree.lua) are worded from the game's own
    # descriptions at run time; zh.lua holds the few that data cannot word (the points a node grants,
    # a line the game breaks in two), so a key may be one of them.
    for path in sorted((env.ROOT / "TreeData").glob("*/tree.lua")):
        source = path.read_text(encoding="utf-8", errors="replace")
        for stats in re.finditer(r"\n\t{3}stats=\{\n", source):
            end = source.find("\n\t\t\t},", stats.end())  # the node's block ends three tabs further out
            known |= {unescape(line) for line in re.findall(r'"((?:[^"\\]|\\.)*)"', source[stats.end():end])}

    def lookup(text):
        text = CODE.sub("", text).strip()
        # LaunchZh.lua also finds a label zh.lua holds without its colon, and adds the wide one.
        return dictionary.get(text) or game_names.get(text) or (text.endswith(":") and (dictionary.get(text[:-1]) or game_names.get(text[:-1]))) or None

    def assembled(text):
        """The text cut into pieces that are each a text of src/, without the whitespace around them
        ("Anointing nothing will give you:" is "Anointing" and " nothing will give you: ")."""
        text = text.strip()
        cut = [True] + [False] * len(text)
        for end in range(1, len(text) + 1):
            cut[end] = any(cut[start] and text[start:end].strip() in known for start in range(end))
        return cut[-1]

    def known_key(key):
        """A key without a placeholder is a text of src/, a part of one, or put together from them;
        with one, every part of it is, or it is the frame of a piece of a format string, its %d
        standing for what %.2f or %g stand for there ("(base life of a level %d monster)"); or it is
        a piece of a format string with what PoB fills into it ("of damage taken from an Average
        hit")."""
        if any(regex.fullmatch(key) for regex in finished):
            return True
        if not PLACE.search(key):
            return key.strip() in known or key.strip() in corpus or assembled(key)
        if all(not part.strip() or part in corpus or assembled(part) for part in PLACE.split(key)):
            return True
        return any(form_pattern(key).fullmatch(a_shape) for a_shape in piece_shapes | whole_shapes)

    def covered(line):
        """One line of a text: a key of zh.lua, a text one of its keys with a placeholder fits, or
        the fragment of one ("Changing class to " of "Changing class to %s will reset your passive tree.")."""
        if lookup(line):
            return True
        plain = CODE.sub("", line).strip()
        if any(regex.fullmatch(plain) for regex in form_regex):
            return True
        # the format of a column of the calcs tab, with the numbers it fills in: "{0:output:FireResist}%
        # (+{0:output:FireResistOverCap}%)" is drawn as "75% (+20%)", which a key with two %d fits
        filled = VALUE.sub("0", plain)
        if filled != plain and any(regex.fullmatch(filled) for regex in form_regex):
            return True
        return any(plain and plain in part for key in forms for part in PLACE.split(key))

    def frame_covered(literal):
        """A frame string.format lays out: every piece between its colour codes is neutral or a key
        ("x %.2f ^8(more/less)" is "x %.2f" and "(more/less)"), or a key with placeholders fits the
        whole of it as translate() matches it, codes dropped ("^8(Raw ailment DPS is %sovercapped ^8by^7
        %d ^8:^7 %d%^8)"); a frame PoB joins with .. also when the literals it is made of are covered
        on their own ('"\t%d %s"..label.." ^7(%d remaining)"' is a number, a label and a reason). The
        numbers a column of the calcs tab fills into "{0:output:Str}" count as numbers; a frame with
        line breaks is drawn line by line, so each line has to be covered on its own; a %s PoB lays a
        colour code into ("%sWarning:^7 …") may stand for a code between two pieces."""
        if "\n" in literal:
            return all(frame_covered(line) for line in literal.split("\n") if line.strip())
        literal = VALUE.sub("0", literal)
        if lookup(re.sub(r"^(?:\^x)?%s", "", CODE.sub("", literal)).strip()):
            return True  # translate() looks the whole of it up with the codes inside dropped
        if any(regex.fullmatch(a_shape) for regex in form_regex for a_shape in plain_shapes(literal)):
            return True
        if PLACE.search(literal) and any(literal in key for key in forms):
            return True  # a text PoB builds in a variable and puts into one that is keyed whole
        pieces = format_pieces(literal)
        if all(neutral(piece) or piece_covered(piece) for piece in pieces):
            return True
        # a colour code PoB passes as an argument ("%sDPS") stands between two pieces at run time
        if "%s" in literal and all(neutral(piece) or piece_covered(piece) for piece in format_pieces(literal.replace("%s", "^7"))):
            return True
        return literal in JOINED and all(neutral(piece) or piece_covered(piece)
                                         for part in JOINED[literal] for piece in format_pieces(part))

    def translation(literal, use="other"):
        if use == "format":
            return frame_covered(literal) and literal
        hit = lookup(literal)
        if hit:
            return hit
        if use == "calc" and any(literal in key for key in dictionary):
            return literal  # what PoB joins into a text zh.lua holds whole ("Regeneration Recovers")
        # the pieces between colour codes, each a key on its own ("Strength ^7threshold jewels")
        pieces = [piece.strip() for piece in CODE.split(literal) if piece.strip()]
        if pieces and all(lookup(piece) for piece in pieces):
            return literal
        lines = [line for line in literal.split("\n") if line.strip()]
        return all(covered(line) for line in lines) and "\n".join(lines)

    translated = {literal: translation(literal, texts[literal][2]) for literal in texts if translation(literal, texts[literal][2])}
    shown_places = {literal: entry for literal, entry in texts.items() if entry[2] != "other"}
    missing = sorted(((entry[0], literal, entry) for literal, entry in shown_places.items() if literal not in translated), key=lambda item: (-item[0], item[1]))
    stale = sorted(key for key in dictionary if not known_key(key))
    with_codes = sorted(key for key in dictionary if CODE.search(key))

    target = env.ZH / "ui_strings.tsv"
    env.ZH.mkdir(parents=True, exist_ok=True)
    with open(target, "w", encoding="utf-8", newline="\n") as out:
        out.write("text\tuse\toccurrences\tfirst\tzh\n")
        for literal, (count, where, use) in sorted(texts.items(), key=lambda item: (item[1][2] == "other", -item[1][0], item[0])):
            out.write(f"{cell(literal)}\t{use}\t{count}\t{where}\t{cell(translated.get(literal, ''))}\n")

    print(f"src/Modules and src/Classes: {len(shown_places)} distinct texts in places that are shown (labels, titles, tooltips),")
    print(f"plus {len(texts) - len(shown_places)} other literals with a space that may or may not be. Review list: {target}")
    print(f"zh.lua: {len(dictionary)} entries; {len(translated)} of those texts translated, {len(missing)} of the shown ones not.")
    if with_codes:
        print("Keys that keep colour codes; drop them, the codes are put back automatically:")
        for key in with_codes:
            print("  " + shown(key))
    if stale:
        print("Keys that src/ does not contain (a typo, or upstream changed the text):")
        for key in stale:
            print("  " + shown(key))
    if args.file:
        # The keys as they go into zh.lua: without codes and the whitespace around them, a text
        # with line breaks one line at a time; a format string as the pieces of it that need a key.
        for _, literal, (_, where, use) in missing:
            if not any(where.startswith(prefix) for prefix in args.file):
                continue
            if use == "format":
                for piece in format_pieces(literal):
                    if not neutral(piece) and not piece_covered(piece):
                        print(f"{bare(key_spelling(piece))}   [{use} {where.rsplit(':', 1)[0]}]")
                continue
            for line in literal.split("\n"):
                line = CODE.sub("", line).strip()
                if line:
                    print(f"{line}   [{use} {where.rsplit(':', 1)[0]}]")
        return 1 if stale else 0
    if missing:
        print("Shown texts without a translation, most used first" + (":" if args.all else f" (first 15 of {len(missing)}; --all lists them all):"))
        for count, literal, (_, where, use) in missing if args.all else missing[:15]:
            print(f"  {count:>4}x {shown(literal)}   [{use} {where}]")
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())
