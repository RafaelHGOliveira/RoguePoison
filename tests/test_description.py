# /// script
# requires-python = ">=3.10"
# ///
"""docs/curseforge.md is the CurseForge description. Checks that docs/curseforge.html, the copy
for the page's HTML editor, says the same words, and that no inline code holds < or >, which the
page shows as &lt; and &gt;. Run: uv run tests/test_description.py"""
import html
import re
import sys
from pathlib import Path

DOCS = Path(__file__).resolve().parent.parent / "docs"


def words(text):
    # A tag closing right before punctuation leaves a space there: "WeaponSwap</a>:".
    return re.sub(r"\s+([.,:;!?)])", r"\1", text).split()


def words_of_html(text):
    return words(html.unescape(re.sub(r"<[^>]+>", " ", text)))


def words_of_markdown(text):
    text = re.sub(r"(?m)^\|[-| :]+\|\s*$", " ", text)         # table separator rows
    text = re.sub(r"<[^>]+>", " ", text)                     # raw HTML (logo, buttons)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)     # [text](url)
    text = re.sub(r"(?m)^\s*(#+|-|\d+\.)\s+", " ", text)     # headings, list markers
    text = re.sub(r"[*`|]", " ", text)                       # emphasis, code, table cells
    return words(html.unescape(text))


def main():
    source = (DOCS / "curseforge.md").read_text(encoding="utf-8")
    failed = False
    for code in re.findall(r"`[^`\n]*[<>][^`\n]*`", source):
        print(f"docs/curseforge.md: {code} shows as &lt; &gt; on CurseForge; write YOUR_NAME, not <name>")
        failed = True
    copy = DOCS / "curseforge.html"
    if copy.exists():
        md, page = words_of_markdown(source), words_of_html(copy.read_text(encoding="utf-8"))
        if md != page:
            at = next((i for i, (a, b) in enumerate(zip(md, page)) if a != b), min(len(md), len(page)))
            print("docs/curseforge.html does not say what docs/curseforge.md says, from word", at)
            print("  md:  ", " ".join(md[max(0, at - 8):at + 12]))
            print("  html:", " ".join(page[max(0, at - 8):at + 12]))
            failed = True
    if failed:
        return 1
    print("DESCRIPTION OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
