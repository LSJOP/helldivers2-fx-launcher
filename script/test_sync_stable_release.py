#!/usr/bin/env python3
import hashlib
import json
from pathlib import Path
import plistlib
import re
import tempfile
import unittest
import sys
from unittest.mock import patch
import zipfile
import sync_stable_release as sync

class StableReleaseChecks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.tag = "v9.1.0"
        self.commit = "a" * 40
        self.archive = f"HD2FXNative-{self.tag}-arm64.zip"
        self.dmg = f"HELLDIVERS2-FX-Launcher-{self.tag}-arm64.dmg"
        plist = dict(CFBundleShortVersionString="9.1.0", CFBundleVersion="123", HD2UpdateChannel="stable",
                     CFBundleIdentifier="com.lsjop.helldivers2fx.native.phase1", SUPublicEDKey="public-key")
        self.text = {"en": ["New.", "Improved.", "Fixed."], "zh-CN": ["新增。", "优化。", "修复。"]}
        keys = [f"ui.update.highlights.9.1.0.{i}" for i in range(1, 4)]
        self.entry = dict(release=dict(version="9.1.0", channel="stable", build=123), date="2026-11-15",
                          url=sync.notes.RELEASE_URL + self.tag,
                          changes=[dict(key=k, kind=t, highlight=True)
                                   for k, t in zip(keys, ("new", "improved", "fixed"))])
        self.resources = {
            sync.notes.INDEX: json.dumps([self.entry]).encode(),
            sync.notes.LOCALES: json.dumps({k: dict(zip(keys, v)) for k, v in self.text.items()}).encode()
        }
        tagged = patch.object(sync.subprocess, "check_output",
                              side_effect=lambda args, **_: self.resources[Path(args[-1]).name])
        tagged.start()
        self.addCleanup(tagged.stop)
        plist.update(CFBundleName=sync.PRODUCT, CFBundleDisplayName=sync.PRODUCT, CFBundleExecutable=sync.PRODUCT)
        primary, core = sync.stable_zip(self.tag), sync.stable_zip(self.tag, core=True)
        for name in (primary, core, self.archive):
            app = sync.LEGACY_ROOT if name == self.archive else sync.APP
            with zipfile.ZipFile(self.root / name, "w") as archive:
                archive.writestr(app + "/Contents/Info.plist", plistlib.dumps(plist))
                for key, data in self.resources.items():
                    archive.writestr(app + "/Contents/Resources/" + key, data)
        (self.root / self.dmg).write_bytes(b"test dmg")
        manifest = dict(schema=2, platform="macOS", architecture="arm64", version="9.1.0", build=123, sourceCommit=self.commit, channel="stable",
                        bundleID=plist["CFBundleIdentifier"], archive=self.archive,
                        length=(self.root / self.archive).stat().st_size,
                        sha256=hashlib.sha256((self.root / self.archive).read_bytes()).hexdigest(),
                        archiveEdSignature="AA==")
        (self.root / "update-manifest.json").write_text(json.dumps(manifest))
        (self.root / "update-manifest.sig").write_text("AA==")
        stem = sync.component_stem(self.tag)
        target = dict(manifest, schema=3, archive=primary, length=(self.root / primary).stat().st_size,
                      sha256=sync.sha256_file(self.root / primary))
        del target["archiveEdSignature"]
        size = len(plistlib.dumps(plist)) + sum(map(len, self.resources.values()))
        target["components"] = dict(protocolVersion=1, minimumBaseBuild=12, targetBytes=size,
                                    targetTreeSHA256="b" * 64, modules=[],
                                    core=dict(url=f"{sync.BASE}/download/{self.tag}/{core}",
                                              sha256=sync.sha256_file(self.root / core),
                                              length=(self.root / core).stat().st_size, expandedBytes=size))
        (self.root / (stem + ".json")).write_text(json.dumps(target))
        (self.root / (stem + ".sig")).write_text("AA==")
        (self.root / "SHA256SUMS.txt").write_text("".join(
            hashlib.sha256((self.root / name).read_bytes()).hexdigest() + "  " + name + "\n"
            for name in (self.archive, self.dmg, primary, core)))
        names = [self.archive, self.dmg, "SHA256SUMS.txt", "update-manifest.json", "update-manifest.sig"]
        names.extend([primary, core, stem + ".json", stem + ".sig"])
        self.release = dict(tag_name=self.tag, prerelease=False, draft=False, assets=[
            dict(name=n, state="uploaded", size=(self.root/n).stat().st_size,
                 digest="sha256:" + hashlib.sha256((self.root/n).read_bytes()).hexdigest(),
                 browser_download_url=f"{sync.BASE}/download/{self.tag}/{n}") for n in names])
        for name in ("CHANGELOG.md", "CHANGELOG.zh-CN.md"):
            (self.root / name).write_text("### v9.1.0 — 2026-11-15\n")
        sync.notes.sync_changelogs(self.root, self.tag, self.entry["date"], self.text)
        self.release["body"] = sync.notes.render_release_notes(self.text) + "\n## More details\n\nBuild notes"
        self.root_patch = patch.object(sync, "ROOT", self.root)
        self.root_patch.start()
        self.addCleanup(self.root_patch.stop)
        self.run_patch = patch.object(sync, "run", side_effect=self.command)
        self.run_patch.start()
        self.addCleanup(self.run_patch.stop)

    def command(self, *args):
        if args[0:2] == ("git", "rev-parse"):
            return self.commit
        if args[0:2] == ("git", "show"):
            return ('MARKETING_VERSION = "9.1.0"; CURRENT_PROJECT_VERSION = "123";'
                    if args[2].endswith(".pbxproj") else "HD2_UPDATE_PUBLIC_KEY = public-key")
        if args[0] == "swift":
            return ""
        raise AssertionError(args)

    def test_no_old_component_selector_on_product_name_releases(self):
        self.release["assets"].append({"name": "update-manifest-v3.sig"})
        with self.assertRaisesRegex(ValueError, "incompatible"):
            sync.validate_release(self.release, self.root)

    def test_canonical_bundle_rejects_executable_regression_and_migration_flag(self):
        info = dict(CFBundleName=sync.PRODUCT, CFBundleDisplayName=sync.PRODUCT, CFBundleExecutable=sync.PRODUCT)
        for bad in ({"CFBundleExecutable": "HD2FXNative"}, {"HD2LegacyNameMigration": False},
                    {"CFBundleName": "HD2FXNative"}, {"CFBundleDisplayName": "HD2FXNative"}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                sync.require_names(dict(info, **bad))

    def test_valid_release(self):
        self.assertEqual(sync.validate_release(self.release, self.root), ("9.1.0", "123", self.dmg))

    def test_public_body_must_match_even_if_hidden_compatibility_summary_is_right(self):
        self.release["body"] = self.release["body"].replace("- New.", "- Wrong.", 1)
        with self.assertRaisesRegex(ValueError, "GitHub"):
            sync.validate_release(self.release, self.root)

    def test_different_offline_bytes_from_tag_are_rejected(self):
        self.resources[sync.notes.LOCALES] += b"\n"
        with self.assertRaisesRegex(ValueError, "stale"):
            sync.validate_release(self.release, self.root)

    def test_public_release_cannot_use_an_internal_or_other_channel_record(self):
        for change in ({"channel": "beta"}, {"build": 124}, {"version": "9.1.1"}):
            note = dict(self.entry, release=dict(self.entry["release"], **change))
            self.resources[sync.notes.INDEX] = json.dumps([note]).encode()
            with self.subTest(change=change), self.assertRaises(ValueError):
                sync.validate_release(self.release, self.root)

    def test_draft_placeholder_urls_are_only_allowed_before_publication(self):
        self.release["assets"][0]["browser_download_url"] = f"{sync.BASE}/download/untagged-fixture/{self.archive}"
        with self.assertRaises(ValueError):
            sync.validate_release(self.release, self.root)
        self.release["draft"] = True
        self.assertEqual(sync.validate_release(self.release, self.root), ("9.1.0", "123", self.dmg))

    def test_changelog_dates_must_agree(self):
        (self.root / "CHANGELOG.zh-CN.md").write_text("### v9.1.0 — 2026-11-16\n")
        with self.assertRaises(ValueError):
            sync.validate_release(self.release, self.root)

    def test_prerelease_cannot_sync_stable(self):
        self.release["prerelease"] = True
        with self.assertRaises(ValueError):
            sync.validate_release(self.release, self.root)

    def test_missing_asset_is_rejected(self):
        self.release["assets"].pop()
        with self.assertRaises(ValueError):
            sync.validate_release(self.release, self.root)

    def test_tampered_asset_is_rejected(self):
        (self.root/self.dmg).write_bytes(b"modified")
        with self.assertRaises(ValueError):
            sync.validate_release(self.release, self.root)

    def test_draft_gate_keeps_current_readme_unchanged(self):
        source = Path(__file__).resolve().parents[1]
        originals = {}
        for name in ("README.md", "README.zh-CN.md"):
            originals[name] = (source / name).read_text()
            (self.root / name).write_text(originals[name])
        draft = dict(self.release, draft=True, published_at=None)
        with patch.object(sys, "argv", ["sync", "--tag", self.tag, "--assets-dir", str(self.root)]), \
             patch.object(sync, "release_for", return_value=draft), \
             patch.object(sync, "validate_release", return_value=("9.1.0", "123", self.dmg)), \
             patch.object(sync.subprocess, "run"):
            sync.main()
        for name, content in originals.items():
            self.assertEqual((self.root / name).read_text(), content)

    def test_readme_sync_is_scoped_and_idempotent(self):
        for name in ("README.md", "README.zh-CN.md"):
            with self.subTest(name=name):
                doc = (Path(__file__).resolve().parents[1] / name).read_text()
                original = sync.updated_readme(doc, "9.1.0", "123", self.dmg, self.commit)
                self.assertIn("Stable Release · v9.1.0", original)
                self.assertEqual(original.count(f"/download/v9.1.0/{self.dmg}"), 1)
                self.assertEqual(sync.updated_readme(original, "9.1.0", "123", self.dmg, self.commit), original)
                version = re.search(r"Stable Release · v([0-9.]+)", doc)[1]
                build, commit = re.search(r"`([0-9]+)` · .*?/commit/([a-f0-9]{40})", doc).groups()
                restore = sync.updated_readme(original, version, build,
                                             sync.dmg_name(f"v{version}"), commit)
                self.assertEqual(restore, doc)
                for bad in (
                    doc.replace("<!-- stable-download:end -->", ""),
                    doc.replace("<!-- stable-build:start -->", "<!-- stable-build:start -->\nUnexpected prose"),
                ):
                    with self.assertRaises(ValueError):
                        sync.updated_readme(bad, "9.1.0", "123", self.dmg, self.commit)

if __name__ == "__main__":
    unittest.main()
