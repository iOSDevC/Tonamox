# Translating the documentation

English is the source. The languages are Spanish (`es`), Korean (`ko`) and Simplified Chinese (`zh-Hans`).
`pages.json` lists what is translated and what stays in English. `glossary.json` has the terms.

| English | Translation |
|---|---|
| `docs/guide/x.md` | `docs/<lang>/guide/x.md` |
| `docs/index.md` (landing) | `docs/<lang>/index.md`; its text is in the strings file |
| `docs/_data/i18n/en.json` (menus, notices, landing) | `docs/_data/i18n/<lang>.json` |
| `README.md`: introduction, Requirements, Installation, License | `README.<lang>.md` |

## Steps

```sh
python3 scripts/docs_i18n.py scaffold ko guide/installation
# replace the English text in docs/ko/guide/installation.md
python3 scripts/docs_i18n.py check --lang ko --page guide/installation
```

- Page names: `index`, `guide/index`, `guide/quickstart`, `guide/installation`, `README`, and `strings` for the JSON file.
- Translate the strings before the README: its first lines come from `languages.json` and `<lang>.json`.
- Do not edit `source_rev`, `source_hash`, `source_date` or the `source` map by hand. `accept` writes them.
- Read every warning. A warning can be right: `untranslated` lists the lines that still have the English text.
- When the English changes: `diff` shows what, `sync` copies code blocks, and `accept` says that the translation is
  current again. Translators do not run `status --write`: that file covers every language.
- `check` compares structure, not meaning. Somebody else reads the English and the translation side by side.

## Not translated

Code blocks, comments included. Inline code. Symbols, modules, types and parameters. Commands and options. Paths and
addresses. Names of models, products and companies (Tonamox, Qwen, llama.cpp, Metal, Hugging Face, Xcode). Licence
identifiers. Units and figures (`1.07 GB`, `tok/s`), with the decimal point as in English. Heading ids. Lines of the form
`{: … }` and `{:toc}`, and the `1. TOC` above it.

## Translated

Headings, prose, text in tables, alternative text of images (not the logo and badges of the README), `title` and
`description`.

## Labels of the app and of Apple

- **A label of a Tonamox app** is the text the app shows in that language. Never translate it yourself. Look for the
  English text in:
  - the string catalogs, `Sources/**/*.xcstrings`: search the English value and read `es`, `ko` or `zh-Hans` of the same
    key. In `TonamoxUI` the key is the English text; in the Tonamox Remote catalogs it is the Spanish one;
  - the `pick(es:en:ko:zh:)` texts in `Sources/TonamoxExample/TerminalBridge/Sources/TerminalBridgeKit/*.swift`.

  If the app has no text in that language, keep the English label. The other example apps are not translated.
- **The server's browser page** exists only in Spanish and English: keep its “Español” / “English” pairs as they are.
- Phrases that the code looks for or writes in a prompt ("no pude", `Pregunta del usuario:`) stay as they are.
- **Xcode** exists only in English: keep its menus and settings as they are (**File → Add Package Dependencies…**,
  **Signing & Capabilities**).
- **iOS and macOS settings**: Apple's own name in that language when you know it, with the English in parentheses the
  first time. If you do not know it, the English.

## Content

- Do not add, remove, soften or correct anything. Keep every limit and every "not verified", and make texts about
  privacy, cost, licences and deletion as direct as the English.
- An error in the English goes in your report and is fixed there first.
- One exception: the licence sections of the README and of Installation say that the English text and `LICENSE` prevail.

## Terms

- The glossary comes first. `source` says where a term comes from: `app` and `apple` are in use, and `proposed` is the
  first thing a native reader should look at.
- A technical term without a settled translation has the English in parentheses the first time it appears in a page.
- Translators do not edit the glossary: propose terms in the report.

## Tone

The site addresses the reader as the app does.

- **Spanish**: neutral, impersonal or «tú». No «vosotros», no «usted».
- **Korean**: statements in 합니다체 (`저장합니다`), instructions in 하십시오 (`다시 시도하십시오`), not 세요. Headings and
  table cells are nouns without an ending. No 당신.
- **Chinese**: no pronoun when the sentence works without one, otherwise 你. Never 您. Full-width punctuation
  `，。：；？！（）` and `“”` in Chinese text. No space between Han characters and Latin letters, digits or inline code
  (`使用iPhone`, ``导入`TonamoxCore` ``); keep the one between a figure and its unit (`约1.07 GB`).
- Quotes: «x» in Spanish, ‘x’ in Korean, “x” in Chinese.
- No exclamation marks.

## Markdown

- Keep the order and number of headings, paragraphs, list items, table rows, callouts, images and code blocks.
- Keep every link target exactly as in the English, `{{ '/guide/x' | relative_url }}` included. The layout sends the
  reader to the translation when it exists. Translate only the text of the link.
- Chinese: one source line per paragraph and per list item. A line break shows as a space.
- Korean: break lines only at spaces. In every language, no line break inside inline code.
- Bold: `**` that touches punctuation or a backtick on the inside needs a space or punctuation on the outside, or GitHub
  prints the asterisks. It happens at both ends:

  | Wrong | Right |
  |---|---|
  | `**注意：**文字` | `**注意**：文字` |
  | ``**`Tonamox`**는`` | `` `Tonamox`는 `` |
  | `**C++ / Objective-C++**로` | `**C++ / Objective-C++** 값으로` |
  | `请打开**“允许”**` | `请打开“**允许**”` |

- Keep the blank lines and the indentation of the English: without them a table or a callout is lost.
- No `|` outside inline code, except in a table (or write `\|`). No HTML and no `{{ … }}` or `{% … %}` that the English does
  not have: Liquid that cannot be read stops the build of the whole site.
- Front matter: a `title` or `description` with `: ` or a quote in it goes in double quotes. `parent` and `nav_order` are not
  repeated: the layout takes them from the English page.

## Strings

- Only `<em>`, `<code>`, `<br>` and `<strong>`, without attributes, and entities such as `&nbsp;`. Keep `{date}`.
- The strings that go in an attribute (`*_label`, `*_nav`, the search field…) and `ui.on_this_page` are plain text: no tags,
  no entities, no straight double quotes.
- `notice.not_reviewed` is the line that says a page is a machine translation that no native speaker has reviewed, on the
  site and in the README. Korean and Chinese have it until a native speaker reviews them. Spanish does not
  have the key. It is not in `en.json`. After removing or changing it, run `sync <lang> README`.

## README

- GitHub shows it: no Liquid and no `{: … }`. `<a id="…"></a>` before a heading keeps its English anchor.
- `scaffold` writes the links: guides go to the site, and the sections that are not translated to `README.md`.
- The last line says, in the language of the page, that the full README is in English, with a link to it.
