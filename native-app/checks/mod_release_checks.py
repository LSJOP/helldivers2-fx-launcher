"""Offline MOD delivery policy tests. No private key, tag creation, publication or game access."""
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'script'))
import mod_release as build
import mod_release_publish as publish

SOURCE = 'a' * 40
SAMPLE = b'local fixture'
RECORD = dict(build.identity(build.HUD, '1.3.0-dev.1'), sourceCommit=SOURCE,
              schema=1, author='FX Launcher', name='FX Performance HUD', files=[],
              bytes=len(SAMPLE), sha256=hashlib.sha256(SAMPLE).hexdigest(), **build.settings(build.HUD))
RETIRED = ('session', 'supplies', 'hudkit', 'reminder')
DISPATCH = dict(GITHUB_REPOSITORY=build.REPO, GITHUB_REF='refs/heads/main', GITHUB_EVENT_NAME='workflow_dispatch',
                MOD=build.HUD, CANDIDATE='121', SIGNATURE='placeholder')


class IndependentRelease(unittest.TestCase):
    def test_registered_routes(self):
        self.assertEqual(set(build.ORIGINALS), {build.HUD})
        for key in build.ORIGINALS:
            self.assertEqual(build.settings(key)['api'], 1)
            for suffix, channel in [('', 'stable'), ('-beta.2', 'beta'), ('-dev.1', 'dev')]:
                record = build.identity(key, '1.2.3' + suffix)
                self.assertTrue(record['tag'].startswith('mod-' + build.ORIGINALS[key]['slug'] + '-v'))
                self.assertEqual(record['channel'], channel)
                self.assertIn('/' + record['tag'] + '/', record['downloadURL'])
        for key, version in [(id_, '1.0.0') for id_ in ('ping', 'mdl3', 'hub', 'camo', 'v1.8.1')] + [
                (build.HUD, v) for v in ('1', '1.0.1-beta.', '1.0.1/../../', '1.0.1-dev.01', 'v1.0.1')]:
            with self.assertRaises(ValueError):
                build.identity(key, version)

    def test_retired_routes_rejected(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(publish, 'api') as remote:
            root = Path(folder)
            for key in RETIRED:
                with self.subTest(key=key):
                    for method in (build.source, build.settings):
                        with self.assertRaises(ValueError):
                            method(key)
                    with self.assertRaises(ValueError):
                        build.build(key, root / key)
                    self.assertFalse((root / key).exists())
                    with self.assertRaises(ValueError):
                        publish.publish(dict(DISPATCH, MOD=key), root)
                    old = dict(RECORD, id=key, tag=f'mod-{key}-v1.0.0', kind='lua', version='1.0.0')
                    with self.assertRaises(ValueError):
                        build.validate(old, build.HUD, SOURCE, root)
                    with self.assertRaises(ValueError):
                        publish.release(old, root, root, root)
                    with self.assertRaises(ValueError):
                        publish.update_catalog(dict(payload=build.encode(build.canonical(old))), old['tag'])
            remote.assert_not_called()

    def test_candidate_from_development_branch(self):
        run = dict(head_branch='dev/dot', head_sha=SOURCE, head_repository=dict(full_name=build.REPO),
                   conclusion='success', path='.github/workflows/mod-release.yml', event='workflow_dispatch')
        with tempfile.TemporaryDirectory() as folder, patch.object(publish, 'api', return_value=run), \
                patch.object(publish, 'run') as gh, patch.object(publish, 'verify') as verify, \
                patch.object(publish, 'catalog_patch'), patch.object(publish, 'release') as release, \
                patch.object(publish, 'update_catalog') as update, patch('builtins.print'):
            root = Path(folder)
            asset = root / RECORD['downloadURL'].split('/')[-1]
            asset.write_bytes(SAMPLE)
            manifest = root / build.MANIFEST
            # Even if a legacy candidate had a valid signature, the current release
            # policy must reject it before publication, including under the HUD ID.
            for key in RETIRED:
                old = dict(RECORD, id=key)
                manifest.write_bytes(build.canonical(old))
                verify.return_value = old
                with self.assertRaises(ValueError):
                    publish.publish(DISPATCH, root)
            release.assert_not_called()
            update.assert_not_called()
            manifest.write_bytes(build.canonical(RECORD))
            verify.return_value = RECORD
            publish.publish(DISPATCH, root)
            gh.assert_called_with('gh', 'run', 'download', DISPATCH['CANDIDATE'], '--repo', build.REPO,
                                  '--name', 'mod-' + build.HUD, '--dir', root)
            release.assert_called_once_with(RECORD, asset, manifest, root / 'mod-release.sig')
            update.assert_called_once_with(dict(payload=build.encode(manifest.read_bytes()),
                                                 signature=DISPATCH['SIGNATURE']), RECORD['tag'])

    def test_launcher_workflow_isolation(self):
        workflows = build.ROOT / '.github/workflows'
        app = (workflows / 'native-release-check.yml').read_text()
        self.assertIn("startsWith(github.event.release.tag_name, 'v')", app)
        self.assertIn("startsWith(inputs.tag, 'v')", app)
        mod = (workflows / 'mod-release.yml').read_text()
        self.assertIn('options: [fx.performance.hud]', mod)
        self.assertNotIn('lua', mod.lower())
        self.assertEqual(mod.count("inputs.mod == 'fx.performance.hud'"), 2)
        self.assertNotIn('  push:', mod)
        self.assertNotIn('secrets.', mod)
        self.assertIn("github.ref == 'refs/heads/main'", mod)

    def test_catalog_read_modify_write(self):
        raw = (build.ROOT / 'catalog/mods-v1.json').read_bytes()
        first = dict(payload='sample-one', signature='dummy')
        second = dict(payload='sample-two', signature='dummy')
        once = publish.merge(raw, first)
        self.assertEqual(publish.merge(once, first), once)
        twice = publish.merge(once, second)
        prior, current = json.loads(raw), json.loads(twice)
        self.assertEqual(current.pop('fxReleases'), [second, first] + prior.pop('fxReleases', []))
        self.assertEqual(prior, current)
        for bad in [dict(schema=3), dict(game=12), dict(fxReleases={}), dict(fxReleases=[{}]*128)]:
            with self.assertRaises(ValueError):
                publish.merge(build.canonical(dict(prior, **bad)), first)

    def test_catalog_concurrent_edit(self):
        doc = {'schema': 1, 'game': 553850, 'items': []}
        history = []
        def api(endpoint, method='GET', **body):
            if method == 'GET':
                return dict(type='file', encoding='base64', content=build.encode(build.canonical(doc)),
                            sha=str(len(history)))
            self.assertEqual(body['branch'], 'dev/dot')
            self.assertEqual(body['sha'], str(len(history)))
            history.append(body)
            if len(history) == 1:
                doc['items'].append({'id': 'independent-change'})
                raise subprocess.CalledProcessError(1, 'conflict')
            doc.update(json.loads(publish.base64.b64decode(body['content'])))
        with patch.object(publish, 'api', api):
            publish.update_catalog(dict(payload=build.encode(build.canonical(RECORD)), signature='dummy'), RECORD['tag'])
        self.assertEqual(len(history), 2)
        self.assertEqual(doc['items'], [{'id': 'independent-change'}])

    def test_unsigned_or_corrupt_records(self):
        with self.assertRaises(ValueError):
            build.verify(b'{}', '')
        with self.assertRaises(subprocess.CalledProcessError):
            build.verify(build.canonical(RECORD), build.encode(bytes(64)))
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            path = base / RECORD['downloadURL'].split('/')[-1]
            path.write_bytes(SAMPLE)
            self.assertEqual(build.validate(RECORD, build.HUD, SOURCE, base), path)
            for change in [dict(tag='v1.8.1'), dict(sourceCommit='b'*40), dict(bytes=len(SAMPLE)+1),
                           dict(kind='lua'), dict(files=[{}]), dict(requires={'hudkit':'1.0.0'}),
                           dict(downloadURL='https://other.example/asset'), dict(**build.identity(build.HUD, '1.3.1'))]:
                with self.assertRaises(ValueError):
                    build.validate(dict(RECORD, **change), build.HUD, SOURCE, base)
            path.write_bytes(b'x' * len(SAMPLE))
            with self.assertRaises(ValueError):
                build.validate(RECORD, build.HUD, SOURCE, base)

    def test_independent_hud_is_excluded_from_managed_updates(self):
        record = dict(RECORD, **build.identity(build.HUD, '1.3.0'))
        self.assertEqual(record['channel'], 'standalone')
        build.check_identity(record, build.HUD)
        for prop in (dict(channel='stable'), dict(compatibility='tested'), dict(compatibility='incompatible')):
            with self.assertRaises(ValueError):
                build.check_identity(dict(record, **prop), build.HUD)
        with patch.object(publish, 'api') as remote:
            with self.assertRaises(ValueError):
                publish.update_catalog(dict(payload=build.encode(build.canonical(record))), record['tag'])
            remote.assert_not_called()

    def test_non_latest_and_immutable(self):
        for version in ('1.3.0', '1.3.1', '1.3.0-beta.1', '1.3.0-dev.1'):
            self.simulate_release(version)

    def simulate_release(self, version):
        record = dict(RECORD, compatibility='targeted' if version == '1.3.0' else 'tested', **build.identity(build.HUD, version))
        tag = record['tag']
        refs, releases, mutations = [], [], []
        def api(endpoint, method='GET', **body):
            if method == 'GET':
                if endpoint.startswith('git/matching-refs/'):
                    return refs
                return dict(releases[0])
            if endpoint == 'git/refs':
                self.assertEqual(body['ref'], 'refs/tags/' + tag)
                refs.append(dict(ref=body['ref'], object=dict(type='commit', sha=body['sha'])))
                return refs[0]
            mutations.append(body)
            self.assertEqual(body['make_latest'], 'false')
            self.assertEqual(body['prerelease'], '-' in version)
            if method == 'POST':
                releases.append(dict(body, assets=[], id=13, html_url=record['releaseURL']))
            else:
                self.assertTrue(releases[0]['draft'])
                releases[0].update(body)
            return dict(releases[0])
        def command(*args):
            if args[1] == 'api':
                return '13' if releases else ''
            self.assertEqual(args[1:4], ('release', 'upload', tag))
            for path in args[6:]:
                digest = 'sha256:' + hashlib.sha256(path.read_bytes()).hexdigest()
                releases[0]['assets'].append(dict(name=path.name, digest=digest, state='uploaded',
                    size=path.stat().st_size, browser_download_url=record['downloadURL']))
        with tempfile.TemporaryDirectory() as folder, patch.object(publish, 'api', api), patch.object(publish, 'run', command):
            paths = []
            for name in (record['downloadURL'].split('/')[-1], build.MANIFEST, 'mod-release.sig'):
                path = Path(folder) / name
                path.write_bytes(SAMPLE)
                paths.append(path)
            publish.release(record, *paths)
            publish.release(record, *paths)
            self.assertEqual(len(mutations), 2)
            paths[0].write_bytes(b'changed')
            with self.assertRaises(ValueError):
                publish.release(record, *paths)
            refs[0]['object']['sha'] = 'b' * 40
            with self.assertRaises(ValueError):
                publish.release(record, *paths)
            self.assertEqual(len(mutations), 2)


if __name__ == '__main__':
    unittest.main(verbosity=2)
