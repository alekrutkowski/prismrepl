#!/usr/bin/env python3
"""Rebuild the installed text guide from the split user documentation."""
from pathlib import Path
import re
root = Path(__file__).resolve().parent.parent
version = re.search(r"^Version: (.+)$", (root / "DESCRIPTION").read_text(), re.M).group(1)
chapters = ["overview.md", "getting-started.md", "editing.md", "data-and-files.md",
            "help-and-settings.md", "development.md"]
parts = []
for chapter in chapters:
    text = (root / "docs" / chapter).read_text(encoding="utf-8")
    if chapter == "overview.md":
        text = text[text.index("## Capabilities at a glance"):text.index("## Actual renderer examples")]
    else:
        text = text[text.index("## "):]
    if chapter == "development.md":
        text = text[:text.index("## GitHub and CRAN development")]
    text = re.sub(r"\n\[Documentation index\].*\n", "\n", text)
    text = re.sub(r"\]\((?:[a-z-]+\.md)?(#[^)]+)\)", r"](\1)", text)
    text = text.replace("[validation record](../VALIDATION.md)", "validation record in the source repository")
    parts.append(text.strip())
new = (root / "docs" / "new-features.md").read_text(encoding="utf-8")
new = re.sub(r"\]\((?:[a-z-]+\.md)?(#[^)]+)\)", r"](\1)", new)
new = new.replace("[validation record](../VALIDATION.md)", "validation record in the source repository")
(root / "inst" / "doc" / "guide.md").write_text(
    f"# Prism REPL guide\n\nVersion {version}.\n\n" + "\n\n".join(parts) + "\n\n" + new, encoding="utf-8")
