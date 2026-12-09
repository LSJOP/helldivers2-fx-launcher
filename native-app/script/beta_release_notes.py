#!/usr/bin/env python3
"""Produce one reviewed Beta summary for the signed manifest and GitHub Release."""
import argparse
import json
from pathlib import Path
import re


CHANGELOGS = {"zh-CN": "CHANGELOG.zh-CN.md", "en": "CHANGELOG.md"}
HEADINGS = {"zh-CN": "简体中文", "en": "English"}
ROOT = Path(__file__).resolve().parents[2]
PLAIN_SYNTAX = re.compile(r'[\x00-\x1f\x7f`*<>|\[\]\\]|__|~~|&(?:#\w+|\w+);')


def read_highlights(root, tag):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*", tag):
        raise ValueError("Expected an exact Beta tag")
    heading = re.compile(r"(?m)^### " + re.escape(tag) + r"[ \t]*$")
    result = {}
    for language, filename in CHANGELOGS.items():
        book = (root / filename).read_text(encoding="utf-8")
        matches = list(heading.finditer(book))
        if len(matches) != 1:
            raise ValueError(f"{filename}: expected exactly one {tag} section")
        section = re.split(r"(?m)^#{1,3} ", book[matches[0].end():], maxsplit=1)[0]
        start, end = markers(language)
        if section.count(start) != 1 or section.count(end) != 1:
            raise ValueError(f"{filename}: expected one reviewed {language} highlight block")
        annotated = section.split(start, maxsplit=1)[1].split(end, maxsplit=1)
        if len(annotated) != 2:
            raise ValueError(f"{filename}: release highlight markers are out of order")
        rows = [line.strip() for line in annotated[0].splitlines() if line.strip()]
        if not 3 <= len(rows) <= 5:
            raise ValueError(f"{filename}: use three to five short player-facing highlights")
        if any(not row.startswith("- ") or not 1 <= len(row[2:]) <= 240
               or row[2:] != row[2:].strip() or PLAIN_SYNTAX.search(row[2:]) for row in rows):
            raise ValueError(f"{filename}: each reviewed highlight must be a plain-text bullet")
        result[language] = [row[2:] for row in rows]
        if len(set(result[language])) != len(rows):
            raise ValueError(f"{filename}: duplicate highlights")
    if len({len(rows) for rows in result.values()}) != 1:
        raise ValueError("English and Simplified Chinese must summarize the same number of changes")
    return result


def verify_offline_highlights(root, tag, highlights):
    catalogs = json.loads((root / "native-app/Resources/native-locales.json").read_bytes())
    prefix = f"ui.update.highlights.{tag[1:]}."
    for language, items in highlights.items():
        source = catalogs.get(language, {})
        keys = sorted(key for key in source if key.startswith(prefix))
        if keys != [prefix + str(i) for i in range(1, len(items) + 1)] or [source[key] for key in keys] != items:
            raise ValueError(f"{language}: bundled and published highlights differ for {tag}")


def reviewed_highlights(tag):
    """Read and check the independently reviewed text from the Git checkout."""
    highlights = read_highlights(ROOT, tag)
    verify_offline_highlights(ROOT, tag, highlights)
    return highlights


def markers(language):
    return f"<!-- highlights-{language}:start -->", f"<!-- highlights-{language}:end -->"


def bullets(items):
    return "\n".join("- " + item for item in items)


def render_release_notes(highlights):
    # Older reminders extract unrendered text after a language H2. Keep comments
    # and steps outside these sections. Older inline summaries still use exact
    # annotations; keep them in a collapsed section below the visible bullets.
    sections = [f"## {title}\n\n{bullets(highlights[language])}" for language, title in HEADINGS.items()]
    compatibility = []
    for language in HEADINGS:
        start, end = markers(language)
        compatibility.append(f"{start}\n{bullets(highlights[language])}\n{end}")
    sections.append("\n\n".join([
        "## Release verification / 发布验证",
        "<details>\n<summary>Release summaries for older launchers / 旧版启动器兼容摘要</summary>",
        "\n\n".join(compatibility),
        "</details>",
    ]))
    return "\n\n".join(sections) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("manifest", type=Path, help="Verified signed manifest to match")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    highlights = reviewed_highlights(args.tag)
    manifest = json.loads(args.manifest.read_bytes())
    if manifest.get("releaseHighlights") != highlights:
        raise SystemExit("Signed manifest and reviewed release highlights disagree")
    args.output.write_text(render_release_notes(highlights), encoding="utf-8")


if __name__ == "__main__":
    main()
