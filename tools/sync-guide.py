#!/usr/bin/env python3
"""Rebuild (or check) the installed guide from the split user documentation."""
import argparse
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
REPOSITORY = "https://github.com/alekrutkowski/prismrepl/blob/main/"
# Keep this non-vignette asset outside inst/doc, which pkgbuild may delete.
GUIDE = ROOT / "inst/prismrepl-guide/guide.md"
CHAPTERS = ("overview.md", "getting-started.md", "editing.md", "data-and-files.md",
            "help-and-settings.md", "development.md", "new-features.md")
LINK = re.compile(r"\]\(([^\s)]+)\)")


def slug(heading):
    """GitHub-style heading ID for the headings used in these guides."""
    return re.sub(r"[^\w\- ]", "", heading.lower()).replace(" ", "-")


def headings(text):
    """Read Markdown headings outside fenced code blocks."""
    result = []
    fence = None
    for line in text.splitlines():
        marker = re.match(r"^\s*(`{3,}|~{3,})", line)
        if marker:
            if fence is None:
                fence = marker[1][0]
            elif fence == marker[1][0]:
                fence = None
            continue
        if fence is None:
            match = re.match(r"^#{1,6}\s+(.+?)\s*#*\s*$", line)
            if match:
                result.append((slug(match[1]), match[1]))
    return result


def chapter_text(name):
    text = (ROOT / "docs" / name).read_text(encoding="utf-8")
    if name == "overview.md":
        text = text[text.index("## Capabilities at a glance"):text.index("## Actual renderer examples")]
    elif name == "development.md":
        text = (text[text.index("## Compatibility and practical limits"):text.index("## GitHub and CRAN development")]
                + text[text.index("## Licence, author and acknowledgments"):])
    else:
        text = text[text.index("## "):]
    return re.sub(r"^\[Documentation index\].*$", "", text, flags=re.M).strip()


def render_guide():
    version = re.search(r"^Version: (.+)$", (ROOT / "DESCRIPTION").read_text(), re.M)[1]
    chapters = {name: chapter_text(name) for name in CHAPTERS}
    anchors = {name: {anchor for anchor, _ in headings(text)} for name, text in chapters.items()}
    first = {name: headings(text)[0][0] for name, text in chapters.items()}

    def rewrite(name, text):
        def replace(match):
            target = match[1]
            if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target):
                return match[0]
            path, _, fragment = target.partition("#")
            target_path = (ROOT / "docs" / (path or name)).resolve()
            relative = target_path.relative_to(ROOT).as_posix()
            dest = target_path.name
            if relative == f"docs/{dest}" and dest in chapters:
                if not fragment:
                    return f"](#{first[dest]})"
                if fragment in anchors[dest]:
                    return f"](#{fragment})"
            # Repository-only files and omitted developer sections are not installed.
            return f"]({REPOSITORY}{relative}{'#' + fragment if fragment else ''})"
        return LINK.sub(replace, text)

    toc = []
    for name in CHAPTERS:
        title = headings(chapters[name])[0][1]
        if name == "new-features.md":
            title = "Numbered recall, editing, import, table and model reference"
        toc.append(f"- [{title}](#{first[name]})")
    toc.append("- [Licence, author and acknowledgments](#licence-author-and-acknowledgments)")
    parts = [rewrite(name, text) for name, text in chapters.items()]
    return (f"# Prism REPL guide\n\nVersion {version}.\n\n"
            "Generated from the repository documentation. Developer-only links open the source repository.\n\n"
            "## Contents\n\n" + "\n".join(toc) + "\n\n" + "\n\n".join(parts) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Fail if the installed guide differs; do not write files")
    args = parser.parse_args()
    expected = render_guide()
    if args.check:
        if GUIDE.read_text(encoding="utf-8") != expected:
            parser.exit(1, "Installed guide is stale; run python3 tools/sync-guide.py\n")
        print("PASS: installed guide matches documentation")
    else:
        GUIDE.parent.mkdir(parents=True, exist_ok=True)
        GUIDE.write_text(expected, encoding="utf-8")


if __name__ == "__main__":
    main()
