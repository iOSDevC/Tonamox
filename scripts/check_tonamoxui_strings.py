#!/usr/bin/env python3
"""Check that every TonamoxUI string literal is in its String Catalog with English and Spanish.

Run from the repository root (standard library only):

    python3 scripts/check_tonamoxui_strings.py            # report problems, exit 1 if any
    python3 scripts/check_tonamoxui_strings.py --missing  # print missing keys as JSON (catalog key -> "")
    python3 scripts/check_tonamoxui_strings.py --build-dir <scratch path or DerivedData folder>

Checks:
  1. With --build-dir: every key the compiler extracted from TonamoxUI (`*.stringsdata`, written by `swift build`
     and `xcodebuild`) is in the catalog, exactly, so `%@` and `%.1f` keys are told apart. A file edited after the
     build is reported as a warning.
     Without it, every `String(localized: "...", bundle: .module)`, `Text("...", bundle: .module)` and
     `LocalizedStringResource("...", bundle: ...)` literal has a catalog key. `\\(...)` interpolations match any
     format specifier (`%@`, `%lld`, `%1$@`...), and a literal `%` matches `%%` when the literal interpolates.
  2. Every catalog key has a translated `es` value (or `es` plural variations), and the same number of format
     specifiers as its key. English is the catalog's source language, so the key is the English text.
  3. No SwiftUI initializer (`Text`, `Button`, `Label`, `Toggle`, `Section`, ...) or `String(localized:)` takes a
     literal without `bundle: .module`: inside a package that literal is looked up in the app's bundle and shows
     English.

Keys looked up at run time (quant hints, `CoreText.evidence`) are not literals; the script does not flag catalog
keys that no literal uses.
"""

import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = ROOT / "Sources" / "TonamoxUI"
CATALOG = SOURCES / "Localizable.xcstrings"
HOLE = "\x00"

SPECIFIER = re.compile(r"%(?:\d+\$)?[-+#0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j)?[@dDiuUxXoOfFeEgGcCsSp]")
LOCALIZED_CALL = re.compile(r"\b(String\(localized:|LocalizedStringResource\(|Text\()\s*\"")
VIEW_CALL = re.compile(
    r"\b(Text|Button|Label|Toggle|Section|LabeledContent|Picker|ProgressView|DisclosureGroup|Link|Menu|"
    r"navigationTitle|String\(localized:)\(?\s*\""
)


def read_literal(text, start):
    """Parse the Swift string literal whose opening quote is at `start`.

    Returns (key, has_interpolation, end) with interpolations replaced by HOLE, or None for a multi-line literal.
    """
    if text.startswith('"""', start):
        return None
    i = start + 1
    out = []
    interpolated = False
    escapes = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", '"': '"', "'": "'", "\\": "\\"}
    while i < len(text):
        ch = text[i]
        if ch == '"':
            return "".join(out), interpolated, i + 1
        if ch == "\\":
            nxt = text[i + 1]
            if nxt == "(":
                i = skip_parens(text, i + 1)
                out.append(HOLE)
                interpolated = True
                continue
            if nxt == "u" and text[i + 2] == "{":
                close = text.index("}", i)
                out.append(chr(int(text[i + 3:close], 16)))
                i = close + 1
                continue
            out.append(escapes.get(nxt, nxt))
            i += 2
            continue
        out.append(ch)
        i += 1
    raise ValueError("unterminated string literal")


def skip_parens(text, open_index):
    """Index just past the `)` that closes the `(` at `open_index`, skipping nested string literals."""
    depth = 0
    i = open_index
    while i < len(text):
        ch = text[i]
        if ch == '"':
            parsed = read_literal(text, i)
            i = parsed[2] if parsed else text.index('"""', i + 3) + 3
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise ValueError("unbalanced parentheses")


def normalize_key(key):
    """A catalog key with every format specifier as HOLE and `%%` as `%`."""
    return SPECIFIER.sub(HOLE, key.replace("%%", "\x01")).replace("\x01", "%")


def normalize_literal(literal, interpolated):
    # An interpolated literal stores a literal `%` as `%%`; a plain one is the key itself (a `String(format:)` template).
    return literal if interpolated else normalize_key(literal)


def literals(path):
    """(line, normalized key, display text) for every localized literal in a Swift file."""
    text = path.read_text(encoding="utf-8")
    found = []
    for match in LOCALIZED_CALL.finditer(text):
        quote = match.end() - 1
        parsed = read_literal(text, quote)
        if parsed is None:
            continue
        literal, interpolated, end = parsed
        if match.group(1) == "Text(":
            call_end = skip_parens(text, match.start() + len("Text"))
            if "bundle:" not in text[end:call_end]:
                continue  # reported by unbundled()
        line = text.count("\n", 0, match.start()) + 1
        found.append((line, normalize_literal(literal, interpolated), literal.replace(HOLE, "\\(…)")))
    return found


def unbundled(path):
    """(line, call) for literal-taking calls without `bundle: .module`."""
    text = path.read_text(encoding="utf-8")
    problems = []
    for match in VIEW_CALL.finditer(text):
        name = match.group(1)
        if name == "String(localized:":
            open_index = match.start() + len("String")
        else:
            open_index = text.index("(", match.start())
        try:
            close = skip_parens(text, open_index)
        except ValueError:
            continue
        parsed = read_literal(text, match.end() - 1)
        if parsed and not any(ch.isalpha() for ch in parsed[0].replace(HOLE, "")):
            continue  # only numbers, symbols or interpolations: nothing to translate
        if "bundle:" not in text[open_index:close]:
            line = text.count("\n", 0, match.start()) + 1
            problems.append((line, text[match.start():min(close, match.start() + 80)].replace("\n", " ")))
    return problems


def spanish(entry):
    """The `es` values of a catalog entry: one string, every plural variation, or [] when untranslated."""
    es = entry.get("localizations", {}).get("es", {})
    unit = es.get("stringUnit")
    if unit:
        return [unit["value"]] if unit.get("state") == "translated" and unit.get("value") else []
    variations = es.get("variations", {}).get("plural", {})
    values = [v["stringUnit"]["value"] for v in variations.values() if v.get("stringUnit", {}).get("value")]
    return values


def compiled_keys(build_dir):
    """(source path, line, key) from the newest TonamoxUI `*.stringsdata` per source file under `build_dir`."""
    newest = {}
    for data in pathlib.Path(build_dir).rglob("*.stringsdata"):
        if "TonamoxUI" not in str(data.parent):
            continue
        content = json.loads(data.read_text(encoding="utf-8"))
        source = pathlib.Path(content["source"])
        if source in newest and newest[source][0].stat().st_mtime >= data.stat().st_mtime:
            continue
        newest[source] = (data, content)
    for source, (data, content) in sorted(newest.items()):
        # The build rewrites a .stringsdata only when its keys change; the object file shows the last compile.
        built = max([data.stat().st_mtime] + [o.stat().st_mtime for o in data.parent.glob(data.stem + ".o")])
        stale = source.exists() and source.stat().st_mtime > built
        for entry in content.get("tables", {}).get("Localizable", []):
            yield source, entry["location"]["startingLine"], entry["key"], stale


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--missing", action="store_true", help="print literals missing from the catalog as JSON")
    parser.add_argument("--build-dir", help="a swift build scratch path or DerivedData folder that built TonamoxUI")
    args = parser.parse_args()

    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    strings = catalog["strings"]
    by_normal = {normalize_key(key): key for key in strings}

    problems = []
    missing = {}
    if args.build_dir:
        stale_files = set()
        seen_sources = set()
        for source, line, key, stale in compiled_keys(args.build_dir):
            seen_sources.add(source)
            if stale:
                stale_files.add(source)
            if key not in strings:
                rel = source.relative_to(ROOT) if source.is_relative_to(ROOT) else source
                problems.append(f"{rel}:{line}: not in the catalog: \"{key}\"")
                missing[key] = ""
        for source in sorted(stale_files):
            # Not counted: the build skips a file touched without a change, so its outputs stay older.
            print(f"warning: {source}: newer than its last compile; rebuild if it changed")
        if not seen_sources:
            problems.append(f"{args.build_dir}: no TonamoxUI *.stringsdata found")
    for path in sorted(SOURCES.rglob("*.swift")):
        rel = path.relative_to(ROOT)
        if not args.build_dir:
            for line, normal, shown in literals(path):
                if normal not in by_normal:
                    problems.append(f"{rel}:{line}: not in the catalog: \"{shown}\"")
                    missing[shown] = ""
        for line, call in unbundled(path):
            problems.append(f"{rel}:{line}: literal without `bundle: .module`: {call}")

    for key, entry in sorted(strings.items()):
        if entry.get("shouldTranslate") is False:
            continue
        values = spanish(entry)
        if not values:
            problems.append(f"{CATALOG.relative_to(ROOT)}: no Spanish (es) value: \"{key}\"")
            continue
        expected = len(SPECIFIER.findall(key.replace("%%", "")))
        if entry.get("localizations", {}).get("es", {}).get("stringUnit"):
            for value in values:
                if len(SPECIFIER.findall(value.replace("%%", ""))) != expected:
                    problems.append(f"{CATALOG.relative_to(ROOT)}: es value has a different number of format "
                                    f"specifiers: \"{key}\" -> \"{value}\"")

    if args.missing:
        print(json.dumps(missing, ensure_ascii=False, indent=2))
    for problem in problems:
        print(problem)
    print(f"{len(problems)} problem(s); {len(strings)} catalog keys checked.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
