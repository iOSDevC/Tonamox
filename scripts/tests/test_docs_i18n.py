"""scripts/docs_i18n.py: every defect that `check` must find, and the commands that write files.

Each defect test asserts the rule that found it, so it fails when that rule is removed even if another one notices.
Git is replaced by a dictionary: the tests never touch a repository, except one that reads HEAD of this one.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import contextlib
import io
import json
import re
import shutil
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

import docs_i18n as i18n  # noqa: E402

TODAY = "2026-12-23"
LANGUAGES = [{"code": "en", "name": "English"}, {"code": "es", "name": "Español"}, {"code": "ko", "name": "한국어"},
             {"code": "zh-Hans", "name": "简体中文"}]
PAGES = {
    "site": "https://example.org/Kit",
    "languages": ["es", "ko", "zh-Hans"],
    "scaffold_with_review_notice": ["ko", "zh-Hans"],
    "active_tiers": [1],
    "pages": [
        {"source": "docs/index.md", "tier": 1},
        {"source": "README.md", "tier": 1, "intro_until": "Highlights", "sections": ["Requirements", "License"]},
        {"source": "docs/guide/index.md", "tier": 1},
        {"source": "docs/guide/start.md", "tier": 1},
        {"source": "docs/guide/later.md", "tier": 2},
    ],
    "english_only": [{"source": "docs/api/core.md", "reason": "Symbol reference"}],
}
LANDING = '---\nlayout: landing\ntitle: "Kit: models"\ndescription: "Runs models."\npermalink: /\n---\n'
GUIDE = "---\nlayout: docs\ntitle: Guide\nnav_order: 2\nhas_children: true\npermalink: /guide/\n---\n\n# Guide\n\nHello.\n"
CORE = "---\nlayout: docs\ntitle: Core\nparent: API\n---\n\n# Core\n\n## Sessions\n\nText.\n"
LATER = "---\nlayout: docs\ntitle: Later\nparent: Guide\n---\n\n# Later\n\nText.\n"
START = '''---
layout: docs
title: Quick Start
parent: Guide
nav_order: 1
description: "Get it running."
---

# Quick Start
{: .no_toc }

## Table of contents
{: .no_toc .text-delta }

1. TOC
{:toc}

---

## 1. Add the package

{: .warning }
> This branch cannot be added yet, because it needs
> a fork. See [Core]({{ '/api/core' | relative_url }}#sessions).

The first call downloads the model (1.07 GB) and
keeps it for `KitCore` and for every later launch.

![Start screen]({{ '/media/start.png' | relative_url }})

```swift
import KitCore

let reply = 1
```

## Options

| Option | Meaning |
|--------|---------|
| `depth` | How many layers are read, 3 by default |
| `width` | How many columns are drawn in the table |

- Set **Allow** in the build settings of the target,
  and see [Options](#options).
- Run it again after the change.
'''
README = '''<p align="center">
  <img src="docs/media/logo.png" alt="KIT" width="260">
</p>

# KIT

Kit runs language models. See [License](#license), the [guide](docs/guide/start.md#options),
[Core](docs/api/core.md#sessions) and the [site](https://example.org/Kit/).

---

## Highlights

- Fast, see [Modules](#modules).

---

## Requirements

- iOS 18 or later. See [Modules](#modules).

### Tools

```sh
swift build
```

---

## Modules

Nothing here.

---

## License

See [LICENSE](LICENSE).
'''
STRINGS = {
    "ui": {"next": "Next", "copied": "Copied"},
    "notice": {"translated": "Translated from the English version of {date}."},
    "landing": {"title": "Fast.<br> <em>Local.</em>", "body": "Loaders take <code>depth</code> &amp; stop after 3 layers."},
}


class FakeGit:
    def __init__(self):
        self.head = {}
        self.objects = {}

    def commit(self, project, path):
        data = (project.root / path).read_bytes()
        self.head[path] = i18n.blob_id(data)
        self.objects[self.head[path]] = data

    def head_blob(self, path):
        return self.head.get(path)

    def read(self, blob):
        return self.objects.get(blob)


class ProjectCase(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.write("scripts/docs-i18n/pages.json", json.dumps(PAGES))
        self.write("docs/_data/i18n/languages.json", json.dumps(LANGUAGES))
        self.write("docs/_data/i18n/en.json", json.dumps(STRINGS))
        line = "[English](README.md) · [Español](README.es.md) · [한국어](README.ko.md) · [简体中文](README.zh-Hans.md)"
        for path, text in {
            "docs/index.md": LANDING, "docs/guide/index.md": GUIDE, "docs/guide/start.md": START,
            "docs/guide/later.md": LATER, "docs/api/core.md": CORE, "README.md": line + "\n\n" + README,
            "LICENSE": "", "docs/media/start.png": "", "docs/media/logo.png": "",
        }.items():
            self.write(path, text)
        self.git = FakeGit()
        self.project = i18n.Project(self.root, self.git, TODAY)
        for path in [page["source"] for page in PAGES["pages"]] + ["docs/_data/i18n/en.json"]:
            self.git.commit(self.project, path)

    def write(self, path, text):
        self.root.joinpath(path).parent.mkdir(parents=True, exist_ok=True)
        self.root.joinpath(path).write_text(text, encoding="utf-8")

    def read(self, path):
        return self.root.joinpath(path).read_text(encoding="utf-8")

    def edit(self, path, old, new, count=1):
        text = self.read(path)
        self.assertIn(old, text)
        self.write(path, text.replace(old, new, count))

    def scaffold(self, lang="ko", name="guide/start"):
        i18n.scaffold(self.project, lang, name)
        return self.project.target(self.project.page(name)["source"], lang)

    def scaffold_all(self, *languages):
        for lang in languages or PAGES["languages"]:
            for name in ["strings", "index", "README", "guide/index", "guide/start"]:
                i18n.scaffold(self.project, lang, name)
        self.project.write(i18n.STATUS_PATH, i18n.status_text(self.project))

    def rules(self, lang="ko", name="guide/start", committed=False, level=None):
        """The rules that found something. The scaffolded English text itself is not a finding here."""
        findings = i18n.check_page(self.project, self.project.page(name), lang, committed)
        return sorted({f.rule for f in findings if f.rule != "untranslated" and level in (None, f.level)})

    def exit_code(self, *arguments, **options):
        with contextlib.redirect_stdout(io.StringIO()) as output:
            code = i18n.run_check(self.project, *arguments, **options)
        self.output = output.getvalue()
        return code


class ScaffoldTests(ProjectCase):
    def test_front_matter_has_the_stored_values_and_nothing_that_places_the_page_in_a_menu(self):
        path = self.scaffold()
        fields = i18n.split_front_matter(self.read(path))[0]
        source = (self.root / "docs/guide/start.md").read_bytes()
        self.assertEqual(list(fields), ["layout", "title", "description", "lang", "source_rev", "source_hash",
                                        "source_date", "search_exclude"])
        self.assertEqual(fields["source_rev"], i18n.blob_id(source))
        self.assertEqual(fields["source_date"], f'"{TODAY}"')
        self.assertEqual(fields["lang"], "ko")

    def test_only_index_pages_get_a_permalink(self):
        self.assertIn("\npermalink: /ko/\n", self.read(self.scaffold(name="index")))
        self.assertIn("\npermalink: /ko/guide/\n", self.read(self.scaffold(name="guide/index")))

    def test_headings_get_the_english_id_joined_to_their_attributes(self):
        text = self.read(self.scaffold())
        self.assertIn('# Quick Start\n{: .no_toc id="quick-start" }\n', text)
        self.assertIn('## 1. Add the package\n{: id="1-add-the-package" }\n', text)

    def test_a_paragraph_becomes_one_source_line(self):
        text = self.read(self.scaffold())
        self.assertIn("because it needs a fork.", text)
        self.assertIn("target, and see [Options](#options).", text)

    def test_every_page_and_language_passes_check(self):
        self.scaffold_all()
        self.assertEqual(self.exit_code(), 0, self.output)
        self.assertIn("ko: not started: guide/later", self.output)

    def test_uncommitted_english_is_a_warning(self):
        self.write("docs/guide/start.md", START + "\nNew.\n")
        messages = i18n.scaffold(self.project, "ko", "guide/start")
        self.assertTrue(any("not committed" in message for message in messages), messages)
        self.assertTrue((self.root / "docs/ko/guide/start.md").exists())

    def test_refuses_to_overwrite_and_to_leave_the_page_list(self):
        self.scaffold()
        with self.assertRaises(i18n.Problem):
            self.scaffold()
        with self.assertRaises(i18n.Problem):
            i18n.scaffold(self.project, "ko", "api/core")

    def test_readme_has_only_its_sections_with_links_to_the_site(self):
        text = self.read(self.scaffold(name="README"))
        self.assertRegex(text.split("\n")[0], i18n.STAMP_COMMENT)
        self.assertNotIn("Highlights", text)
        self.assertNotIn("Nothing here", text)
        self.assertIn('<a id="tools"></a>\n### Tools', text)
        for target in ("(#license)", "(README.md#modules)", "(https://example.org/Kit/ko/guide/start#options)",
                       "(https://example.org/Kit/api/core#sessions)", "(https://example.org/Kit/ko/)", "(LICENSE)"):
            self.assertIn(target, text)


class PageDefectTests(ProjectCase):
    def assert_defect(self, rule, old, new, lang="ko", level="error"):
        path = self.scaffold(lang)
        self.assertEqual(self.rules(lang), [])
        self.edit(path, old, new)
        self.assertIn(rule, self.rules(lang, level=level))

    def test_changed_code(self):
        self.assert_defect("code", "let reply = 1", "let reply = 1  // 답변")

    def test_heading_level(self):
        self.assert_defect("heading", "## Options", "### 옵션")

    def test_wrong_heading_id(self):
        self.assert_defect("heading", 'id="1-add-the-package"', 'id="패키지"')

    def test_heading_without_explicit_id(self):
        path = self.scaffold()
        self.edit(path, '## Options\n{: id="options" }\n', "## Options\n")
        self.assertEqual(self.rules(), ["heading-id"])

    def test_lost_table_row(self):
        self.assert_defect("table", "| `depth` | How many layers are read, 3 by default |\n", "")

    def test_lost_table_column(self):
        self.assert_defect("table", "| `width` | How many", "| `width` How many")

    def test_lost_callout(self):
        self.assert_defect("callout", "{: .warning }\n", "")

    def test_changed_callout(self):
        self.assert_defect("callout", "{: .warning }", "{: .note }")

    def test_lost_list_item(self):
        self.assert_defect("item", "- Run it again after the change.\n", "")

    def test_lost_paragraph(self):
        self.assert_defect("paragraph", "> This branch", "This branch")

    def test_text_that_turns_into_a_heading(self):
        self.assert_defect("rule", "{:toc}\n\n---", "{:toc}\n본문\n---")

    def test_changed_image(self):
        self.assert_defect("image", "/media/start.png", "/media/logo.png")

    def test_changed_link(self):
        path = self.scaffold()
        self.edit(path, "'/api/core'", "'/ko/api/core'")
        self.assertIn("link", self.rules())

    def test_translated_symbol(self):
        path = self.scaffold()
        self.edit(path, "`KitCore`", "`키트코어`")
        self.assertEqual(self.rules(), ["inline-code"])

    def test_links_and_code_are_sets_and_a_different_count_is_a_warning(self):
        path = self.scaffold()
        self.edit(path, "`KitCore`", "`KitCore` (`KitCore`)")
        self.assertEqual(self.rules(level="error"), [])
        self.assertEqual(self.rules(level="warning"), ["count"])

    def test_anchor_that_does_not_exist(self):
        self.write("docs/guide/start.md", START.replace("#sessions", "#nowhere"))
        self.git.commit(self.project, "docs/guide/start.md")
        self.scaffold()
        self.assertEqual(self.rules(), ["anchor"])

    def test_relative_link_and_image_that_break_one_folder_deeper(self):
        for old, new in (("{{ '/api/core' | relative_url }}", "../api/core.md"),
                         ("{{ '/media/start.png' | relative_url }}", "../media/start.png")):
            with self.subTest(new):
                self.write("docs/guide/start.md", START.replace(old, new))
                self.git.commit(self.project, "docs/guide/start.md")
                path = self.scaffold()
                self.assertEqual(self.rules(), ["anchor"])
                (self.root / path).unlink()

    def test_numbers_that_differ_are_a_warning(self):
        path = self.scaffold()
        self.edit(path, "1.07 GB", "1.7 GB")
        self.assertEqual(self.rules(level="warning"), ["numbers"])
        self.assertEqual(self.rules(level="error"), [])

    def test_a_number_written_as_a_word_in_english_is_not_a_difference(self):
        self.write("docs/guide/start.md", START.replace("Run it again after", "Run it two times after"))
        self.git.commit(self.project, "docs/guide/start.md")
        path = self.scaffold()
        self.edit(path, "Run it two times after the change.", "변경한 뒤 2번 실행하십시오.")
        self.assertEqual(self.rules(), [])

    def test_the_name_of_a_month_written_as_a_number_is_not_a_difference(self):
        self.assertEqual(i18n.number_changes("Released in October 2026.", "2026년 10월에 공개했습니다."), ([], []))
        self.assertEqual(i18n.number_changes("Released in October 2026.", "2026년 11월에 공개했습니다."), ([], ["11"]))

    def test_text_left_in_english_is_a_warning(self):
        self.scaffold()
        findings = i18n.check_page(self.project, self.project.page("guide/start"), "ko")
        self.assertEqual([finding.rule for finding in findings], ["untranslated"])

    def test_line_break_in_a_code_span(self):
        self.assert_defect("code-break", "for `KitCore` and", "for `Kit\nCore` and")

    def test_invisible_and_decomposed_characters(self):
        for text in ("Run\u200b it", "\u1112\u1161\u11ab", "Run\u00ad it", "Run\u202e it"):
            with self.subTest(text):
                self.assert_defect("characters", "Run it", text)
                (self.root / "docs/ko/guide/start.md").unlink()

    def test_file_that_cannot_be_read(self):
        path = self.scaffold()
        self.edit(path, "let reply = 1\n```", "let reply = 1\n")
        self.assertEqual(self.rules(), ["unreadable"])
        self.write(path, "text")
        self.assertEqual(self.rules(), ["unreadable"])

    def test_rewrapped_korean_and_spanish_pass(self):
        for lang in ("ko", "es"):
            path = self.scaffold(lang)
            self.edit(path, "The first call downloads the model", "The first call\ndownloads the model")
            self.assertEqual(self.rules(lang), [])


class MarkupTests(ProjectCase):
    """The same blocks as the English, with markup that changes the page or breaks the build of the site."""

    item = "- Run it again after the change."

    def rules_after(self, old, new):
        path = self.scaffold()
        self.edit(path, old, new)
        found = self.rules(level="error")
        (self.root / path).unlink()
        return found

    def assert_rules(self, wanted, old, new):
        self.assertEqual(self.rules_after(old, new), wanted, new)

    def test_liquid(self):
        for text in ("- {% include x.html %} 실행", "- {{ page.title }} 실행", "- `{{ x }}` 실행", "- {% 실행", "- {{ 실행"):
            with self.subTest(text):
                self.assertIn("liquid", self.rules_after(self.item, text))

    def test_html_in_the_text(self):
        for text in ("- <div> 실행", "- 실행 <!-- 메모", "- <b>실행</b>"):
            with self.subTest(text):
                self.assert_rules(["markup"], self.item, text)

    def test_an_address_in_angle_brackets_and_html_in_code_are_not_html(self):
        self.write("docs/guide/start.md", START + "\nSee <https://example.org> and `<b>`.\n")
        self.git.commit(self.project, "docs/guide/start.md")
        self.assert_rules([], "See <https://example.org> and `<b>`.", "<https://example.org> 및 `<b>` 참고.")

    def test_blank_line_and_indentation(self):
        for old, new in (("{: .warning }\n>", "{: .warning }\n\n>"), ("\n\n| Option", "\n| Option"),
                         ("The first call", "    The first call")):
            with self.subTest(new):
                self.assert_rules(["placement"], old, new)

    def test_line_under_the_table_header(self):
        self.assert_rules(["table"], "|--------|---------|", "|---표---|---------|")
        self.assert_rules([], "|--------|---------|", "|---|---|")

    def test_text_that_kramdown_turns_into_a_table(self):
        self.assert_rules(["table"], self.item, "- 다시 | 실행")
        self.assert_rules([], self.item, "- 다시 \\| 실행")

    def test_empty_text(self):
        self.assert_rules(["empty"], "| `depth` | How many layers are read, 3 by default |", "| `depth` | |")
        self.assert_rules(["empty"], "## 1. Add the package", "##  ")
        self.assert_rules(["empty"], "see [Options](#options)", "see [](#options)")

    def test_backtick_that_does_not_close(self):
        self.assert_rules(["inline-code"], self.item, "- `다시 실행")

    def test_text_that_equals_signs_turn_into_a_heading(self):
        self.assertIn("rule", self.rules_after("keeps it for `KitCore` and for every later launch.\n", "`KitCore`\n===\n"))


class FrontMatterTests(ProjectCase):
    def assert_front_matter(self, old, new):
        path = self.scaffold()
        original = self.read(path)
        self.edit(path, old, new)
        self.assertEqual(self.rules(level="error"), ["front-matter"], new)
        (self.root / path).unlink()
        self.assertTrue(original)

    def test_required_fields(self):
        for line in ("layout: docs\n", "title: Quick Start\n", 'description: "Get it running."\n', "lang: ko\n",
                     f'source_date: "{TODAY}"\n', "search_exclude: true\n"):
            with self.subTest(line):
                self.assert_front_matter(line, "")

    def test_fields_that_place_the_page_in_the_english_menu(self):
        for line in ("parent: Guide\n", "nav_order: 1\n", "has_children: true\n", "permalink: /ko/x\n"):
            with self.subTest(line):
                self.assert_front_matter("lang: ko\n", "lang: ko\n" + line)

    def test_language_and_date_format(self):
        self.assert_front_matter("lang: ko\n", "lang: zh-Hans\n")
        self.assert_front_matter(f'"{TODAY}"', TODAY)

    def test_values_that_yaml_cannot_read(self):
        for value in ("시작: 첫 단계", '"시작 "첫" 단계"', "`Kit` 시작", "true", "5", "2026-12-23", '"<b>시작"'):
            with self.subTest(value):
                self.assert_front_matter("title: Quick Start", f"title: {value}")

    def test_stored_values(self):
        path = self.scaffold()
        text = self.read(path)
        for field in ("source_rev", "source_hash"):
            self.write(path, re.sub(rf"{field}: \w+", f"{field}: 123", text))
            self.assertIn("front-matter", self.rules(level="error"))


class BoldTests(ProjectCase):
    def replace_paragraph(self, lang, text):
        path = self.scaffold(lang)
        self.edit(path, "- Run it again after the change.", "- " + text)
        found = self.rules(lang, level="error")
        (self.root / path).unlink()
        return found

    def test_marks_that_github_does_not_close_or_open(self):
        for lang, text in (("zh-Hans", "**注意：**文字"), ("ko", "**C++ / Objective-C++**로 설정하십시오."),
                           ("ko", "**File → Add Package Dependencies…**에서 추가하십시오."), ("ko", "**‘허용’**을 켜십시오."),
                           ("zh-Hans", "请打开**“允许”选项**。"), ("es", "**sin cerrar")):
            with self.subTest(text):
                self.assertEqual(self.replace_paragraph(lang, text), ["bold"])

    def test_code_in_bold_before_a_particle(self):
        self.assertIn("bold", self.replace_paragraph("ko", "**`KitCore`**는 필요합니다."))

    def test_marks_that_close(self):
        for lang, text in (("zh-Hans", "**注意**：文字"), ("ko", "**허용**을 켜십시오."), ("es", "**Nota:** texto"),
                           ("es", "*uno* y **dos**, 2 * 3"), ("zh-Hans", "请选择**文件**，然后继续")):
            with self.subTest(text):
                self.assertEqual(self.replace_paragraph(lang, text), [])


class ChineseLineTests(ProjectCase):
    def rules_with(self, old, new, lang="zh-Hans"):
        path = self.scaffold(lang)
        self.edit(path, old, new)
        found = self.rules(lang, level="error")
        (self.root / path).unlink()
        return found

    def test_break_in_a_paragraph_a_callout_and_a_list_item(self):
        paragraph = "keeps it for `KitCore` and for every later launch."
        for old, new in ((paragraph, "保留它供`KitCore`使用\n以后的每次启动。"), (paragraph, "保留它（`KitCore`），\n然后继续。"),
                         ("> This branch cannot be added yet, because", "> 目前无法添加此分支\n> 因为"),
                         ("- Run it again after the change.", "- 更改之后\n  再次运行。"),
                         ("> This branch cannot be added yet, because", "> KitCore\n> 目前无法添加，因为"),
                         (paragraph, "保留**它**\n`KitCore`")):
            with self.subTest(new):
                self.assertEqual(self.rules_with(old, new), ["han-break"])

    def test_break_between_latin_words_and_in_korean_passes(self):
        self.assertEqual(self.rules_with("The first call downloads", "The first call\ndownloads"), [])
        self.assertEqual(self.rules_with("- Run it again after the change.", "- ‘허용’\n  항목을 켜십시오.", "ko"), [])

    def test_style_of_each_language_is_a_warning(self):
        for lang, text, rule in (("zh-Hans", "请再次运行 Kit。", "han-space"), ("zh-Hans", "再次运行,然后继续。", "han-punctuation"),
                                 ("zh-Hans", "请您再次运行。", "tone"), ("ko", "다시 실행하세요.", "tone"),
                                 ("es", "Vuelva usted a ejecutarlo.", "tone")):
            with self.subTest(text):
                path = self.scaffold(lang)
                self.edit(path, "Run it again after the change.", text)
                self.assertEqual(self.rules(lang), [rule])
                (self.root / path).unlink()


class ReadmeTests(ProjectCase):
    def setUp(self):
        super().setUp()
        i18n.scaffold(self.project, "ko", "strings")
        self.path = self.scaffold(name="README")

    def assert_readme(self, rule, old, new):
        self.assertEqual(self.rules(name="README"), [])
        self.edit(self.path, old, new)
        self.assertIn(rule, self.rules(name="README", level="error"))

    def test_edits_outside_the_sections_do_not_make_it_stale(self):
        self.edit("README.md", "- Fast,", "- Very fast,")
        self.assertEqual(self.rules(name="README", level="stale"), [])
        self.edit("README.md", "iOS 18 or later", "iOS 19 or later")
        self.assertEqual(self.rules(name="README", level="stale"), ["stale"])

    def test_the_line_of_languages_in_the_english_readme_does_not_count(self):
        self.write("README.md", README)
        self.assertEqual(self.rules(name="README", level="stale"), [])

    def test_changed_logo(self):
        self.assert_readme("html", 'width="260"', 'width="100"')

    def test_changed_badge(self):
        badge = "[![Swift 6](https://img.example.org/swift-6.svg)](https://example.org)"
        self.edit("README.md", "# KIT\n", "# KIT\n\n" + badge + "\n")
        self.git.commit(self.project, "README.md")
        (self.root / self.path).unlink()
        self.scaffold(name="README")
        self.assert_readme("badges", "[![Swift 6]", "[![스위프트 6]")

    def test_link_that_does_not_go_to_the_site(self):
        self.assert_readme("link", "https://example.org/Kit/ko/guide/start#options", "docs/guide/start.md#options")

    def test_heading_without_anchor(self):
        self.assert_readme("heading-id", '<a id="license"></a>\n', "")

    def test_liquid_and_attribute_lines(self):
        self.assert_readme("readme-syntax", "See [LICENSE]", "{{ page.title }} [LICENSE]")

    def test_comment_languages_notice_and_closing_line(self):
        text = self.read(self.path)
        for rule, line in (("front-matter", 0), ("languages", 2), ("notice", 4), ("closing", -2)):
            with self.subTest(rule):
                lines = text.split("\n")
                del lines[line]
                self.write(self.path, "\n".join(lines))
                self.assertIn(rule, self.rules(name="README", level="error"))

    def test_the_review_line_goes_away_with_one_value(self):
        self.assertIn("> Machine translation, not reviewed by a native speaker.\n", self.read(self.path))
        data = json.loads(self.read("docs/_data/i18n/ko.json"))
        del data["notice"]["not_reviewed"]
        self.write("docs/_data/i18n/ko.json", json.dumps(data))
        self.assertEqual(self.rules(name="README"), ["notice"])
        self.assertNotIn("nothing to copy", "\n".join(i18n.sync(self.project, "ko", "README")))
        self.assertNotIn("Machine translation", self.read(self.path))
        self.assertIn("nothing to copy", "\n".join(i18n.sync(self.project, "ko", "README")))
        self.assertEqual(self.rules(name="README"), [])

    def test_spanish_starts_without_the_review_line(self):
        i18n.scaffold(self.project, "es", "strings")
        self.assertNotIn("not_reviewed", self.read("docs/_data/i18n/es.json"))
        self.assertNotIn("Machine translation", self.read(self.scaffold("es", "README")))
        self.assertEqual(self.rules("es", "README"), [])

    def test_a_section_that_was_renamed_in_english(self):
        self.edit("README.md", "## Requirements", "## Needs")
        self.assertEqual(self.rules(name="README"), ["source"])


class StringTests(ProjectCase):
    path = "docs/_data/i18n/ko.json"

    def setUp(self):
        super().setUp()
        i18n.scaffold(self.project, "ko", "strings")

    def found(self, change=None):
        data = json.loads(self.read(self.path))
        if change:
            change(data)
            self.write(self.path, json.dumps(data, ensure_ascii=False))
        return sorted({(f.level, f.rule) for f in i18n.check_strings(self.project, "ko") if f.rule != "untranslated"})

    def set(self, key, text):
        group, name = key.split(".")
        return self.found(lambda data: data[group].update({name: text}))

    def test_a_translation_passes(self):
        self.assertEqual(self.set("landing.title", "빠름.<br> <em>로컬.</em>"), [])
        self.assertEqual(self.set("landing.body", "로더는 <code>depth</code>를 받으며 레이어 3개 후 중단합니다."), [])

    def test_missing_and_unused_strings_do_not_fail(self):
        self.assertEqual(self.found(lambda data: data["ui"].pop("next")), [("missing", "string-missing")])
        self.assertEqual(self.found(lambda data: data["ui"].update(next="다음", other="기타")),
                         [("warning", "string-unused")])

    def test_stale_string(self):
        self.edit("docs/_data/i18n/en.json", "Copied", "Copied!")
        self.assertEqual(self.found(), [("stale", "string-stale")])

    def test_string_or_map_without_source(self):
        self.assertEqual(self.found(lambda data: data["source"].pop("ui.next")), [("error", "string-source")])
        self.assertEqual(self.found(lambda data: data.pop("source")), [("error", "string-source")])

    def test_markup(self):
        for text in ("<em>로컬</em> <a>빠름</a>", "<em>로컬</em><br class='x'>", "<em>로컬</em> <code>a", "로컬",
                     "<em>로컬</em> & 빠름", "<em>{{ x }}</em>"):
            with self.subTest(text):
                self.assertEqual(self.set("landing.title", text), [("error", "string-markup")])

    def test_code_and_placeholder(self):
        self.assertEqual(self.set("landing.body", "로더 <code>깊이</code> 3"), [("error", "string-code")])
        self.setUp()
        self.assertEqual(self.set("notice.translated", "영어 버전을 번역했습니다."), [("error", "string-code")])

    def test_empty_type_numbers_and_characters(self):
        self.assertEqual(self.set("ui.next", ""), [("error", "string-empty")])
        self.assertEqual(self.set("ui.next", 3), [("error", "string-type")])
        self.assertEqual(self.set("ui.next", "다\u200b음"), [("error", "characters")])
        self.assertEqual(self.set("ui.next", "다음 2"), [("warning", "numbers")])

    def test_string_of_an_attribute_or_of_css(self):
        self.write("docs/_layouts/docs.html", '<a aria-label="{{ t.ui.next | default: en.ui.next | default: "Next" | escape }}">'
                   '<style>x { content: "{{ t.ui.copied | default: en.ui.copied | default: "Copied" }}"; }</style>'
                   "{{ t.landing.body | default: en.landing.body }}")
        self.assertEqual(self.found(), [])
        for key, text in (("ui.next", "다음<br>"), ("ui.next", "다음&nbsp;"), ("ui.copied", '"복사"')):
            with self.subTest(text):
                self.assertEqual(self.set(key, text), [("error", "string-plain")])
                self.set(key, "다음")

    def test_the_review_line_is_optional_and_has_no_english_counterpart(self):
        self.assertEqual(self.set("notice.not_reviewed", "원어민이 검토하지 않은 기계 번역입니다."), [])
        self.assertEqual(self.found(lambda data: data["notice"].pop("not_reviewed")), [])

    def test_missing_and_unreadable_files(self):
        self.assertEqual([f.rule for f in i18n.check_strings(self.project, "es")], ["missing"])
        self.write(self.path, "{")
        self.assertEqual([f.rule for f in i18n.check_strings(self.project, "ko")], ["unreadable"])
        (self.root / "docs/_data/i18n/en.json").unlink()
        self.assertEqual([f.rule for f in i18n.check_strings(self.project, "ko")], ["missing"])


class StatusTests(ProjectCase):
    def setUp(self):
        super().setUp()
        self.scaffold_all()

    def status(self):
        return json.loads(i18n.status_text(self.project))["stale"]

    def test_stale_page_is_listed_as_jekyll_names_it_and_does_not_fail(self):
        self.edit("docs/guide/start.md", "Run it again", "Run it once more")
        self.assertEqual(self.rules(level="stale"), ["stale"])
        self.assertEqual(self.status(), ["es/guide/start.md", "ko/guide/start.md", "zh-Hans/guide/start.md"])
        self.assertEqual(self.exit_code(), 1)
        self.assertIn("status --write", self.output)
        self.project.write(i18n.STATUS_PATH, i18n.status_text(self.project))
        self.assertEqual(self.exit_code(), 0, self.output)

    def test_order_in_the_menu_does_not_make_a_page_stale(self):
        self.edit("docs/guide/start.md", "nav_order: 1", "nav_order: 4")
        self.assertEqual(self.status(), [])

    def test_title_and_description_make_a_page_stale(self):
        self.edit("docs/guide/start.md", "Get it running.", "Get it running now.")
        self.assertEqual(len(self.status()), 3)

    def test_a_stale_landing_string_marks_the_landing_and_one_of_the_menu_does_not(self):
        self.edit("docs/_data/i18n/en.json", "Copied", "Copied!")
        self.assertEqual(self.status(), [])
        self.edit("docs/_data/i18n/en.json", "stop after", "end after")
        self.assertEqual(self.status(), ["es/index.md", "ko/index.md", "zh-Hans/index.md"])

    def test_missing_status_file_fails(self):
        (self.root / i18n.STATUS_PATH).unlink()
        self.assertEqual(self.exit_code(), 1)

    def test_a_translator_does_not_get_the_status_file_of_everybody(self):
        self.edit("docs/guide/start.md", "Run it again", "Run it once more")
        self.assertEqual(self.exit_code("ko"), 0, self.output)

    def test_missing_page_fails_only_in_an_active_tier(self):
        (self.root / "docs/ko/guide/start.md").unlink()
        self.assertEqual(self.exit_code(), 1)
        self.assertIn("missing         docs/ko/guide/start.md", self.output)
        self.assertNotIn("docs/ko/guide/later.md", self.output)

    def test_file_that_no_page_names(self):
        self.write("docs/ko/.DS_Store", "")
        self.assertEqual(self.exit_code(), 0, self.output)
        for name in ("PLANS.md", "start.html"):
            with self.subTest(name):
                shutil.copy(self.root / "docs/ko/guide/start.md", self.root / "docs/ko/guide" / name)
                self.assertEqual(self.exit_code(), 1)
                self.assertIn("stray", self.output)
                (self.root / "docs/ko/guide" / name).unlink()

    def test_language_list_that_does_not_match(self):
        self.write("docs/_data/i18n/languages.json", json.dumps(LANGUAGES[:3]))
        self.assertIn("languages", {f.rule for f in i18n.check_project(self.project) if f.level == "error"})

    def test_language_list_that_does_not_exist_yet(self):
        (self.root / "docs/_data/i18n/languages.json").unlink()
        self.assertEqual(self.exit_code(), 1)
        self.assertIn("languages.json  does not exist yet", self.output)


class CommittedTests(ProjectCase):
    def test_translation_of_text_that_is_not_committed(self):
        self.write("docs/guide/start.md", START + "\nNew.\n")
        self.scaffold()
        self.assertEqual(self.rules(level="warning"), ["uncommitted"])
        self.assertEqual(self.rules(level="error"), [])
        self.assertEqual(self.rules(committed=True, level="error"), ["uncommitted"])
        self.git.commit(self.project, "docs/guide/start.md")
        self.assertEqual(self.rules(committed=True), [])

    def test_a_source_rev_that_git_does_not_have_is_a_warning(self):
        path = self.scaffold()
        self.write(path, re.sub(r"source_rev: \w+", "source_rev: " + "a" * 40, self.read(path)))
        self.assertEqual(self.rules(), ["unknown-rev"])
        self.assertEqual(self.rules(level="warning"), ["unknown-rev"])

    def test_english_that_changed_after_the_translation(self):
        self.scaffold()
        self.edit("docs/guide/start.md", "nav_order: 1", "nav_order: 4")
        self.git.commit(self.project, "docs/guide/start.md")
        self.assertEqual(self.rules(), [])
        self.assertEqual(self.rules(committed=True), ["uncommitted"])
        i18n.sync(self.project, "ko", "guide/start")
        self.assertEqual(self.rules(committed=True), [])

    def test_english_strings(self):
        self.scaffold_all()
        self.assertEqual(self.exit_code(committed=True), 0, self.output)
        self.edit("docs/_data/i18n/en.json", "Copied", "Copied!")
        self.assertEqual(self.exit_code(committed=True), 1)

    def test_head_of_this_repository_is_read(self):
        git = i18n.Git(ROOT)
        blob = git.head_blob("README.md")
        if blob is None:
            self.skipTest("not a git checkout")
        self.assertEqual(i18n.blob_id(git.read(blob)), blob)
        self.assertIsNone(git.head_blob("no/such/file"))
        self.assertIsNone(git.read("0" * 40))


class UpdateTests(ProjectCase):
    def stored(self, path):
        return i18n.split_front_matter(self.read(path))[0]

    def change_english(self, old, new):
        self.edit("docs/guide/start.md", old, new)
        self.git.commit(self.project, "docs/guide/start.md")

    def test_diff_shows_the_change_under_its_section(self):
        self.scaffold()
        self.change_english("Run it again after", "Run it once more after")
        text = "\n".join(i18n.diff(self.project, "ko", "guide/start"))
        self.assertIn("## #options", text)
        self.assertIn("+- Run it once more after the change.", text)
        self.assertNotIn("1-add-the-package", text)

    def test_diff_says_when_git_lost_the_old_text(self):
        self.scaffold()
        self.git.objects.clear()
        self.edit("docs/guide/start.md", "Run it again", "Run it once more")
        with self.assertRaisesRegex(i18n.Problem, "by hand"):
            i18n.diff(self.project, "ko", "guide/start")

    def test_sync_copies_code_and_updates_the_stored_values_when_only_code_changed(self):
        path = self.scaffold()
        self.edit(path, "Run it again after the change.", "변경한 뒤 다시 실행하십시오.")
        self.change_english("let reply = 1", "let reply = 2\nprint(reply)")
        i18n.sync(self.project, "ko", "guide/start")
        text = self.read(path)
        self.assertIn("let reply = 2\nprint(reply)\n```", text)
        self.assertIn("변경한 뒤 다시 실행하십시오.", text)
        self.assertEqual(self.rules(), [])

    def test_sync_keeps_the_page_stale_when_text_changed_too(self):
        path = self.scaffold()
        before = self.stored(path)
        self.change_english("let reply = 1", "let reply = 2")
        self.change_english("Run it again after", "Run it once more after")
        i18n.sync(self.project, "ko", "guide/start")
        self.assertIn("let reply = 2", self.read(path))
        self.assertEqual(self.stored(path), before)
        self.assertEqual(self.rules(), ["stale"])

    def test_sync_does_not_guess_where_a_new_code_block_goes(self):
        path = self.scaffold()
        before = self.read(path)
        self.change_english("## Options\n", "```sh\nls\n```\n\n## Options\n")
        messages = i18n.sync(self.project, "ko", "guide/start")
        self.assertIn("by hand", "\n".join(messages))
        self.assertEqual(self.read(path), before)

    def test_sync_of_the_readme_keeps_its_closing_line(self):
        i18n.scaffold(self.project, "ko", "strings")
        path = self.scaffold(name="README")
        self.edit(path, "The full README is in English:", "전체 README는 영어로 제공됩니다:")
        self.edit("README.md", "swift build", "swift build -c release")
        self.git.commit(self.project, "README.md")
        i18n.sync(self.project, "ko", "README")
        text = self.read(path)
        self.assertIn("swift build -c release", text)
        self.assertEqual(text.count("전체 README는"), 1)
        self.assertEqual(self.rules(name="README", committed=True), [])

    def test_accept_updates_the_stored_values_only(self):
        path = self.scaffold()
        body = i18n.split_front_matter(self.read(path))[1]
        self.change_english("Run it again after", "Run it again, after")
        self.assertEqual(self.rules(), ["stale"])
        self.project.today = "2026-12-24"
        i18n.accept(self.project, "ko", "guide/start")
        self.assertEqual(self.rules(committed=True), [])
        self.assertEqual(self.stored(path)["source_date"], '"2026-12-24"')
        self.assertEqual(i18n.split_front_matter(self.read(path))[1], body)

    def test_accept_one_string(self):
        i18n.scaffold(self.project, "ko", "strings")
        self.edit("docs/_data/i18n/en.json", "Copied", "Copied!")
        self.edit("docs/_data/i18n/en.json", "Next", "Next page")
        self.assertIn("ui.copied\n  en: Copied!\n  ko: Copied", i18n.diff(self.project, "ko", "strings"))
        i18n.accept(self.project, "ko", "strings", ["ui.copied"])
        stale = [f.message for f in i18n.check_strings(self.project, "ko") if f.level == "stale"]
        self.assertEqual(stale, ["ui.next: the English text changed"])


class RealPagesTests(unittest.TestCase):
    """The English files of this repository, in a copy: a rule that misreads them shows up here."""

    def test_scaffolded_pages_of_the_active_tiers_have_no_errors(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in ("scripts/docs-i18n", "docs", "contrib"):
                shutil.copytree(ROOT / name, root / name)
            for name in ("README.md", "LICENSE", "CONTRIBUTING.md", "THIRD_PARTY_NOTICES.md"):
                shutil.copy(ROOT / name, root / name)
            languages = root / "docs/_data/i18n/languages.json"
            languages.parent.mkdir(parents=True, exist_ok=True)
            languages.write_text(json.dumps(LANGUAGES), encoding="utf-8")
            project = i18n.Project(root, FakeGit(), TODAY)
            for lang in project.languages:
                for page in filter(project.is_active, project.pages.values()):
                    (root / project.target(page["source"], lang)).unlink(missing_ok=True)
                    i18n.scaffold(project, lang, project.page_id(page["source"]))
                    findings = i18n.check_page(project, page, lang)
                    self.assertEqual({f.rule for f in findings} - {"untranslated", "uncommitted"}, set(),
                                     "\n".join(map(str, findings)))


if __name__ == "__main__":
    unittest.main()
