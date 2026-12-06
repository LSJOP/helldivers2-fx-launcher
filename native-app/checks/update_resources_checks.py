import base64
import importlib.util
import json
from pathlib import Path
import plistlib
import re
import tempfile
import unittest

APP=Path(__file__).resolve().parents[1]
class UpdateResources(unittest.TestCase):
    def test_ten_language_actual_coverage(self):
        source=(APP/'Services/AppUpdateManager.swift').read_text()
        keys=set(re.findall(r'case \.\w+: return "([^"]+)"',source))
        catalogs=json.loads((APP/'Resources/native-locales.json').read_text())
        for code in ['en','zh-CN','ja','ko','ru','es','de','fr','pt-BR','zh-TW']:
            self.assertTrue(keys<=catalogs[code].keys(),(code,keys-catalogs[code].keys()))
            self.assertTrue(all(catalogs[code][key] for key in keys))
            if code!='en':self.assertTrue(all(catalogs[code][key]!=key for key in keys if key!='Stable' or code!='fr'))
    def test_manifest_generation_matches_bundle(self):
        spec=importlib.util.spec_from_file_location('manifest_under_test',APP/'script/make_update_manifest.py')
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as directory:
            archive=Path(directory)/'HD2FXLauncher-0.2.0.zip';archive.write_bytes(b'fixture-only')
            info=dict(CFBundleIdentifier=module.BUNDLE,CFBundleShortVersionString='0.2.0',CFBundleVersion='2',LSMinimumSystemVersion='14.0')
            manifest=module.manifest(info,archive,'stable','arm64')
            self.assertEqual(manifest['build'],2);self.assertEqual(manifest['length'],12)
            self.assertEqual(len(manifest['sha256']),64)
            with self.assertRaises(AssertionError):module.manifest(info,archive,'preview','arm64')
            with self.assertRaises(AssertionError):module.manifest(dict(info,CFBundleIdentifier='wrong'),archive,'stable','arm64')
    def test_installation_security_flags(self):
        info=plistlib.loads((APP/'Info.plist').read_bytes())
        self.assertIs(info['SURequireSignedFeed'],True);self.assertIs(info['SUVerifyUpdateBeforeExtraction'],True)
        self.assertEqual(info['SUSignedFeedFailureExpirationInterval'],0)
        self.assertIs(info['SUAllowsAutomaticUpdates'],False)
        config=(APP/'Config/Updates.xcconfig').read_text()
        values = dict(re.findall(r'^\s*(HD2_UPDATE_[A-Z_]+)\s*=\s*(.*?)\s*$', config, re.M))
        # Stable updates were enabled in the v1.0.1 configuration. Keep the
        # safety gate meaningful: an enabled service requires the pinned key,
        # exact official endpoint, stable-only channel, and distribution gate.
        self.assertEqual(values.get('HD2_UPDATE_CHANNEL'), 'stable')
        distribution_ready = values.get('HD2_UPDATE_DISTRIBUTION_READY')
        self.assertIn(distribution_ready, ('YES', 'NO'))
        self.assertEqual(values.get('HD2_UPDATE_ENABLED'), distribution_ready)
        if distribution_ready == 'NO':
            # Internal candidates are explicitly disabled in source; their packaging
            # must also deny publication and apply the update overrides independently.
            package = (APP.parent/'script/ci_package.sh').read_text()
            self.assertIn("grep -qx 'HD2_UPDATE_DISTRIBUTION_READY = YES'", package)
            internal = (APP/'script/package_internal_dmg.sh').read_text()
            self.assertIn("HD2_UPDATE_DISTRIBUTION_READY=NO HD2_UPDATE_ENABLED=NO", internal)
        self.assertEqual(values.get('HD2_UPDATE_PREVIEW_READY'), 'NO')
        self.assertEqual(values.get('HD2_UPDATE_FEED_URL'), 'https:/$()/api.github.com/repos/LSJOP/helldivers2-fx-launcher/releases?per_page=100&page=1')
        key = values.get('HD2_UPDATE_PUBLIC_KEY', '')
        self.assertEqual(key, 'JS/1dpmKP98EkSUxJU5BTnBpiMiQWgRVGdpx9anV9GI=')
        self.assertEqual(len(base64.b64decode(key, validate=True)), 32)
    def test_stable_workflow_checks_release_before_sync(self):
        text=(APP.parent/'.github/workflows/native-release-check.yml').read_text()
        self.assertIn("!github.event.release.prerelease", text)
        self.assertIn("types: [published]", text)
        self.assertIn("contents: read", text)
        self.assertIn("needs: verify", text)
        self.assertIn("needs.verify.outputs.receipt != ''", text)
        self.assertIn("contents: write", text)
        self.assertLess(text.index("script/ci_release.py verify"), text.index("script/ci_release.py apply"))
        self.assertIn('git add README.md README.zh-CN.md',text)
        self.assertIn('git push origin HEAD:main',text)
        self.assertNotIn('gh pr create',text)
        self.assertNotIn('git checkout -b',text)
        self.assertNotIn('git switch -c',text)
        self.assertNotIn('${{ secrets.',text)
        self.assertNotIn('gh release create',text)
        self.assertNotIn('git push --force',text)
    def test_update_module_does_not_depend_on_performance_or_shell(self):
        source=(APP/'Services/AppUpdateManager.swift').read_text()+(APP/'Services/UpdateReleaseService.swift').read_text()
        for token in ['performanceConfiguration','performance_apply','/bin/sh','sudo','runtime_root']:self.assertNotIn(token,source)

if __name__=='__main__':unittest.main(verbosity=2)
