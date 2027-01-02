"""Publish only a prior successful, operator-signed single-MOD build from this workflow."""
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mod_release import REPO, MANIFEST, ORIGINALS, check, check_identity, canonical, encode, run, verify, validate

CATALOG = 'contents/catalog/mods-v1.json'
BRANCH = 'dev/dot'


def api(endpoint, method='GET', **body):
    args = ['gh', 'api', '--method', method, f'repos/{REPO}/{endpoint}']
    if body:
        args.extend(['--input', '-'])
    return json.loads(subprocess.check_output(args, input=canonical(body) if body else None))


def unique(items):
    check(len(dict(items)) == len(items), 'Duplicate catalog keys')
    return dict(items)


def merge(data, envelope):
    # Keep the original catalog bytes and formatting, including all third-party fields.
    doc = json.loads(data, object_pairs_hook=unique)
    check(doc.get('game') == 553850 and doc.get('schema') == 1 and isinstance(doc.get('items'), list),
          'Unrecognized catalog')
    history = doc.get('fxReleases', [])
    check(isinstance(history, list), 'Invalid MOD history')
    if envelope in history:
        return data
    check(len(history) < 128, 'Catalog already has 128 releases, archive explicitly before publishing')
    text = data.decode('utf-8')
    token = canonical(envelope).decode()
    if 'fxReleases' not in doc:
        pos = text.rindex('}')
        value = ',\n  "fxReleases": [' + token + ']\n'
        pos = len(text[:pos].rstrip())
    else:
        match, = re.finditer(r'"fxReleases"\s*:\s*\[', text)
        pos = match.end()
        value = token + (',' if history else '')
    merged = (text[:pos] + value + text[pos:]).encode()
    doc['fxReleases'] = [envelope] + history
    check(len(merged) <= 1 << 20 and json.loads(merged) == doc, 'Catalog capacity or merge error')
    return merged


def catalog_patch(envelope):
    record = api(f'{CATALOG}?ref={BRANCH}')
    check(record['encoding'] == 'base64' and record['type'] == 'file', 'Unexpected catalog type')
    previous = base64.b64decode(record['content'])
    merged = merge(previous, envelope)
    return None if previous == merged else dict(branch=BRANCH, sha=record['sha'], content=encode(merged))


def update_catalog(envelope, tag):
    record = json.loads(base64.b64decode(envelope['payload'], validate=True))
    check_identity(record, record['id'])
    check(record['channel'] != 'standalone', 'Manual HUD builds must not enter the managed update catalog')
    check(record['tag'] == tag, 'Wrong catalog target')
    for n in range(3):
        patch = catalog_patch(envelope)
        if patch is None:
            return
        try:
            # GitHub Contents API compares the old blob SHA before writing.
            api(CATALOG, 'PUT', message=f'catalog: record {tag} [skip ci]', **patch)
            check(catalog_patch(envelope) is None, 'Catalog readback mismatch')
            return
        except subprocess.CalledProcessError:
            if n == 2:
                raise


def ensure_target(tag, commit):
    refs = api('git/matching-refs/tags/' + tag)
    exact = [ref for ref in refs if ref['ref'] == 'refs/tags/' + tag]
    if exact:
        check(len(exact) == 1 and exact[0]['object']['type'] == 'commit' and
              exact[0]['object']['sha'] == commit, 'Tag belongs to another commit')
    return bool(exact)


def release(record, asset, manifest, signature):
    check_identity(record, record['id'])
    tag, commit = record['tag'], record['sourceCommit']
    preview = record['channel'] in ('dev', 'beta')
    ensure_target(tag, commit)
    files = [asset, manifest, signature]
    existing = run('gh', 'api', f'repos/{REPO}/releases?per_page=100', '--paginate', '--jq',
                   f'.[] | select(.tag_name == "{tag}") | .id')
    if not existing:
        notes = record['changelog']
        guide = ''
        if record['channel'] == 'standalone':
            guide = f'[安装及运行 / Install and run](https://github.com/{REPO}/blob/{commit}/native-app/Mods/performance-hud/README.md)\n\n'
        draft = api('releases', 'POST', tag_name=tag, name=record['name'] + ' ' + record['version'],
                    target_commitish=commit, draft=True, prerelease=preview, make_latest='false',
                    body=guide + notes['zhCN'] + '\n\n' + notes['en'] + '\n\nSHA-256: ' + record['sha256'])
        release_id = draft['id']
    else:
        release_id = int(existing)
    endpoint = 'releases/' + str(release_id)
    draft = api(endpoint)
    check(draft['tag_name'] == tag and draft['prerelease'] == preview and
          draft['target_commitish'] == commit, 'Conflicting Release, refusing to edit')
    names = [f['name'] for f in draft['assets']]
    missing = [p for p in files if p.name not in names]
    if missing and draft['draft']:
        run('gh', 'release', 'upload', tag, '--repo', REPO, *missing)
    verify_assets(api(endpoint), files, record)
    if draft['draft']:
        if not ensure_target(tag, commit):
            api('git/refs', 'POST', ref=f'refs/tags/{tag}', sha=commit)
        check(ensure_target(tag, commit), 'Missing MOD tag')
        api(endpoint, 'PATCH', draft=False, prerelease=preview, make_latest='false')
    published = api(endpoint)
    check(not published['draft'] and ensure_target(tag, commit), 'Release or tag not published')
    verify_assets(published, files, record)


def verify_assets(release, files, record):
    found = {a['name']: a for a in release['assets']}
    check(len(found) == len(release['assets']) and set(found) == {p.name for p in files},
          'Missing, duplicate or foreign assets')
    for path in files:
        item = found[path.name]
        check(item['state'] == 'uploaded' and item['size'] == path.stat().st_size and
              item['digest'] == 'sha256:' + hashlib.sha256(path.read_bytes()).hexdigest(),
              'Unexpected release asset identity')
    if not release['draft']:
        check(release['html_url'] == record['releaseURL'] and
              found[files[0].name]['browser_download_url'] == record['downloadURL'], 'Unexpected asset URL')


def publish(env, folder):
    key, origin, signature = env['MOD'], env['CANDIDATE'], env['SIGNATURE']
    check(env['GITHUB_REPOSITORY'] == REPO and env['GITHUB_REF'] == 'refs/heads/main' and
          env['GITHUB_EVENT_NAME'] == 'workflow_dispatch' and key in ORIGINALS and
          re.fullmatch('[0-9]{1,20}', origin), 'Unexpected workflow source')
    run_info = api('actions/runs/' + origin)
    check(run_info['event'] == 'workflow_dispatch' and run_info['conclusion'] == 'success' and
          run_info['path'] == '.github/workflows/mod-release.yml' and
          run_info['head_branch'] in ('main', BRANCH) and run_info['head_repository']['full_name'] == REPO,
          'Use a successful candidate from this workflow')
    run('gh', 'run', 'download', origin, '--repo', REPO, '--name', f'mod-{key}', '--dir', folder)
    manifest = folder / MANIFEST
    check(manifest.is_file() and not manifest.is_symlink() and manifest.stat().st_size <= 16384,
          'Expected one small manifest')
    raw = manifest.read_bytes()
    record = verify(raw, signature)
    asset = validate(record, key, run_info['head_sha'], folder)
    check(set(folder.iterdir()) == {manifest, asset}, 'Unexpected artifact contents')
    sig = folder / 'mod-release.sig'
    sig.write_text(signature + '\n')
    if record['channel'] == 'standalone':
        release(record, asset, manifest, sig)
        print('Verified standalone release without changing Launcher delivery:', record['releaseURL'])
        return
    envelope = dict(payload=encode(raw), signature=signature)
    catalog_patch(envelope)  # Capacity check before creating the Release.
    release(record, asset, manifest, sig)
    update_catalog(envelope, record['tag'])
    print('Verified MOD release and catalog:', record['releaseURL'])


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as temp:
        publish(os.environ, Path(temp))
