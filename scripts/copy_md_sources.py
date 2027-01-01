#!/usr/bin/env python3
"""
copy_md_sources.py

Quarto post-render script. Publishes each rendered post's source next to its
HTML as `index.md`, so the download button (posts/_download-button.html) can
offer a markdown version of the post:

    posts/<slug>/index.qmd  ->  docs/posts/<slug>/index.md

Only .qmd posts are copied; posts authored as .ipynb have no markdown source,
and the button hides its .md option when index.md is missing.
"""

from __future__ import annotations
import os
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUTPUT_DIR = ROOT / "docs"


def rendered_post_dirs() -> set[Path]:
    """Post directories (relative to the project root) rendered in this pass."""
    files = os.environ.get("QUARTO_PROJECT_OUTPUT_FILES", "").splitlines()
    dirs = set()
    for f in files:
        try:
            rel = Path(f).resolve().relative_to(OUTPUT_DIR)
        except ValueError:
            continue
        if rel.parts[:1] == ("posts",) and rel.name == "index.html":
            dirs.add(rel.parent)
    return dirs


def main() -> None:
    copied = 0
    for post_dir in sorted(rendered_post_dirs()):
        src = ROOT / post_dir / "index.qmd"
        if src.is_file():
            shutil.copyfile(src, OUTPUT_DIR / post_dir / "index.md")
            copied += 1
    print(f"copy_md_sources: published {copied} markdown source(s).")


if __name__ == "__main__":
    main()
