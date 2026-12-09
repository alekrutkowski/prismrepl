#!/usr/bin/env python3
"""Offline guard for documentation links, acknowledgments, commands and guide freshness."""
from collections import Counter
from pathlib import Path
import re
import runpy
import unittest
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parent.parent
sync = runpy.run_path(str(ROOT / "tools/sync-guide.py"))
archive = runpy.run_path(str(ROOT / "tools/check-source-archive.py"))
GUIDE = ROOT / "inst/prismrepl-guide/guide.md"
CREDITS = "## Licence, author and acknowledgments"
DOCS = [ROOT / f for f in ("README.md", "CONTRIBUTING.md", "RELEASE.md", "SECURITY.md",
                           "cran-comments.md", "tools/manual-terminal-checklist.md", "tools/figures/README.md")]
DOCS += sorted((ROOT / "docs").glob("*.md")) + [GUIDE]
LINK = re.compile(r"\]\(([^\s)]+)\)")


def prose(text):
    """Ignore fenced code blocks (commands and example paths are not links)."""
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
            yield line


def check_links(path):
    errors = []
    for line in prose(path.read_text(encoding="utf-8")):
        for match in LINK.finditer(line):
            target = match[1]
            url = urlsplit(target)
            if url.scheme or url.netloc:
                continue
            dest = (path.parent / unquote(url.path)).resolve() if url.path else path.resolve()
            if not dest.exists():
                errors.append(f"missing target {target}")
                continue
            if url.fragment and dest.suffix.lower() == ".md":
                anchors = set()
                counts = Counter()
                for anchor, _ in sync["headings"](dest.read_text(encoding="utf-8")):
                    n = counts[anchor]
                    anchors.add(f"{anchor}-{n}" if n else anchor)
                    counts[anchor] += 1
                if unquote(url.fragment) not in anchors:
                    errors.append(f"missing heading {target}")
            if path == GUIDE and url.path:
                errors.append(f"installed guide must not reference another local file: {target}")
    return errors


class DocumentationChecks(unittest.TestCase):
    def test_local_links_and_headings(self):
        for path in DOCS:
            with self.subTest(path=path.relative_to(ROOT)):
                self.assertEqual(check_links(path), [])

    def test_required_acknowledgment_section(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("docs/development.md#licence-author-and-acknowledgments", readme)
        for path in (ROOT / "docs/development.md", GUIDE):
            text = path.read_text(encoding="utf-8")
            self.assertIn(CREDITS, text)
            section = text.split(CREDITS, 1)[1]
            for name in ("Alek Rutkowski", "Julia", "radian", "searcher", "wl-clipboard",
                         "xclip", "xsel", "GitHub Actions", "Pillow", "DejaVu", "ps", "pkgload"):
                self.assertIn(name, section)

    def test_direct_dependency_credits(self):
        fields = archive["description_fields"]((ROOT / "DESCRIPTION").read_text(encoding="utf-8"))
        declared = set()
        for field in ("Depends", "Imports", "Suggests", "Enhances", "LinkingTo"):
            for entry in fields.get(field, "").split(","):
                match = re.match(r"\s*([A-Za-z][A-Za-z0-9.]*)", entry)
                if match:
                    declared.add(match[1])
        for path in (ROOT / "docs/development.md", GUIDE):
            section = path.read_text(encoding="utf-8").split(CREDITS, 1)[1]
            # The R components and stringi/ICU are intentionally grouped in one row.
            rows = {line.split("|")[1].strip() for line in section.splitlines() if line.startswith("|")}
            credited = set()
            for row in rows:
                if row.startswith("R base/"):
                    credited.update(row[2:].split("/"))
                    credited.add("R")
                else:
                    credited.add(row.split(" / ")[0])
            self.assertFalse(declared - credited, f"Uncredited dependencies: {declared - credited}")

    def test_builtin_command_reference(self):
        source = (ROOT / "R/commands.R").read_text(encoding="utf-8")
        registry = dict(re.findall(r'^\s*c\("([a-z]+)", ":[^"\n]+", "([a-z]+)"', source, re.M))
        editing = (ROOT / "docs/editing.md").read_text(encoding="utf-8")
        rows = re.findall(r'^\|\s*`:(\w+)[^`]*`\s*\|\s*`:(\w+)`', editing, re.M)
        self.assertEqual(len(rows), len(dict(rows)))
        self.assertEqual(dict(rows), registry)
        self.assertIn(f"{len(registry)} built-in commands", editing)

    def test_installed_guide_is_current(self):
        self.assertEqual(GUIDE.read_text(encoding="utf-8"), sync["render_guide"]())

    def test_installed_guide_location(self):
        # pkgbuild may delete inst/doc before running R CMD build. All
        # generators, readers and archive guards must agree on the new path.
        self.assertEqual(GUIDE, ROOT / archive["GUIDE_PATH"])
        self.assertEqual(GUIDE, sync["GUIDE"])
        self.assertNotIn(ROOT / "inst/doc", GUIDE.parents)
        self.assertIn('system.file("prismrepl-guide", "guide.md",',
                      (ROOT / "README.md").read_text(encoding="utf-8"))
        self.assertIn("^inst/doc/guide\\.md$", (ROOT / ".Rbuildignore").read_text(encoding="utf-8"))

    def test_current_version_examples(self):
        version = archive["description_fields"]((ROOT / "DESCRIPTION").read_text(encoding="utf-8"))["Version"]
        self.assertIn(f"Development version **{version}**", (ROOT / "README.md").read_text(encoding="utf-8"))
        for filename in ("docs/getting-started.md", "docs/development.md", "docs/testing.md", "RELEASE.md", "CONTRIBUTING.md"):
            text = (ROOT / filename).read_text(encoding="utf-8")
            for found in re.findall(r"prismrepl_(\d+\.\d+\.\d+(?:\.\d+)?)\.tar\.gz", text):
                if filename == "docs/testing.md" and found == "0.6.10":
                    continue  # intentionally retained historical performance baseline
                self.assertEqual(found, version, f"Stale archive example in {filename}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
