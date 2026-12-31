import importlib.util
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
import zipfile

SOURCE = Path(__file__).resolve().parent.parent / "native-app/script/beta_release_notes.py"
spec = importlib.util.spec_from_file_location("beta_release_notes", SOURCE)
notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notes)


class BetaReleaseNotesCheck(unittest.TestCase):
    def setUp(self):
        area = tempfile.TemporaryDirectory()
        self.addCleanup(area.cleanup)
        self.root = Path(area.name)
        self.languages = {
            "zh-CN": ["修复边框动效。", "降低粒子开销。", "优化舰桥图片。"],
            "en": ["Fix border motion.", "Reduce particle cost.", "Improve bridge imagery."],
        }
        for language, filename in notes.CHANGELOGS.items():
            block = self.write_changelog(filename, language, self.languages[language])
            self.assertTrue(block.is_file())

    def write_changelog(self, filename, language, values):
        path = self.root / filename
        bullet_lines = "\n".join("- " + x for x in values)
        path.write_text(f"""# Changelog

### v1.6.1-beta.2

- Hidden technical changelog detail.

<!-- highlights-{language}:start -->
{bullet_lines}
<!-- highlights-{language}:end -->

### v1.6.1-beta.1

- Older release must not leak.
""", encoding="utf-8")
        return path

    def test_exact_version_has_reviewed_localized_public_and_legacy_sections(self):
        values = notes.read_highlights(self.root, "v1.6.1-beta.2")
        self.assertEqual(values, self.languages)
        body = notes.render_release_notes(values)
        self.assertNotIn("Older release", body)
        self.assertNotIn("Hidden technical", body)
        for language, title in notes.HEADINGS.items():
            expected = "\n".join("- " + x for x in self.languages[language])
            self.assertIn(f"## {title}\n\n{expected}\n\n## ", body)
            start_token = f"<!-- highlights-{language}:start -->"
            end_token = f"<!-- highlights-{language}:end -->"
            self.assertIn(f"{start_token}\n{expected}\n{end_token}", body)
        self.assertGreater(body.index("<details>"), body.index("## English"))

    def test_comment_markers_and_markdown_inside_reviewed_lines_are_rejected(self):
        for markup in ("**escaped**", "<!-- hidden -->", "[Release](https://example.test)", "`code`"):
            with self.subTest(markup=markup):
                self.write_changelog(notes.CHANGELOGS["en"], "en", [markup, "Other.", "Third."])
                with self.assertRaisesRegex(ValueError, "plain"):
                    notes.read_highlights(self.root, "v1.6.1-beta.2")

    def test_signed_source_must_match_offline_app_catalog(self):
        resource = self.root / "native-app/Resources"
        resource.mkdir(parents=True)
        catalog = resource / "native-locales.json"
        keys = {
            lang: {f"ui.update.highlights.1.6.1-beta.2.{i}": item for i, item in enumerate(rows, 1)}
            for lang, rows in self.languages.items()
        }
        catalog.write_text(json.dumps(keys), encoding="utf-8")
        notes.verify_offline_highlights(self.root, "v1.6.1-beta.2", self.languages)
        keys["zh-CN"]["ui.update.highlights.1.6.1-beta.2.1"] = "错"
        catalog.write_text(json.dumps(keys), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "bundled and published"):
            notes.verify_offline_highlights(self.root, "v1.6.1-beta.2", self.languages)

    def test_rejects_unguaranteed_linguistic_parity_and_ambiguous_headings(self):
        path = self.write_changelog(notes.CHANGELOGS["en"], "en", ["First.", "Second.", "Third.", "Extra."])
        with self.assertRaisesRegex(ValueError, "same"):
            notes.read_highlights(self.root, "v1.6.1-beta.2")
        text = path.read_text(encoding="utf-8")
        path.write_text(text + "\n### v1.6.1-beta.2\n", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "exactly one"):
            notes.read_highlights(self.root, "v1.6.1-beta.2")


    def test_public_beta_roundtrip_retains_history_and_rejects_invalid_packages(self):
        tag = "v1.8.0-beta.1"
        resources = self.root / "native-app/Resources"
        resources.mkdir(parents=True)
        keys = [f"ui.update.highlights.{tag[1:]}.{i}" for i in range(1, 4)]
        index = resources / notes.INDEX
        catalog = resources / notes.LOCALES
        entry = dict(release=dict(version=tag[1:], build=187, channel="beta"),
                     changes=[dict(key=k, kind=t, highlight=False)
                              for k, t in zip(keys, ("fixed", "compatibility", "important"))],
                     url=notes.RELEASE_URL + tag, date="2027-01-01")
        index.write_text(json.dumps([entry]))
        translations = {lang: dict(zip(keys, vals)) for lang, vals in self.languages.items()}
        catalog.write_text(json.dumps(translations))
        for lang, filename in notes.CHANGELOGS.items():
            path = self.root / filename
            path.write_text(("## Beta 测试版" if lang == "zh-CN" else "## Beta releases") +
                            "\n\n" + path.read_text())
        date, text = notes.indexed_highlights(self.root, tag, 187)
        notes.sync_changelogs(self.root, tag, date, text)
        for name in notes.CHANGELOGS.values():
            path = self.root / name
            path.write_text(path.read_text().replace("### v1.6.1", "Details.\n\n### v1.6.1"))
        before = [(self.root / n).read_bytes() for n in notes.CHANGELOGS.values()]
        notes.sync_changelogs(self.root, tag, date, text)
        self.assertEqual(before, [(self.root / n).read_bytes() for n in notes.CHANGELOGS.values()])
        self.assertEqual(notes.reviewed_highlights(tag, root=self.root, build=187), self.languages)
        notes.verify_body("Intro\n" + notes.render_release_notes(text) + "\nMore details", text)
        info = dict(HD2UpdateChannel="beta", HD2BetaReleaseVersion=tag[1:], CFBundleVersion="187",
                    CFBundleShortVersionString="1.8.0")
        app = "Example Beta.app"
        package = self.root / "beta.zip"
        for include in (True, False):
            with zipfile.ZipFile(package, "w") as zipped:
                zipped.writestr(app + "/Contents/Info.plist", plistlib.dumps(info))
                for path in [catalog, index] if include else [catalog]:
                    zipped.writestr(app + "/Contents/Resources/" + path.name, path.read_bytes())
            if include:
                notes.verify_packaged(self.root, tag, 187, [(package, app)])
            else:
                with self.assertRaisesRegex(ValueError, "missing"):
                    notes.verify_packaged(self.root, tag, 187, [(package, app)])
        index.write_text(json.dumps([dict(entry, date=None)]))
        self.assertEqual(notes.indexed_highlights(self.root, tag, 187, preview=True)[1], text)
        with self.assertRaisesRegex(ValueError, "date"):
            notes.reviewed_highlights(tag, root=self.root)
        for invalid in ([entry, entry], [], [dict(entry, date="2027-02-30")],
                        [dict(entry, url="https://example.org/")], [dict(entry, changes=[])]):
            index.write_text(json.dumps(invalid))
            with self.assertRaises(ValueError):
                notes.indexed_highlights(self.root, tag, 187)
        index.write_text(json.dumps([entry]))
        for lang, other in (("en", "zh-CN"), ("zh-CN", "en")):
            mixed = {**translations, lang: {**translations[lang], keys[0]: translations[other][keys[0]]}}
            catalog.write_text(json.dumps(mixed))
            with self.assertRaisesRegex(ValueError, "translations"):
                notes.indexed_highlights(self.root, tag, 187)
        translations["zh-CN"].pop(keys[-1])
        catalog.write_text(json.dumps(translations))
        with self.assertRaisesRegex(ValueError, "plain-text"):
            notes.reviewed_highlights(tag, root=self.root)

    def test_packager_reads_repository_notes_from_a_different_working_directory(self):
        # Run the same imported entry point the signing job uses. The Stable
        # packager's ROOT is native-app, not the repository notes directory.
        code = """
import sys
sys.path.insert(0, sys.argv[1])
import package_beta_components as packager
from pathlib import Path
_, version = next(line.split("=", 1) for line in
    (packager.ROOT / "Config/Updates.xcconfig").read_text().splitlines()
    if line.startswith("HD2_BETA_RELEASE_VERSION ="))
actual = packager.reviewed_highlights("v" + version.strip())
assert set(actual) == {"en", "zh-CN"}
assert all(3 <= len(group) <= 5 for group in actual.values())
"""
        subprocess.run([sys.executable, "-B", "-c", code, str(SOURCE.parent)],
                       cwd=self.root, check=True)
