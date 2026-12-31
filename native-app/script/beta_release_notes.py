#!/usr/bin/env python3
"""Render and verify the offline, changelog and GitHub summaries for both channels."""
import argparse
import datetime
import json
from pathlib import Path
import plistlib
import re
import zipfile


CHANGELOGS = {"zh-CN": "CHANGELOG.zh-CN.md", "en": "CHANGELOG.md"}
HEADINGS = {"zh-CN": "简体中文", "en": "English"}
ROOT = Path(__file__).resolve().parents[2]
INDEX = "release-notes-v1.json"
LOCALES = "native-locales.json"
RELEASE_URL = "https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/"
KINDS = {"new", "improved", "fixed", "compatibility", "important"}
TAG = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-beta\.[1-9][0-9]*)?")
PLAIN_SYNTAX = re.compile(r'[\x00-\x1f\x7f`*<>|\[\]\\]|__|~~|&(?:#\w+|\w+);')


def indexed(tag):
    match = TAG.fullmatch(tag)
    if not match:
        raise ValueError("Expected an exact Stable or Beta tag")
    return tuple(int(value) for value in match.groups()[:3]) >= (1, 8, 0)


def section_heading(tag):
    if not TAG.fullmatch(tag):
        raise ValueError("Invalid release tag")
    suffix = "" if "-beta." in tag else r"[ \t]+[—-][ \t]+(\d{4}-\d{2}-\d{2})"
    return re.compile(r"(?m)^### " + re.escape(tag) + suffix + r"[ \t]*$")


def plain(items):
    if not 3 <= len(items) <= 5:
        raise ValueError("Use three to five short player-facing highlights")
    if any(not isinstance(item, str) or not 1 <= len(item) <= 240 or item != item.strip()
           or PLAIN_SYNTAX.search(item) for item in items):
        raise ValueError("Each reviewed highlight must be a plain-text bullet")
    if len(set(items)) != len(items):
        raise ValueError("Duplicate highlights")


def read_highlights(root, tag, date=None):
    heading = section_heading(tag)
    result = {}
    for language, filename in CHANGELOGS.items():
        book = (root / filename).read_text(encoding="utf-8")
        matches = list(heading.finditer(book))
        if len(matches) != 1:
            raise ValueError(f"{filename}: expected exactly one {tag} section")
        if date and "-beta." not in tag and matches[0][1] != date:
            raise ValueError(f"{filename}: release date differs from {INDEX}")
        section = re.split(r"(?m)^#{1,3} ", book[matches[0].end():], maxsplit=1)[0]
        start, end = markers(language)
        if section.count(start) != 1 or section.count(end) != 1:
            raise ValueError(f"{filename}: expected one reviewed {language} highlight block")
        annotated = section.split(start, maxsplit=1)[1].split(end, maxsplit=1)
        if len(annotated) != 2:
            raise ValueError(f"{filename}: release highlight markers are out of order")
        rows = [line.strip() for line in annotated[0].splitlines() if line.strip()]
        if any(not row.startswith("- ") for row in rows):
            raise ValueError(f"{filename}: each reviewed highlight must be a plain-text bullet")
        result[language] = [row[2:] for row in rows]
        plain(result[language])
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


def indexed_highlights(root, tag, build=None, *, preview=False):
    resources = root / "native-app/Resources"
    raw = (resources / INDEX).read_bytes()
    if len(raw) >= 2_097_152:
        raise ValueError("Release index exceeds the app's offline size limit")
    entries = json.loads(raw)
    catalogs = json.loads((resources / LOCALES).read_bytes())
    seen = set()
    selected = None
    for note in entries:
        release = note["release"]
        current = "v" + release["version"]
        channel = "beta" if "-beta." in current else "stable"
        if (not TAG.fullmatch(current) or current in seen or release["channel"] != channel
                or type(release["build"]) is not int or not 0 < release["build"] <= 2**63 - 1
                or note["url"] != RELEASE_URL + current):
            raise ValueError(f"Invalid or duplicate release identity for {current}")
        seen.add(current)
        date = note["date"]
        if date is not None:
            if not isinstance(date, str) or datetime.date.fromisoformat(date).isoformat() != date:
                raise ValueError(f"Invalid release date for {current}")
        changes = note["changes"]
        prefix = f"ui.update.highlights.{current[1:]}."
        if not changes or any(c["key"] != prefix + str(i) or c["kind"] not in KINDS
                              or type(c["highlight"]) is not bool for i, c in enumerate(changes, 1)):
            raise ValueError(f"Invalid change list for {current}")
        text = {lang: [catalogs[lang].get(c["key"]) for c in changes] for lang in HEADINGS}
        for rows in text.values():
            plain(rows)
        if indexed(current) and any(
                zh == en or not re.search(r"[\u3400-\u9fff]", zh)
                or not re.search("[A-Za-z]", en) or re.search(r"[\u3400-\u9fff]", en)
                for zh, en in zip(text["zh-CN"], text["en"])):
            raise ValueError(f"Missing or mixed Chinese and English translations for {current}")
        if current == tag:
            if (not preview and date is None) or (build is not None and release["build"] != build):
                raise ValueError(f"{tag}: missing publication date or mismatched build")
            selected = date, text
    if not selected:
        raise ValueError(f"Missing {tag} in {INDEX}")
    verify_offline_highlights(root, tag, selected[1])
    return selected


def reviewed_highlights(tag, *, root=ROOT, build=None):
    if indexed(tag):
        date, text = indexed_highlights(root, tag, build)
        if read_highlights(root, tag, date) != text:
            raise ValueError(f"Changelog and bundled highlights differ for {tag}")
        return text
    highlights = read_highlights(root, tag)
    verify_offline_highlights(root, tag, highlights)
    return highlights


def sync_changelogs(root, tag, date, text):
    """Update only the matching summary. Leave technical notes and history intact."""
    beta = "-beta." in tag
    anchors = {"en": "Beta releases" if beta else "Releases",
               "zh-CN": "Beta 测试版" if beta else "正式发布"}
    pending = {}
    for lang, filename in CHANGELOGS.items():
        path = root / filename
        book = path.read_text(encoding="utf-8")
        heading = f"### {tag}" + ("" if beta else f" — {date}")
        start, end = markers(lang)
        block = f"{start}\n{bullets(text[lang])}\n{end}"
        old = list(re.finditer(r"(?m)^### " + re.escape(tag) + r"(?=[ \t]|$).*$", book))
        if len(old) > 1:
            raise ValueError(f"{filename}: duplicate {tag} headings")
        if old:
            section = re.split(r"(?m)^#{1,3} ", book[old[0].end():], maxsplit=1)[0]
            if start in section or end in section:
                if (section.count(start) != 1 or section.count(end) != 1
                        or section.index(end) < section.index(start)):
                    raise ValueError(f"{filename}: malformed highlight block")
                updated = section[:section.index(start)] + block + section[section.index(end) + len(end):]
            else:
                updated = "\n\n" + block + "\n\n" + section.lstrip()
            pending[path] = book[:old[0].start()] + heading + updated + book[old[0].end() + len(section):]
        else:
            anchor = "## " + anchors[lang] + "\n"
            if book.splitlines().count(anchor.rstrip()) != 1:
                raise ValueError(f"{filename}: missing or duplicate release section")
            pending[path] = book.replace(anchor, f"{anchor}\n{heading}\n\n{block}\n", 1)
    for path, updated in pending.items():
        path.write_text(updated, encoding="utf-8")


def verify_body(body, highlights):
    # Compare the visible text as well as the legacy markers. Extra release
    # details belong outside this generated fragment.
    fragment = render_release_notes(highlights).strip()
    normalized = (body or "").replace("\r\n", "\n").strip()
    if ("\n" + fragment + "\n" not in "\n" + normalized + "\n"
            or any(normalized.count(marker) != 1 for lang in HEADINGS for marker in markers(lang))
            or any(normalized.splitlines().count("## " + title) != 1 for title in HEADINGS.values())):
        raise ValueError("GitHub Release and bundled summary differ")


def verify_packaged(root, tag, build, archives):
    beta = "-beta." in tag
    expected = {name: (root / "native-app/Resources" / name).read_bytes() for name in (INDEX, LOCALES)}
    for path, app in archives:
        with zipfile.ZipFile(path) as archive:
            def read(relative, limit):
                members = [m for m in archive.infolist() if m.filename == app + "/Contents/" + relative]
                if len(members) != 1 or members[0].file_size > limit:
                    raise ValueError(f"{path.name}: missing, oversized or duplicate {relative}")
                return archive.read(members[0])
            info = plistlib.loads(read("Info.plist", 1_048_576))
            if (info.get("HD2UpdateChannel") != ("beta" if beta else "stable")
                    or info.get("CFBundleVersion") != str(build)
                    or info.get("CFBundleShortVersionString") != tag[1:].split("-")[0]
                    or (beta and info.get("HD2BetaReleaseVersion") != tag[1:])):
                raise ValueError(f"{path.name}: packaged release identity mismatch")
            for name, source in expected.items():
                if read("Resources/" + name, len(source)) != source:
                    raise ValueError(f"{path.name}: stale {name}")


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
    parser.add_argument("manifest", type=Path, nargs="?", help="Verified signed Beta manifest to match")
    parser.add_argument("output", type=Path, nargs="?")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--preview", type=Path, help="Render a draft without editing the changelogs")
    action.add_argument("--prepare", type=Path, help="Update both changelogs and render GitHub release text")
    action.add_argument("--check-body", type=Path, help="Verify a GitHub Release body")
    args = parser.parse_args()
    if args.prepare or args.preview or args.check_body:
        if args.manifest or args.output:
            parser.error("Use only one release action")
        if args.check_body:
            verify_body(args.check_body.read_text(encoding="utf-8"), reviewed_highlights(args.tag))
            return
        config = (ROOT / "native-app/Config/Updates.xcconfig").read_text()
        field = "HD2_BETA_RELEASE_VERSION" if "-beta." in args.tag else "MARKETING_VERSION"
        build = re.findall(r"(?m)^CURRENT_PROJECT_VERSION = ([0-9]+)$", config)
        if (not indexed(args.tag) or len(build) != 1
                or re.findall(rf"(?m)^{field} = (\S+)$", config) != [args.tag[1:]]):
            parser.error("Expected the configured release tag and build")
        date, text = indexed_highlights(ROOT, args.tag, int(build[0]), preview=bool(args.preview))
        if args.prepare:
            sync_changelogs(ROOT, args.tag, date, text)
            reviewed_highlights(args.tag, build=int(build[0]))
        (args.prepare or args.preview).write_text(render_release_notes(text), encoding="utf-8")
        return
    if not args.manifest or not args.output:
        parser.error("Expected a Beta manifest and output file")
    highlights = reviewed_highlights(args.tag)
    manifest = json.loads(args.manifest.read_bytes())
    if manifest.get("releaseHighlights") != highlights:
        raise SystemExit("Signed manifest and reviewed release highlights disagree")
    args.output.write_text(render_release_notes(highlights), encoding="utf-8")


if __name__ == "__main__":
    main()
