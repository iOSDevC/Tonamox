#!/usr/bin/env python3
"""Create, check and keep current the translations of the public documentation. Standard library only.

English is the source: docs/**.md, README.md and docs/_data/i18n/en.json. A translation of docs/guide/x.md lives in
docs/<lang>/guide/x.md, one of README.md in README.<lang>.md, and the strings of the layouts in
docs/_data/i18n/<lang>.json. The pages come from scripts/docs-i18n/pages.json, never from listing docs/.

    python3 scripts/docs_i18n.py scaffold ko guide/installation   # new file, with the English text to replace
    python3 scripts/docs_i18n.py check [--lang ko] [--page guide/installation] [--committed]
    python3 scripts/docs_i18n.py status --write                   # docs/_data/i18n_status.json, read by the layouts
    python3 scripts/docs_i18n.py diff ko guide/installation       # what changed in English since the translation
    python3 scripts/docs_i18n.py sync ko guide/installation       # copy the code blocks that changed
    python3 scripts/docs_i18n.py accept ko guide/installation     # the translation matches today's English

A page is its path without docs/ and .md: index (landing), guide/index, guide/installation, README. `strings` names
the JSON file of a language in scaffold, diff and accept.

check exits 1 on an error: a structure that differs from the English, a missing page of an active tier, or a status
file that is out of date. Stale pages, missing strings and warnings are reported and do not fail. --committed, to run
before publishing, also fails when a stored source_rev is not the English file in HEAD.
Rules for translators: scripts/docs-i18n/TRANSLATING.md.
"""
from __future__ import annotations

import argparse
import calendar
import datetime
import difflib
import hashlib
import json
import os
import re
import subprocess
import sys
import unicodedata
from collections import Counter
from pathlib import Path
from typing import NamedTuple

FENCE = re.compile(r"\s*(`{3,}|~{3,})")
HEADING = re.compile(r"(#{1,6}) +(.*?)\s*$")
ATTRIBUTES = re.compile(r"\s*\{:\s*(.*?)\s*\}\s*$")
ID_ATTRIBUTE = re.compile(r'\s*id="([^"]+)"')
ANCHOR = re.compile(r'<a id="([^"]+)"></a>\s*$')
ITEM = re.compile(r"(\s*)([-*+]|\d+[.)])\s+(.*)$")
RULE = re.compile(r"\s*(-{3,}|\*{3,}|_{3,})\s*$")
SETEXT = re.compile(r"\s*(=+|-+)\s*$")
HTML_LINE = re.compile(r"\s*</?[A-Za-z][\w-]*(\s[^>]*)?/?>")
BADGES = re.compile(r"\s*(\[?!\[[^\]]*\]\([^)]*\)(\]\([^)]*\))?\s*)+$")
TAG = re.compile(r"</?[A-Za-z][^<>]*>")
CODE_SPAN = re.compile(r"(?<!`)(`+)(?!`)(.+?)(?<!`)\1(?!`)")
TARGET = r"\(((?:\{\{.*?\}\}|[^)\s])*)\)"
IMAGE = re.compile(r"!\[[^\]]*\]" + TARGET)
LINK = re.compile(r"\]" + TARGET)
AUTOLINK = re.compile(r"<(https?://[^>\s]+)>")
SITE_TARGET = re.compile(r"\{\{ '([^']*)' \| relative_url \}\}(?:#(.*))?$")
LIQUID = re.compile(r"\{\{.*?\}\}|\{%.*?%\}", re.S)
LIQUID_MARK = re.compile(r"\{\{|\{%")
STAMP_COMMENT = re.compile(r"<!-- source_rev: (\S*) source_hash: (\S*) source_date: (\S*) -->$")
NUMBER = re.compile(r"\d+(?:[.,]\d+)*")
HAN = r"[\u3400-\u4dbf\u4e00-\u9fff]"
FULL_WIDTH = r"[\u3000-\u303f\uff01-\uff60\u2018-\u201d\u2026]"
HAN_BREAK_EDGE = re.compile(HAN + "|" + FULL_WIDTH)
INVISIBLE = re.compile("[\u00ad\u200b-\u200d\u202a-\u202e\u2060\u2066-\u2069\ufeff\ufffd]")

NUMBER_WORDS = {
    "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8",
    "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "first": "1", "second": "2", "third": "3", "once": "1",
}
MONTHS = {name: str(number) for number, name in enumerate(calendar.month_name) if name}
# YAML reads these as something other than text.
NOT_TEXT = re.compile(r"(true|false|yes|no|on|off|null|~|[-+]?[\d.][\d_.,:+-]*)$", re.I)
# Wording that TRANSLATING.md rules out. Warnings: a quotation can be legitimate.
STYLE = {
    "es": [("tone", re.compile(r"\b(usted(es)?|vosotr[oa]s)\b", re.I), "use «tú» or an impersonal form")],
    "ko": [("tone", re.compile(r"당신|세요"), "use 하십시오 for instructions, and no 당신")],
    "zh-Hans": [
        ("tone", re.compile("您"), "use 你 or no pronoun, never 您"),
        ("han-space", re.compile(HAN + r" +[A-Za-z0-9`]|[A-Za-z0-9`%] +" + HAN), "no space between Han and Latin"),
        ("han-punctuation", re.compile(HAN + r"(?:[,;:?!(]|\.(?:\s|$))"), "use full-width punctuation in Chinese"),
    ],
}

SITE_FIELDS = ("layout", "title", "description", "permalink")
STAMP_FIELDS = ("source_rev", "source_hash", "source_date")
STRING_TAGS = {"em", "code", "br", "strong"}
LANDING = "docs/index.md"
STRINGS = "strings"
# Only in the JSON file of a language that no native speaker has reviewed. Without it, no page shows the line.
REVIEW_NOTICE = "notice.not_reviewed"
REVIEW_TEXT = "Machine translation, not reviewed by a native speaker."
README_CLOSING = "The full README is in English: [README.md](README.md)."


class Problem(Exception):
    """A message for the person who ran the command."""


class Finding(NamedTuple):
    level: str  # error, stale, missing, warning
    rule: str
    path: str
    line: int
    message: str

    def __str__(self):
        place = f"{self.path}:{self.line}" if self.line else self.path
        return f"{self.level:8}{self.rule:16}{place}  {self.message}"


class Unit(NamedTuple):
    """One block of Markdown. `key` is what a translation must keep, `text` its prose joined in one line."""

    kind: str
    key: object
    text: str
    lines: list
    start: int
    explicit_id: bool = False


# MARK: Text


def blob_id(data: bytes) -> str:
    """The id git gives to a file with this content, committed or not."""
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def string_id(text: str) -> str:
    return hashlib.sha1(text.encode()).hexdigest()[:8]


def github_id(raw: str, seen: Counter) -> str:
    slug = re.sub(r"[ \t]", "-", re.sub(r"[^\w\- \t]", "", raw.lower()))
    seen[slug] += 1
    return slug if seen[slug] == 1 else f"{slug}-{seen[slug] - 1}"


def split_front_matter(text: str) -> tuple:
    """Returns (fields with their raw YAML value, body, number of lines before the body)."""
    match = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not match:
        raise Problem("no front matter")
    fields = {}
    for line in match.group(1).split("\n"):
        name, colon, value = line.partition(":")
        if not colon:
            raise Problem(f"front matter line without a colon: {line!r}")
        fields[name.strip()] = value.strip()
    return fields, text[match.end():], match.group(0).count("\n")


def scalar(raw: str):
    """The text of a YAML scalar, or None when Jekyll could not read it as one."""
    if raw.startswith('"'):
        try:
            return json.loads(raw)
        except ValueError:
            return None
    if raw[:1] in tuple("[]{}&*!|>'%@`#,?") or raw.startswith("- ") or ": " in raw or " #" in raw or raw.endswith(":"):
        return None
    return raw


def stamp_comment(stamp: dict) -> str:
    return "<!-- " + " ".join(f"{name}: {stamp.get(name, '')}" for name in STAMP_FIELDS) + " -->"


def parse(body: str, readme: bool = False, ids=None) -> list:
    """Splits Markdown in blocks. `ids` overrides the generated heading ids, in order."""
    units, seen = [], Counter()
    given = iter(ids) if ids is not None else None
    lines = body.split("\n")
    fence = None  # (marker, start)
    opened = None  # paragraph or item that the next line can continue: [kind, key, texts, start]
    anchor = None

    def close(end):
        nonlocal opened
        if opened:
            kind, key, texts, start = opened
            units.append(Unit(kind, key, " ".join(texts), lines[start:end], start))
            opened = None

    for number, line in enumerate(lines):
        quote = re.match(r"\s*(?:>\s?)+", line)
        inner = line[quote.end():] if quote else line
        mark = FENCE.match(inner)
        if fence:
            if mark and mark.group(1).startswith(fence[0]) and not inner.strip().strip(fence[0][0]):
                block = lines[fence[1]:number + 1]
                units.append(Unit("code", "\n".join(block), "", block, fence[1]))
                fence = None
            continue
        if mark:
            close(number)
            fence = (mark.group(1), number)
            continue
        if not inner.strip():
            close(number)
            continue
        attributes = ATTRIBUTES.match(inner)
        if attributes:
            close(number)
            explicit = ID_ATTRIBUTE.search(attributes.group(1))
            if explicit and units and units[-1].kind == "heading" and units[-1].start == number - 1:
                units[-1] = units[-1]._replace(key=(units[-1].key[0], explicit.group(1)), explicit_id=True)
            rest = ID_ATTRIBUTE.sub("", attributes.group(1)).strip()
            if rest:
                units.append(Unit("attributes", rest, "", [line], number))
            continue
        if readme and ANCHOR.match(inner):
            close(number)
            anchor = ANCHOR.match(inner).group(1)
            continue
        heading = None if quote else HEADING.match(inner)
        if heading:
            close(number)
            own = github_id(heading.group(2), seen)
            own = next(given) if given else own
            key = (len(heading.group(1)), anchor or own)
            units.append(Unit("heading", key, heading.group(2), [line], number, bool(anchor)))
            anchor = None
            continue
        under_text = opened and opened[0] == "paragraph" and SETEXT.match(inner)
        if RULE.match(inner) or under_text:
            kind = "setext" if under_text else "rule"
            close(number)
            units.append(Unit(kind, None, "", [line], number))
            continue
        if inner.lstrip().startswith("|"):
            close(number)
            columns = len(re.findall(r"(?<!\\)\|", CODE_SPAN.sub("", inner))) - 1
            units.append(Unit("row", columns, inner.strip(), [line], number))
            continue
        item = ITEM.match(inner)
        if item:
            close(number)
            opened = ["item", (len(item.group(1)), item.group(2)[0].isdigit(), bool(quote)), [item.group(3)], number]
            continue
        if opened and opened[1] is True and not quote:
            close(number)
        if opened:
            opened[2].append(inner.strip())
            continue
        if readme and BADGES.match(inner):
            units.append(Unit("badges", line, "", [line], number))
        elif HTML_LINE.match(inner):
            tags = re.sub(r'\b(alt|title)="[^"]*"', "", " ".join(TAG.findall(inner)))
            units.append(Unit("html", line if readme else tags, inner.strip(), [line], number))
        else:
            opened = ["paragraph", bool(quote), [inner.strip()], number]
    close(len(lines))
    if fence:
        raise Problem(f"code block opened at line {fence[1] + 1} of the text and never closed")
    return units


def mask_code(text: str) -> str:
    return CODE_SPAN.sub(lambda m: m.group(1) + "x" * len(m.group(2)) + m.group(1), text)


def code_spans(units) -> Counter:
    return Counter(m.group(2).strip() for unit in units for m in CODE_SPAN.finditer(unit.text))


def image_targets(units) -> list:
    found = []
    for unit in units:
        source = unit.lines[0] if unit.kind == "badges" else unit.text
        found += re.findall(r'<img [^>]*src="([^"]+)"', source) + IMAGE.findall(mask_code(source))
    return found


def link_targets(units) -> Counter:
    found = Counter()
    for unit in units:
        source = unit.lines[0] if unit.kind == "badges" else unit.text
        text = IMAGE.sub("", mask_code(source))
        found.update(LINK.findall(text) + AUTOLINK.findall(text) + re.findall(r'<a [^>]*href="([^"]+)"', text))
    return found


def visible_text(unit) -> str:
    """Prose without code, link targets, tags and emphasis marks."""
    text = LINK.sub("]", IMAGE.sub("", CODE_SPAN.sub("`", unit.text)))
    return re.sub(r"[*\[\]]", "", TAG.sub(" ", AUTOLINK.sub(" ", text)))


def is_prose(text: str) -> bool:
    """Enough words to tell a sentence from a name or a unit, which can be equal in two languages."""
    return len(re.findall(r"\b[a-z]{2,}\b", text)) >= 4


def is_punctuation(char: str) -> bool:
    return char in "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~" or unicodedata.category(char).startswith("P")


def unclosed_emphasis(text: str) -> list:
    """Asterisks that GitHub would print: CommonMark's flanking rules, which need a space or punctuation on the other
    side of a mark that touches punctuation."""
    text = LINK.sub(lambda m: "](" + "x" * len(m.group(1)) + ")", mask_code(text)).replace("\\*", "xx")
    openers, left = [], []
    for run in re.finditer(r"\*+", text):
        before = text[run.start() - 1] if run.start() else " "
        after = text[run.end()] if run.end() < len(text) else " "
        left_flanking = not after.isspace() and (
            not is_punctuation(after) or before.isspace() or is_punctuation(before))
        right_flanking = not before.isspace() and (
            not is_punctuation(before) or after.isspace() or is_punctuation(after))
        count = len(run.group())
        while right_flanking and count and openers:
            used = min(2, count, openers[-1][0])
            count -= used
            openers[-1][0] -= used
            if not openers[-1][0]:
                openers.pop()
        if count and left_flanking:
            openers.append([count, run.start()])
        elif count and (count > 1 or right_flanking):
            left.append(run.start())
    return [text[max(0, at - 12):at + 14] for at in sorted(left + [at for _, at in openers])]


# MARK: Documents


class Document:
    """A page, English or translated, reduced to what is compared."""

    def __init__(self, text: str, readme: bool = False, ids=None):
        self.readme = readme
        self.text = text
        if readme:
            self.fields, self.body, self.offset = {}, text, 0
        else:
            self.fields, self.body, self.offset = split_front_matter(text)
        self.units = parse(self.body, readme, ids)

    @property
    def title(self):
        return scalar(self.fields.get("title", ""))

    @property
    def description(self):
        return scalar(self.fields.get("description", ""))

    @property
    def digest(self) -> str:
        """Decides whether a translation is stale. Fields such as nav_order do not count."""
        parts = [self.title or "", self.description or "", self.body]
        return hashlib.sha256("\0".join(parts).encode()).hexdigest()[:16]

    def line(self, unit) -> int:
        return self.offset + unit.start + 1

    def ids(self) -> set:
        return {unit.key[1] for unit in self.units if unit.kind == "heading"}

    def sections(self) -> dict:
        """Heading id (or "" before the first heading) -> units, the heading included."""
        found, current = {"": []}, ""
        for unit in self.units:
            if unit.kind == "heading":
                current = unit.key[1]
            found.setdefault(current, []).append(unit)
        return found

    def section_lines(self) -> dict:
        lines = self.body.split("\n")
        starts = [("", 0)] + [(u.key[1], u.start) for u in self.units if u.kind == "heading"]
        ends = [start for _, start in starts[1:]] + [len(lines)]
        return {name: lines[start:end] for (name, start), end in zip(starts, ends)}


def readme_subset(text: str, page: dict, languages) -> Document:
    """The translated part of README.md: the introduction and the sections that pages.json names."""
    language_line = re.compile(r"\]\(README\.(" + "|".join(map(re.escape, languages)) + r")\.md\)")
    lines, kept = text.split("\n"), []
    for number, line in enumerate(lines):
        dropped = language_line.search(line) or (
            number and language_line.search(lines[number - 1]) and not line.strip())
        if not dropped:
            kept.append(line)
    headings = [unit for unit in parse("\n".join(kept), readme=True) if unit.kind == "heading"]
    tops = [unit for unit in headings if unit.key[0] == 2]
    bounds = {unit.text: (unit.start, following.start if following else len(kept))
              for unit, following in zip(tops, tops[1:] + [None])}
    wanted = [page["intro_until"]] + page["sections"]
    absent = [name for name in wanted if name not in bounds]
    if absent:
        raise Problem(f"README.md has no section {', '.join(absent)}: update scripts/docs-i18n/pages.json")
    ranges = [(0, bounds[page["intro_until"]][0])] + [bounds[name] for name in page["sections"]]
    parts = [re.sub(r"\s*\n---\s*$", "", "\n".join(kept[start:end]).rstrip()) for start, end in ranges]
    ids = [unit.key[1] for start, end in ranges for unit in headings if start <= unit.start < end]
    return Document("\n\n---\n\n".join(parts) + "\n", readme=True, ids=ids)


class Git:
    """Reads objects only: other people can be working in the same checkout."""

    def __init__(self, root: Path):
        self.root = root

    def run(self, *arguments):
        environment = dict(os.environ, GIT_OPTIONAL_LOCKS="0")
        try:
            result = subprocess.run(["git", "-C", str(self.root), *arguments], capture_output=True, env=environment)
        except OSError:
            return None
        return result.stdout if result.returncode == 0 else None

    def head_blob(self, path: str):
        found = self.run("rev-parse", "--verify", "--quiet", f"HEAD:{path}")
        return found.decode().strip() if found else None

    def read(self, blob: str):
        return self.run("cat-file", "blob", blob) if re.fullmatch(r"[0-9a-f]{40}", blob or "") else None


class Project:
    def __init__(self, root: Path, git=None, today=None):
        self.root = Path(root)
        self.git = git or Git(self.root)
        self.today = today or datetime.date.today().isoformat()
        self.config = json.loads(self.read("scripts/docs-i18n/pages.json"))
        self.languages = self.config["languages"]
        self.pages = {self.page_id(page["source"]): page for page in self.config["pages"]}
        self.site = self.config["site"].rstrip("/")

    # MARK: Files

    def read(self, path: str) -> str:
        with open(self.root / path, encoding="utf-8", newline="") as file:
            return file.read()

    def write(self, path: str, text: str):
        (self.root / path).parent.mkdir(parents=True, exist_ok=True)
        with open(self.root / path, "w", encoding="utf-8", newline="") as file:
            file.write(text)

    def exists(self, path: str) -> bool:
        return (self.root / path).is_file()

    @staticmethod
    def page_id(source: str) -> str:
        return re.sub(r"^docs/|\.md$", "", source)

    @staticmethod
    def target(source: str, lang: str) -> str:
        return f"README.{lang}.md" if source == "README.md" else source.replace("docs/", f"docs/{lang}/", 1)

    @staticmethod
    def strings_path(lang: str) -> str:
        return f"docs/_data/i18n/{lang}.json"

    def strings(self, lang: str) -> dict:
        path = self.strings_path(lang)
        if not self.exists(path):
            return {}
        try:
            return json.loads(self.read(path))
        except ValueError as error:
            raise Problem(f"{path} is not valid JSON: {error}")

    def page(self, name: str) -> dict:
        name = re.sub(r"^docs/|\.md$", "", name)
        if name not in self.pages:
            raise Problem(f"{name} is not a page of scripts/docs-i18n/pages.json: {', '.join(self.pages)}")
        return self.pages[name]

    def is_active(self, page: dict) -> bool:
        return page["tier"] in self.config["active_tiers"]

    def source_document(self, page: dict, text=None) -> Document:
        text = self.read(page["source"]) if text is None else text
        return readme_subset(text, page, self.languages) if "sections" in page else Document(text)

    def source_blob(self, page: dict) -> str:
        return blob_id((self.root / page["source"]).read_bytes())

    def stamp(self, page: dict, source: Document) -> dict:
        return dict(zip(STAMP_FIELDS, (self.source_blob(page), source.digest, self.today)))

    # MARK: Lines that every translated README carries

    def language_line(self) -> str:
        languages = json.loads(self.read("docs/_data/i18n/languages.json"))
        names = {language["code"]: language["name"] for language in languages}
        return " · ".join(f"[{name}](README{'' if code == 'en' else '.' + code}.md)" for code, name in names.items())

    def review_notice(self, lang: str) -> str:
        return flatten(self.strings(lang)).get(REVIEW_NOTICE, "")

    def readme_head(self, lang: str, stamp: dict) -> str:
        parts = [stamp_comment(stamp), self.language_line()]
        notice = self.review_notice(lang)
        return "\n\n".join(parts + ([f"> {notice}"] if notice else [])) + "\n\n"

    def split_readme(self, text: str, lang: str) -> tuple:
        """Returns (stored values, translated part, its first line, closing line, findings on the lines around it)."""
        findings, path = [], self.target("README.md", lang)
        lines = text.split("\n")
        match = STAMP_COMMENT.match(lines[0])
        stamp = dict(zip(STAMP_FIELDS, match.groups())) if match else {}
        if not match:
            findings.append(Finding("error", "front-matter", path, 1, "line 1 is not the source_rev comment"))
        start = 1 if match else 0
        notice = self.review_notice(lang)
        for rule, wanted, mark in (("languages", self.language_line(), "[English]("),
                                   ("notice", f"> {notice}" if notice else "", ">")):
            while start < len(lines) and not lines[start].strip():
                start += 1
            found = lines[start] if start < len(lines) and lines[start].startswith(mark) else ""
            if found != wanted:
                findings.append(Finding("error", rule, path, start + 1, f"run `sync {lang} README`: this line must be "
                                        + (wanted or "removed")))
            start += 1 if found else 0
        while start < len(lines) and not lines[start].strip():
            start += 1
        body = "\n".join(lines[start:]).rstrip()
        head, _, closing = body.rpartition("\n---\n")
        if "](README.md)" in closing and "\n" not in closing.strip():
            body = head.rstrip()
        else:
            closing = ""
            findings.append(Finding("error", "closing", path, len(lines), "after the last section, a rule and one line "
                                    "must say that the full README is in English, with a link to README.md"))
        return stamp, body + "\n", start, closing.strip(), findings

    # MARK: Links

    def readme_target(self, target: str, lang: str, subset_ids: set) -> str:
        """Where a link of README.md points in README.<lang>.md."""
        path, hash_mark, anchor = target.partition("#")
        if not path:
            return target if anchor in subset_ids else f"README.md{target}"
        if path.startswith("docs/") and path.endswith(".md"):
            source = path
        elif path == self.site or path.startswith(self.site + "/"):
            source = self.source_of(path[len(self.site):] or "/")
        else:
            return target
        page = self.pages.get(self.page_id(source))
        folder = f"/{lang}" if page and self.is_active(page) else ""
        address = re.sub(r"(^|/)index$", r"\1", self.page_id(source))
        return f"{self.site}{folder}/{address}{hash_mark}{anchor}"

    @staticmethod
    def source_of(address: str) -> str:
        """The English file behind a site address: /guide/x -> docs/guide/x.md."""
        address = re.sub(r"\.html$", "", address)
        return "docs" + address + ("index.md" if address.endswith("/") else ".md")

    def broken_target(self, target: str, own_ids: set, lang: str, readme: bool):
        """Why a link leads nowhere in this repository, or None. Addresses of other sites are not followed."""
        site = SITE_TARGET.match(target)
        path, _, anchor = target.partition("#")
        if site:
            path, anchor = site.group(1), site.group(2)
        elif not path:
            return None if anchor in own_ids else f"#{anchor} is not a heading of this page"
        elif path == self.site or path.startswith(self.site + "/"):
            path = re.sub(rf"^/{re.escape(lang)}(?=/)", "", path[len(self.site):] or "/")
        elif "://" in path or path.startswith("mailto:"):
            return None
        elif not readme:
            return f"{target} is relative and breaks one folder deeper: the English needs relative_url"
        elif path != "README.md":
            return None if (self.root / path).exists() else f"{path} does not exist"
        source = path if path == "README.md" else self.source_of(path)
        if not self.exists(source) and (self.root / f"docs{path}").exists():
            return None
        if not self.exists(source):
            return f"{source} does not exist"
        if anchor:
            ids = Document(self.read(source), readme=source == "README.md").ids()
            return None if anchor in ids else f"{source} has no heading #{anchor}"
        return None


# MARK: scaffold


def joined(unit) -> list:
    """The unit on one source line: Chinese cannot wrap, and no language may wrap inside a code span."""
    if unit.kind not in ("paragraph", "item") or any(re.search(r"(  |\\)$", line) for line in unit.lines[:-1]):
        return unit.lines
    rest = [re.sub(r"^\s*(?:>\s?)*\s*", "", line) for line in unit.lines[1:]]
    return [" ".join([unit.lines[0].rstrip()] + rest)]


def scaffold_body(source: Document, link=lambda target: target) -> str:
    lines, out = source.body.split("\n"), []
    units = {unit.start: unit for unit in source.units}
    number = 0
    while number < len(lines):
        unit = units.get(number)
        if unit is None:
            out.append(lines[number])
            number += 1
            continue
        block = joined(unit)
        if source.readme and unit.kind != "code":
            block = [LINK.sub(lambda m: f"]({link(m.group(1))})", line) for line in block]
        if unit.kind == "heading" and source.readme:
            out.append(f'<a id="{unit.key[1]}"></a>')
        out += block
        number += len(unit.lines)
        if unit.kind == "heading" and not source.readme:
            existing = ATTRIBUTES.match(lines[number]) if number < len(lines) else None
            kept = ID_ATTRIBUTE.sub("", existing.group(1)).strip() + " " if existing else ""
            out.append(f'{{: {kept.lstrip()}id="{unit.key[1]}" }}')
            number += 1 if existing else 0
    return "\n".join(out)


def scaffold(project: Project, lang: str, name: str) -> list:
    if name == STRINGS:
        return scaffold_strings(project, lang)
    page = project.page(name)
    target = project.target(page["source"], lang)
    if project.exists(target):
        raise Problem(f"{target} exists already")
    source = project.source_document(page)
    stamp = project.stamp(page, source)
    if source.readme:
        ids = source.ids()
        body = scaffold_body(source, lambda link: project.readme_target(link, lang, ids))
        text = project.readme_head(lang, stamp) + body.rstrip() + f"\n\n---\n\n{README_CLOSING}\n"
    else:
        fields = {key: value for key, value in source.fields.items() if key in SITE_FIELDS}
        if "permalink" in fields:
            fields["permalink"] = f"/{lang}{fields['permalink']}"
        fields.update(lang=lang, **stamp, search_exclude="true")
        fields["source_date"] = f'"{stamp["source_date"]}"'
        front = "".join(f"{key}: {value}\n" for key, value in fields.items())
        text = f"---\n{front}---\n" + scaffold_body(source)
    project.write(target, text)
    messages = [f"{target}: replace the English text"]
    if project.git.head_blob(page["source"]) != stamp["source_rev"]:
        messages.append(f"warning: {page['source']} has changes that are not committed; commit this same text before "
                        "publishing, or `diff` has nothing to compare with")
    if source.readme and not project.exists(project.strings_path(lang)):
        messages.append(f"warning: {project.strings_path(lang)} is missing; run `sync {lang} README` when it exists, "
                        "for the line about the missing review")
    return messages


# MARK: Strings of the layouts


def flatten(value, prefix: str = "") -> dict:
    """Dotted key -> string of the groups (ui, notice, landing). `source` is not one of them."""
    if isinstance(value, dict):
        pairs = [(key, item) for key, item in value.items() if prefix or (key != "source" and isinstance(item, dict))]
    elif isinstance(value, list):
        pairs = list(enumerate(value))
    else:
        return {prefix: value}
    found = {}
    for key, item in pairs:
        found.update(flatten(item, f"{prefix}.{key}" if prefix else str(key)))
    return found


def write_strings(project: Project, lang: str, data: dict):
    project.write(project.strings_path(lang), json.dumps(data, ensure_ascii=False, indent=2) + "\n")


def scaffold_strings(project: Project, lang: str) -> list:
    path = project.strings_path(lang)
    if project.exists(path):
        raise Problem(f"{path} exists already")
    data = project.strings("en")
    data["source"] = {key: string_id(text) for key, text in flatten(data).items() if isinstance(text, str)}
    if lang in project.config["scaffold_with_review_notice"]:
        group, name = REVIEW_NOTICE.split(".")
        data.setdefault(group, {})[name] = REVIEW_TEXT
    write_strings(project, lang, data)
    return [f"{path}: replace the English text"]


def stale_strings(english: dict, translated: dict, source: dict) -> list:
    return [key for key, text in english.items()
            if key in translated and key in source and source[key] != string_id(str(text))]


def string_defects(english, text) -> list:
    """(level, rule, message) for one string of the layouts. `english` is None when only the translation has the key."""
    if not isinstance(text, str):
        return [("error", "string-type", "not a string")]
    found = []
    tags = re.findall(r"<(/?)([A-Za-z][\w-]*)([^<>]*)>", text)
    if any(name not in STRING_TAGS or extra.strip(" /") for _, name, extra in tags):
        found.append(("error", "string-markup", "only <em>, <code>, <br> and <strong> are allowed, without attributes"))
    stripped = re.sub(r"</?[A-Za-z][^<>]*>", "", text)
    if re.search(r"[<>]|&(?!#?\w+;)", stripped) or "{{" in text or "{%" in text:
        found.append(("error", "string-markup", "write < > & as entities, and no Liquid"))
    opened = Counter(name for slash, name, _ in tags if not slash and name != "br")
    if opened != Counter(name for slash, name, _ in tags if slash):
        found.append(("error", "string-markup", "a tag is not closed"))
    if INVISIBLE.search(text) or unicodedata.normalize("NFC", text) != text:
        found.append(("error", "characters", "invisible or decomposed characters"))
    if isinstance(english, str) and english:
        code = re.compile(r"<code>(.*?)</code>")
        placeholder = re.compile(r"\{\w+\}|\[\w+\]")
        if not text.strip():
            found.append(("error", "string-empty", "empty: the page would show the English text"))
        if set(code.findall(english)) != set(code.findall(text)):
            found.append(("error", "string-code", "the text inside <code> differs from the English"))
        if set(placeholder.findall(english)) != set(placeholder.findall(text)):
            found.append(("error", "string-code", "a placeholder differs from the English"))
        if re.findall(r"</?(?:em|strong)>", english) != re.findall(r"</?(?:em|strong)>", text):
            found.append(("error", "string-markup", "<em> or <strong> differs from the English"))
        missing, extra = number_changes(TAG.sub(" ", english), TAG.sub(" ", text))
        if missing or extra:
            found.append(("warning", "numbers", f"numbers differ: missing {missing}, added {extra}"))
    return found


def plain_strings(project: Project) -> set:
    """Keys that a layout prints in an attribute or in CSS, where tags and entities would be seen as they are."""
    folders = (project.root / "docs/_layouts", project.root / "docs/_includes/i18n")
    text = "\n".join(file.read_text(encoding="utf-8") for folder in folders for file in sorted(folder.glob("*.html")))
    return set(re.findall(r"\ben\.([\w.]+)[^{}]*\| escape", text)
               + re.findall(r'content: "\{\{[^{}]*?\ben\.([\w.]+)', text))


def check_strings(project: Project, lang: str) -> list:
    path, english_path = project.strings_path(lang), project.strings_path("en")
    if not project.exists(english_path):
        return [Finding("error", "missing", english_path, 0, "the English strings do not exist yet")]
    if not project.exists(path):
        return [Finding("error", "missing", path, 0, "not translated yet")]
    try:
        english, data = flatten(project.strings("en")), project.strings(lang)
    except Problem as error:
        return [Finding("error", "unreadable", path, 0, str(error))]
    translated, source = flatten(data), data.get("source")
    if not isinstance(source, dict):
        return [Finding("error", "string-source", path, 0, "no `source` map: dotted key to the id of the English text")]
    findings = []
    for key in english:
        if key not in translated:
            findings.append(Finding("missing", "string-missing", path, 0, f"{key}: shows in English"))
        elif key not in source:
            findings.append(Finding("error", "string-source", path, 0, f"{key}: not in the `source` map"))
    for key in stale_strings(english, translated, source):
        findings.append(Finding("stale", "string-stale", path, 0, f"{key}: the English text changed"))
    originals, plain_keys = dict(english, **{REVIEW_NOTICE: REVIEW_TEXT}), plain_strings(project)
    same = [key for key, text in translated.items() if text == originals.get(key) and is_prose(TAG.sub(" ", str(text)))]
    if same:
        findings.append(Finding("warning", "untranslated", path, 0, f"still the English text: {', '.join(same)}"))
    for key, text in translated.items():
        if key not in originals:
            findings.append(Finding("warning", "string-unused", path, 0, f"{key}: not in en.json"))
        for level, rule, message in string_defects(english.get(key), text):
            findings.append(Finding(level, rule, path, 0, f"{key}: {message}"))
        if key in plain_keys and re.search(r'["\\<>]|&#?\w+;', str(text)):
            findings.append(Finding("error", "string-plain", path, 0,
                                    f"{key}: used in an attribute or in CSS: no tags, entities, \\ or straight quotes"))
        if isinstance(text, str):
            plain = re.sub(r"<code>.*?</code>", "`", text)
            findings += [Finding("warning", rule, path, 0, f"{key}: {message}")
                         for rule, pattern, message in STYLE.get(lang, []) if pattern.search(TAG.sub("", plain))]
    return findings


# MARK: check


KIND_RULES = {"row": "table", "attributes": "callout", "setext": "rule"}


def describe(unit) -> str:
    if unit.kind == "heading":
        return f"heading {'#' * unit.key[0]} id {unit.key[1]}"
    if unit.kind == "row":
        return f"table row of {unit.key} columns"
    if unit.kind == "attributes":
        return f"{{: {unit.key} }}"
    if unit.kind == "setext":
        return "a line of --- or === right under text, which makes that text a heading"
    preview = unit.lines[min(1, len(unit.lines) - 1)] if unit.kind == "code" else unit.lines[0]
    return f"{unit.kind} {preview.strip()[:50]!r}"


def number_changes(english: str, translated: str) -> tuple:
    before, after = Counter(NUMBER.findall(english)), Counter(NUMBER.findall(translated))
    words = Counter(NUMBER_WORDS[word] for word in re.findall(r"[a-z]+", english.lower()) if word in NUMBER_WORDS)
    words.update(MONTHS[word] for word in re.findall(r"[A-Z][a-z]+", english) if word in MONTHS)
    return sorted((before - after).elements()), sorted((after - before - words).elements())


def compare_blocks(source: Document, translated: Document, path: str) -> tuple:
    """Findings about the blocks, in order, and the pairs of blocks that correspond."""
    findings, pairs = [], []
    keys = [[(unit.kind, unit.key) for unit in document.units] for document in (source, translated)]
    for tag, a, b, c, d in difflib.SequenceMatcher(None, *keys, autojunk=False).get_opcodes():
        if tag == "equal":
            pairs += zip(source.units[a:b], translated.units[c:d])
            continue
        for index in range(max(b - a, d - c)):
            wanted = source.units[a + index] if a + index < b else None
            actual = translated.units[c + index] if c + index < d else None
            unit = wanted or actual
            near = actual or (translated.units[min(c, len(translated.units) - 1)] if translated.units else None)
            message = f"English has {describe(wanted)}" if wanted else "not in the English"
            message += f", here {describe(actual)}" if actual else ", missing here"
            findings.append(Finding("error", KIND_RULES.get(unit.kind, unit.kind), path,
                                    translated.line(near) if near else 0, message))
    return findings, pairs


def compare_sets(rule: str, wanted: Counter, actual: Counter, path: str) -> list:
    findings = [Finding("error", rule, path, 0, f"missing: {value}") for value in wanted if value not in actual]
    findings += [Finding("error", rule, path, 0, f"not in the English: {value}")
                 for value in actual if value not in wanted]
    return findings + [
        Finding("warning", "count", path, 0, f"{value}: {wanted[value]} times in English, {actual[value]} here")
        for value in wanted if value in actual and wanted[value] != actual[value]]


def check_front_matter(document: Document, source: Document, lang: str, path: str) -> list:
    fields, wrong = document.fields, []
    expected = {"layout": source.fields.get("layout"), "lang": lang, "search_exclude": "true"}
    if "permalink" in source.fields:
        expected["permalink"] = f"/{lang}{source.fields['permalink']}"
    wrong += [f"{name} must be {value}" for name, value in expected.items() if fields.get(name) != value]
    texts = [name for name in ("title", "description") if name in source.fields]
    wrong += [f"{name} is missing, or YAML cannot read it without quotes" for name in texts
              if not scalar(fields.get(name, ""))]
    wrong += [f"{name}: YAML reads {fields[name]} as something other than text: write it in quotes" for name in texts
              if NOT_TEXT.match(fields.get(name, ""))]
    if "<" in (scalar(fields.get("title", "")) or ""):
        wrong.append("title must not contain <: the layout prints it as HTML")
    formats = {"source_rev": r"[0-9a-f]{40}", "source_hash": r"[0-9a-f]{16}", "source_date": r'"\d{4}-\d\d-\d\d"'}
    wrong += [f"{name} is missing or malformed" for name, pattern in formats.items()
              if not re.fullmatch(pattern, fields.get(name, ""))]
    allowed = set(expected) | set(texts) | set(formats)
    wrong += [f"{name} is not allowed: the layout takes it from the English page" for name in fields
              if name not in allowed]
    return [Finding("error", "front-matter", path, 1, message) for message in wrong]


def prose_tags(document: Document) -> Counter:
    """HTML in the text itself. Text between < and > in a code span is not HTML."""
    text = "\n".join(CODE_SPAN.sub("", unit.text) for unit in document.units
                     if unit.kind in ("paragraph", "item", "row", "heading"))
    return Counter(re.sub(r'\b(alt|title)="[^"]*"', "", tag) for tag in TAG.findall(text) + re.findall("<!--", text))


def liquid_parts(body: str) -> set:
    """Liquid runs before Markdown, in code spans too. A mark that does not close is a part of its own."""
    return {" ".join(part.split()) for part in LIQUID.findall(body)} | set(LIQUID_MARK.findall(LIQUID.sub("", body)))


def placement(document: Document, unit) -> tuple:
    """(blank line before, indentation): Markdown gives another meaning to the same line when they change."""
    lines = document.body.split("\n")
    first = lines[unit.start]
    return not unit.start or not lines[unit.start - 1].strip("> \t"), len(first) - len(first.lstrip())


def table_cells(unit) -> list:
    return [bool(cell.strip()) for cell in re.split(r"(?<!\\)\|", mask_code(unit.text))]


def column_marks(unit):
    """The line under the header of a table, without its width. None for another row."""
    return re.sub(r"-+", "-", re.sub(r"\s", "", unit.text)) if re.fullmatch(r"[\s|:-]*-[\s|:-]*", unit.text) else None


def starts_a_table(unit) -> bool:
    """kramdown makes a table of any block whose first line has a | outside code."""
    return "|" in LIQUID.sub("", CODE_SPAN.sub("", unit.lines[0])).replace("\\|", "")


def check_markup(source: Document, document: Document, pairs: list, path: str) -> list:
    """What compare_blocks cannot see: the same blocks, with markup that changes the page or breaks its build."""
    findings = []
    if not source.readme and liquid_parts(source.body) != liquid_parts(document.body):
        changed = sorted(liquid_parts(source.body) ^ liquid_parts(document.body))
        findings.append(Finding("error", "liquid", path, 0, f"Liquid differs from the English: {', '.join(changed)}"))
    wanted, actual = prose_tags(source), prose_tags(document)
    if wanted != actual:
        changed = sorted(((wanted - actual) + (actual - wanted)).elements())
        findings.append(Finding("error", "markup", path, 0, f"HTML differs from the English: {', '.join(changed)}"))
    for before, after in pairs:
        defects = []
        if after.kind != "heading" and placement(source, before) != placement(document, after):
            defects.append(("placement", "the blank line before this block, or its indentation, differs from the English"))
        if after.kind == "row" and column_marks(before) != column_marks(after):
            defects.append(("table", "the line under the table header differs from the English"))
        if visible_text(before).strip() and not visible_text(after).strip() or (
                after.kind == "row" and table_cells(before) != table_cells(after)):
            defects.append(("empty", "text or a table cell is empty here and not in the English"))
        if re.search(r"(?<!!)\[\s*\]\(", after.text):
            defects.append(("empty", "a link without text"))
        if "`" in CODE_SPAN.sub("", after.text) and "`" not in CODE_SPAN.sub("", before.text):
            defects.append(("inline-code", "a backtick that does not close"))
        if after.kind in ("paragraph", "item") and not source.readme and (
                starts_a_table(after) and not starts_a_table(before)):
            defects.append(("table", "| outside code makes a table of this text: write \\|"))
        findings += [Finding("error", rule, path, document.line(after), message) for rule, message in defects]
    return findings


def check_line_breaks(document: Document, lang: str, path: str) -> list:
    findings = []
    for unit in document.units:
        if unit.kind not in ("paragraph", "item"):
            continue
        texts = [re.sub(r"^\s*(?:>\s?)*\s*", "", line).strip() for line in unit.lines]
        for number, (line, following) in enumerate(zip(texts, texts[1:])):
            at = document.line(unit) + number
            if len(CODE_SPAN.sub("", " ".join(texts[:number + 1])).split("`")) % 2 == 0:
                findings.append(Finding("error", "code-break", path, at, "line break inside an inline code span"))
            edges = (re.sub(r"[*_`\]]+$", "", line)[-1:], re.sub(r"^[*_`\[!]+", "", following)[:1])
            if lang == "zh-Hans" and any(HAN_BREAK_EDGE.match(edge) for edge in edges if edge):
                findings.append(Finding("error", "han-break", path, at,
                                        "a line break in Chinese text shows as a space: one line per paragraph"))
    return findings


def check_prose(source: Document, document: Document, pairs: list, lang: str, path: str) -> list:
    findings, english = [], []
    allowed = sum(len(unclosed_emphasis(unit.text)) for unit in source.units)
    broken = [(unit, sample) for unit in document.units for sample in unclosed_emphasis(unit.text)]
    if len(broken) > allowed:
        findings += [Finding("error", "bold", path, document.line(unit), f"GitHub would show the asterisks: {sample!r}")
                     for unit, sample in broken]
    for number, line in enumerate(document.body.split("\n")):
        if INVISIBLE.search(line) or unicodedata.normalize("NFC", line) != line:
            findings.append(Finding("error", "characters", path, document.offset + number + 1,
                                    "invisible or decomposed characters"))
    for unit in document.units:
        findings += [Finding("warning", rule, path, document.line(unit), message)
                     for rule, pattern, message in STYLE.get(lang, []) if pattern.search(visible_text(unit))]
    for before, after in pairs:
        texts = visible_text(before), visible_text(after)
        missing, extra = number_changes(*texts)
        if missing or extra:
            findings.append(Finding("warning", "numbers", path, document.line(after),
                                    f"numbers differ: missing {missing}, added {extra}"))
        if texts[0].split() == texts[1].split() and is_prose(texts[1]):
            english.append(str(document.line(after)))
    if english:
        findings.append(Finding("warning", "untranslated", path, 0,
                                f"still the English text, lines {', '.join(english)}"))
    return findings


def check_revision(project: Project, page: dict, stamp: dict, path: str, committed: bool) -> list:
    stored, head = stamp.get("source_rev"), project.git.head_blob(page["source"])
    if stored and stored == head:
        return []
    if stored == project.source_blob(page):
        reason = f"translated from text of {page['source']} that is not committed: commit it"
        return [Finding("error" if committed else "warning", "uncommitted", path, 1, reason)]
    if committed:
        return [Finding("error", "uncommitted", path, 1, f"source_rev is not {page['source']} in HEAD: update the "
                        "translation and run `accept`, or `sync` when no text changed")]
    if stored and project.git.read(stored) is None:
        return [Finding("warning", "unknown-rev", path, 1, "git does not have source_rev: `diff` cannot work")]
    return []


def load_translation(project: Project, page: dict, lang: str) -> tuple:
    """Returns (stored values, document, findings about the file itself)."""
    path = project.target(page["source"], lang)
    text = project.read(path)
    if "sections" not in page:
        document = Document(text)
        stamp = {name: scalar(document.fields.get(name, "")) or "" for name in STAMP_FIELDS}
        return stamp, document, []
    stamp, body, offset, _, findings = project.split_readme(text, lang)
    document = Document(body, readme=True)
    document.offset = offset
    if re.search(r"\{\{|\{%", text) or any(ATTRIBUTES.match(line) for line in text.split("\n")):
        findings.append(Finding("error", "readme-syntax", path, 0, "GitHub does not run Liquid nor read {: … }"))
    return stamp, document, findings


def check_page(project: Project, page: dict, lang: str, committed: bool = False) -> list:
    path = project.target(page["source"], lang)
    try:
        source = project.source_document(page)
    except Problem as error:
        return [Finding("error", "source", page["source"], 0, str(error))]
    try:
        stamp, document, findings = load_translation(project, page, lang)
    except Problem as error:
        return [Finding("error", "unreadable", path, 0, str(error))]
    if not source.readme:
        findings += check_front_matter(document, source, lang, path)
    blocks, pairs = compare_blocks(source, document, path)
    findings += blocks
    findings += [Finding("error", "heading-id", path, document.line(unit), f"no explicit id: {unit.text}")
                 for unit in document.units if unit.kind == "heading" and not unit.explicit_id]
    if image_targets(source.units) != image_targets(document.units):
        findings.append(Finding("error", "image", path, 0, "images differ from the English, or their order"))
    wanted = link_targets(source.units)
    if source.readme:
        ids, localized = source.ids(), Counter()
        for target, count in wanted.items():
            localized[project.readme_target(target, lang, ids)] += count
        wanted = localized
    links = link_targets(document.units)
    findings += compare_sets("link", wanted, links, path)
    findings += compare_sets("inline-code", code_spans(source.units), code_spans(document.units), path)
    for target in list(links) + image_targets(document.units):
        reason = project.broken_target(target, document.ids(), lang, source.readme)
        if reason:
            findings.append(Finding("error", "anchor", path, 0, f"broken link: {reason}"))
    findings += check_markup(source, document, pairs, path)
    findings += check_line_breaks(document, lang, path)
    findings += check_prose(source, document, pairs, lang, path)
    if stamp.get("source_hash") != source.digest:
        findings.append(Finding("stale", "stale", path, 1, f"{page['source']} changed after this translation"))
    return findings + check_revision(project, page, stamp, path, committed)


def stale_paths(project: Project) -> list:
    """Site pages, as Jekyll names them, whose English changed after the translation. README is not on the site."""
    found = []
    english = flatten(project.strings("en"))
    for lang in project.languages:
        for page in project.pages.values():
            path = project.target(page["source"], lang)
            if "sections" in page or not project.exists(path):
                continue
            try:
                fields = split_front_matter(project.read(path))[0]
            except Problem as error:
                raise Problem(f"{path}: {error}")
            stale = scalar(fields.get("source_hash", "")) != project.source_document(page).digest
            if page["source"] == LANDING:
                data = project.strings(lang)
                keys = stale_strings(english, flatten(data), data.get("source") or {})
                stale = stale or any(key.startswith("landing.") for key in keys)
            if stale:
                found.append(path[len("docs/"):])
    return sorted(found)


STATUS_PATH = "docs/_data/i18n_status.json"


def status_text(project: Project) -> str:
    return json.dumps({"stale": stale_paths(project)}, indent=2) + "\n"


def check_status(project: Project) -> list:
    try:
        wanted = status_text(project)
    except Problem:
        return []  # the unreadable file has its own finding
    if project.exists(STATUS_PATH) and project.read(STATUS_PATH) == wanted:
        return []
    return [Finding("error", "status", STATUS_PATH, 0, "out of date: run `status --write`")]


def check_project(project: Project, committed: bool = False) -> list:
    """Checks that belong to no language."""
    findings, english = [], project.strings_path("en")
    if committed and project.exists(english):
        if blob_id((project.root / english).read_bytes()) != project.git.head_blob(english):
            findings.append(Finding("error", "uncommitted", english, 0, "has changes that are not committed"))
    if project.exists("docs/_data/i18n/languages.json"):
        codes = [language["code"] for language in json.loads(project.read("docs/_data/i18n/languages.json"))]
        if codes != ["en"] + project.languages:
            findings.append(Finding("error", "languages", "docs/_data/i18n/languages.json", 0,
                                    f"lists {codes}, pages.json has {project.languages}"))
        elif project.language_line() not in project.read("README.md").split("\n"):
            findings.append(Finding("warning", "languages", "README.md", 0,
                                    f"no line with the languages: {project.language_line()}"))
    else:
        findings.append(Finding("error", "missing", "docs/_data/i18n/languages.json", 0, "does not exist yet"))
    return findings + check_status(project)


def check_language(project: Project, lang: str, committed: bool = False) -> tuple:
    """Returns (findings, ids of the pages of tiers that have not started)."""
    findings, waiting, known = [], [], set()
    for name, page in project.pages.items():
        path = project.target(page["source"], lang)
        known.add(path)
        if project.exists(path):
            if "sections" in page and not project.exists("docs/_data/i18n/languages.json"):
                continue
            findings += check_page(project, page, lang, committed)
        elif project.is_active(page):
            findings.append(Finding("error", "missing", path, 0, "not translated yet"))
        else:
            waiting.append(name)
    for file in sorted((project.root / "docs" / lang).rglob("*")):
        path = file.relative_to(project.root).as_posix()
        if file.is_file() and path not in known and not file.name.startswith("."):
            findings.append(Finding("error", "stray", path, 0, "would be published, and pages.json does not name it"))
    return findings + check_strings(project, lang), waiting


# MARK: diff, sync, accept


def previous_source(project: Project, page: dict, stamp: dict):
    """The English text a translation was made from, or None when git does not have it."""
    if stamp.get("source_rev") == project.source_blob(page):
        return project.source_document(page)
    data = project.git.read(stamp.get("source_rev"))
    return project.source_document(page, data.decode()) if data is not None else None


def translated_page(project: Project, lang: str, name: str) -> tuple:
    page = project.page(name)
    path = project.target(page["source"], lang)
    if not project.exists(path):
        raise Problem(f"{path} does not exist: run `scaffold {lang} {name}`")
    stamp, document, _ = load_translation(project, page, lang)
    return page, path, stamp, document


def diff(project: Project, lang: str, name: str) -> list:
    if name == STRINGS:
        english, data = flatten(project.strings("en")), project.strings(lang)
        translated = flatten(data)
        out = [f"{key}\n  en: {english[key]}\n  {lang}: {translated[key]}"
               for key in stale_strings(english, translated, data.get("source") or {})]
        return out + [f"{key}\n  en: {text}\n  {lang}: missing"
                      for key, text in english.items() if key not in translated]
    page, _, stamp, _ = translated_page(project, lang, name)
    before, after = previous_source(project, page, stamp), project.source_document(page)
    if before is None:
        raise Problem(f"git does not have {stamp.get('source_rev')}, the English text of this translation. Compare the "
                      "two pages by hand, then run `accept`")
    out = []
    for field in ("title", "description"):
        if getattr(before, field) != getattr(after, field):
            out.append(f"## ({field})\n-{getattr(before, field)}\n+{getattr(after, field)}")
    old, new = before.section_lines(), after.section_lines()
    for section in list(new) + [name for name in old if name not in new]:
        lines = list(difflib.unified_diff(old.get(section, []), new.get(section, []), lineterm="", n=1))[2:]
        if lines:
            out.append(f"## #{section}\n" + "\n".join(lines) if section else "## (start)\n" + "\n".join(lines))
    return out


def set_stamp(text: str, stamp: dict, readme: bool) -> str:
    if readme:
        first, _, rest = text.partition("\n")
        return stamp_comment(stamp) + "\n" + (rest if STAMP_COMMENT.match(first) else text)
    front, body = text.split("\n---\n", 1)
    for name, value in stamp.items():
        value = f'"{value}"' if name == "source_date" else value
        line = f"{name}: {value}"
        front, count = re.subn(rf"^{name}:.*$", line, front, flags=re.M)
        front = front if count else front + "\n" + line
    return front + "\n---\n" + body


def without_code(document: Document) -> list:
    """What is left of a page when the content of its code blocks does not count."""
    lines = document.body.split("\n")
    for unit in reversed([unit for unit in document.units if unit.kind == "code"]):
        lines[unit.start:unit.start + len(unit.lines)] = ["(code)"]
    return [document.title, document.description] + lines


def sync(project: Project, lang: str, name: str) -> list:
    page, path, stamp, document = translated_page(project, lang, name)
    source, messages = project.source_document(page), []
    wanted, actual = source.sections(), document.sections()
    lines, replacements, matched = document.body.split("\n"), [], True
    for section in list(wanted) + [name for name in actual if name not in wanted]:
        new = [unit for unit in wanted.get(section, []) if unit.kind == "code"]
        old = [unit for unit in actual.get(section, []) if unit.kind == "code"]
        if len(new) != len(old):
            matched = False
            messages.append(f"#{section}: {len(new)} code blocks in English, {len(old)} here: add or remove by hand")
            continue
        replacements += [(have, want) for have, want in zip(old, new) if have.key != want.key]
    for have, want in sorted(replacements, key=lambda pair: pair[0].start, reverse=True):
        lines[have.start:have.start + len(have.lines)] = want.lines
        messages.append(f"{path}:{document.line(have)}: code block copied from the English")
    text = project.read(path)
    if source.readme:
        closing = project.split_readme(text, lang)[3] or README_CLOSING
        updated = project.readme_head(lang, stamp) + "\n".join(lines).rstrip() + f"\n\n---\n\n{closing}\n"
    else:
        updated = text[:len(text) - len(document.body)] + "\n".join(lines)
    before = previous_source(project, page, stamp)
    same_text = stamp.get("source_hash") == source.digest or (
        before is not None and without_code(before) == without_code(source))
    current = project.stamp(page, source)
    if matched and same_text:
        if any(stamp.get(key) != current[key] for key in ("source_rev", "source_hash")):
            updated = set_stamp(updated, current, source.readme)
            messages.append(f"{path}: stored values updated")
    elif before is None:
        messages.append("git does not have the English text of this translation, so the stored values stay as they are")
    else:
        messages.append(f"text changed too: see `diff {lang} {name}`, translate it, then run `accept {lang} {name}`")
    if updated != text:
        project.write(path, updated)
        messages = messages or [f"{path}: first lines updated from languages.json and {lang}.json"]
    return messages or [f"{path}: nothing to copy"]


def accept(project: Project, lang: str, name: str, keys=None) -> list:
    if name == STRINGS:
        english, data = flatten(project.strings("en")), project.strings(lang)
        translated, source = flatten(data), data.setdefault("source", {})
        unknown = [key for key in keys or [] if key not in english or key not in translated]
        if unknown:
            raise Problem(f"not a translated string: {', '.join(unknown)}")
        changed = [key for key in keys or english
                   if key in translated and source.get(key) != string_id(str(english[key]))]
        source.update({key: string_id(str(english[key])) for key in changed})
        for key in [key for key in source if key not in english]:
            del source[key]
        write_strings(project, lang, data)
        return [f"{key}: accepted" for key in changed] or ["nothing to accept"]
    page, path, stamp, document = translated_page(project, lang, name)
    current = project.stamp(page, project.source_document(page))
    if all(stamp.get(key) == current[key] for key in ("source_rev", "source_hash")):
        return [f"{path}: already current"]
    project.write(path, set_stamp(project.read(path), current, document.readme))
    return [f"{path}: stored values updated"] + [str(finding) for finding in check_page(project, page, lang)]


# MARK: Command line


def run_check(project: Project, lang=None, name=None, committed=False) -> int:
    languages = [lang] if lang else project.languages
    findings = [] if name else check_project(project, committed)
    if lang:
        # The status file covers every language and only the coordinator writes it.
        findings = [finding for finding in findings if finding.rule != "status"]
    for code in languages:
        if name == STRINGS:
            findings += check_strings(project, code)
        elif name:
            page = project.page(name)
            path = project.target(page["source"], code)
            findings += check_page(project, page, code, committed) if project.exists(path) else [
                Finding("error", "missing", path, 0, "not translated yet")]
        else:
            found, waiting = check_language(project, code, committed)
            findings += found
            if waiting:
                print(f"{code}: not started: {', '.join(waiting)}")
    for finding in findings:
        print(finding)
    counts = Counter(finding.level for finding in findings)
    print(", ".join(f"{counts[level]} {label}" for level, label in (
        ("error", "errors"), ("stale", "stale"), ("missing", "missing strings"), ("warning", "warnings"))))
    return 1 if counts["error"] else 0


def main(arguments=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1],
                        help="another checkout, or a copy")
    commands = parser.add_subparsers(dest="command", required=True)
    for command in ("scaffold", "diff", "sync", "accept"):
        subparser = commands.add_parser(command)
        subparser.add_argument("lang")
        subparser.add_argument("page")
        if command == "accept":
            subparser.add_argument("--key", action="append", help="with `strings`: only this dotted key")
    checker = commands.add_parser("check")
    checker.add_argument("--lang")
    checker.add_argument("--page")
    checker.add_argument("--committed", action="store_true")
    commands.add_parser("status").add_argument("--write", action="store_true")
    options = parser.parse_args(arguments)
    try:
        project = Project(options.root)
        if getattr(options, "lang", None) and options.lang not in project.languages:
            raise Problem(f"{options.lang} is not one of {', '.join(project.languages)}")
        if options.command == "check":
            return run_check(project, options.lang, options.page, options.committed)
        if options.command == "status":
            text = status_text(project)
            if options.write:
                project.write(STATUS_PATH, text)
            print(text, end="")
            return 0
        if options.command == "accept":
            messages = accept(project, options.lang, options.page, options.key)
        else:
            messages = {"scaffold": scaffold, "diff": diff, "sync": sync}[options.command](
                project, options.lang, options.page)
        print("\n".join(messages) or "no changes")
        return 0
    except (Problem, FileNotFoundError) as error:
        print(f"docs_i18n: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
