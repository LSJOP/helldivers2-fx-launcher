"""Build one original MOD. Signing stays on the existing trusted operator Mac."""
import argparse
import base64
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

APP = Path(__file__).resolve().parents[1]
ROOT = APP.parent

REPO = 'LSJOP/helldivers2-fx-launcher'
BASE = f'https://github.com/{REPO}/releases'
HUD = 'fx.performance.hud'
NATIVE = APP / 'Mods/performance-hud'
META = APP / 'Mods/releases'
MANIFEST = 'mod-release.json'
# Only reviewed, project-owned products can receive an FX release. Catalog
# presence, inclusion in the launcher and compatibility results grant no rights.
ORIGINALS = {
    HUD: dict(standalone=('1.3.0',), slug='performance-hud', name='FX Performance HUD', kind='nativeHUD',
              suffix='bin', directory=NATIVE, identifier='com.lsjop.helldivers2fx.mod.performance-hud'),
}
SEMVER = r'(?:0|[1-9][0-9]{0,5})(?:\.(?:0|[1-9][0-9]{0,5})){2}'
VERSION = SEMVER + r'(?:-(dev|beta)\.([1-9][0-9]{0,5}))?'


def check(ok, message):
    if not ok:
        raise ValueError(message)


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def canonical(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()


def encode(data):
    return base64.b64encode(data).decode('ascii')


def public_key():
    config = (APP / 'Config/Updates.xcconfig').read_text()
    key, = re.findall(r'^HD2_UPDATE_PUBLIC_KEY *= *(\S+)$', config, re.M)
    check(len(base64.b64decode(key, validate=True)) == 32, 'Unexpected Launcher trust root')
    return key


def verify(payload, signature):
    # CryptoKit verifies unparsed bytes against the existing update trust root.
    check(0 < len(payload) <= 16384 and len(base64.b64decode(signature, validate=True)) == 64,
          'Invalid MOD envelope size')
    subprocess.run(['swift', '-e', '''
import Foundation
import CryptoKit
let args = CommandLine.arguments
guard let pk = Data(base64Encoded: args[1]), let signature = Data(base64Encoded: args[2]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: pk),
      key.isValidSignature(signature, for: FileHandle.standardInput.readDataToEndOfFile())
else { exit(1) }
''', public_key(), signature], input=payload, check=True)
    return json.loads(payload)


def original(key):
    check(isinstance(key, str) and key in ORIGINALS, 'Unknown original MOD')
    return ORIGINALS[key]


def identity(key, version):
    product = original(key)
    match = re.fullmatch(VERSION, version)
    check(match, 'Expected X.Y.Z, X.Y.Z-beta.N or X.Y.Z-dev.N')
    tag = f"mod-{product['slug']}-v{version}"
    asset = f'{key}-{version}.' + product['suffix']
    # Independent command-line builds are not Launcher update candidates.
    channel = match[1] or 'stable'
    if version in product.get('standalone', ()):
        check(channel == 'stable' and key == HUD, 'Unexpected standalone registration')
        channel = 'standalone'
    return dict(id=key, version=version, tag=tag, channel=channel,
                kind=product['kind'],
                releaseURL=f'{BASE}/tag/{tag}', downloadURL=f'{BASE}/download/{tag}/{asset}')


def settings(key):
    original(key)
    meta = json.loads((META / (key + '.json')).read_bytes())
    check(set(meta) == {'minLauncher', 'api', 'builds', 'fxMin', 'fxMax', 'requires',
                        'compatibility', 'changelog'}, 'Unexpected metadata')
    check(type(meta['api']) is int and meta['api'] == 1 and
          all(re.fullmatch(SEMVER, meta[k]) for k in ['minLauncher', 'fxMin', 'fxMax']) and
          tuple(map(int, meta['fxMin'].split('.'))) <= tuple(map(int, meta['fxMax'].split('.'))) and
          isinstance(meta['builds'], list) and 0 < len(meta['builds']) <= 4 and
          all(re.fullmatch('[1-9][0-9]{4,11}', b) for b in meta['builds']), 'Unsupported API or target')
    check(meta['requires'] == {}, 'Native HUD has no prerequisites')
    check(meta['compatibility'] in ('targeted', 'tested', 'unknown', 'incompatible') and
          set(meta['changelog']) == {'zhCN', 'en'} and
          all(0 < len(s.strip()) <= 500 for s in meta['changelog'].values()), 'Invalid notes or evidence')
    return meta


def source(key):
    product = original(key)
    return product['name'], (product['directory'] / 'VERSION').read_text().strip()


def verify_binary(key, path):
    product = original(key)
    check(product['kind'] == 'nativeHUD', 'Unregistered build strategy')
    check(run('lipo', '-archs', path) == 'arm64', 'Unexpected HUD architecture')
    requirement = '-R=identifier "' + product['identifier'] + '"'
    run('codesign', '--verify', '--strict', requirement, path)


def build(key, dest, *, previous=None):
    product = original(key)
    check(product['kind'] == 'nativeHUD', 'Unregistered build strategy')
    meta = settings(key)
    name, version = source(key)
    record = identity(key, version)
    dest.mkdir(parents=True, exist_ok=True)
    check(not dest.is_symlink() and not any(dest.iterdir()), 'Require empty output directory')
    path = dest / record['downloadURL'].split('/')[-1]
    directory = product['directory']
    if previous:
        check('GITHUB_ACTIONS' not in os.environ and record['channel'] == 'dev',
              'Reuse only for local DEV validation')
        shutil.copyfile(previous, path)
        path.chmod(0o700)
    else:
        flags = ['--standalone'] if record['channel'] == 'standalone' else []
        subprocess.run(['bash', directory / 'build.sh', path, *flags], check=True)
    verify_binary(key, path)
    if not previous:
        subprocess.run(['bash', directory / 'checks.sh', path], cwd=directory, check=True)
    data = path.read_bytes()
    check(0 < len(data) <= 16 << 20, 'Unexpected package size')
    now = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
    record.update(meta, schema=1, sourceCommit=run('git', 'rev-parse', 'HEAD'),
                  name=name, author='FX Launcher', publishedAt=now, bytes=len(data),
                  sha256=hashlib.sha256(data).hexdigest(), files=[])
    (dest / MANIFEST).write_bytes(canonical(record))
    return record


def check_identity(record, key):
    product = original(key)
    check(record['schema'] == 1 and record['api'] == 1 and record['author'] == 'FX Launcher' and
          record['name'] == product['name'] and record['files'] == [] and record['requires'] == {} and
          identity(key, record['version']).items() <= record.items(), 'Unexpected release identity')
    if record['channel'] == 'standalone':
        check(record['compatibility'] == 'targeted', 'Expected a standalone target without Launcher authorization')
    check(record['channel'] != 'stable' or record['compatibility'] == 'tested',
          'Stable MOD requires verified compatibility')


def validate(record, key, sha, folder):
    check_identity(record, key)
    check(record['sourceCommit'] == sha and re.fullmatch('[0-9a-f]{40}', sha), 'Unexpected release commit')
    path = folder / record['downloadURL'].split('/')[-1]
    check(path.is_file() and not path.is_symlink() and 0 < path.stat().st_size == record['bytes'] <= 16 << 20
          and hashlib.sha256(path.read_bytes()).hexdigest() == record['sha256'], 'Unexpected package bytes')
    return path


def sign(folder, keyfile):
    # Only the trusted, locally reviewed candidate from the matching checkout is signed.
    check(not run('git', 'status', '--porcelain', '--', 'native-app/Mods/performance-hud',
                  'native-app/Mods/releases', 'native-app/Config/Updates.xcconfig',
                  'native-app/script/update_signing.swift', 'native-app/script/mod_release.py'),
          'Use the original, clean signing checkout')
    manifest = folder / MANIFEST
    check(not manifest.is_symlink() and manifest.is_file() and manifest.stat().st_size <= 16384,
          'Unexpected manifest')
    raw = manifest.read_bytes()
    record = json.loads(raw)
    datetime.datetime.strptime(record['publishedAt'], '%Y-%m-%dT%H:%M:%SZ')
    key = record['id']
    path = validate(record, key, run('git', 'rev-parse', 'HEAD'), folder)
    name, version = source(key)
    expected = dict(identity(key, version), **settings(key), sourceCommit=record['sourceCommit'],
                    schema=1, author='FX Launcher', name=name, files=[],
                    publishedAt=record['publishedAt'], bytes=record['bytes'], sha256=record['sha256'])
    check(raw == canonical(expected), 'Candidate metadata differs from the reviewed source')
    verify_binary(key, path)
    signer = ('swift', APP / 'script/update_signing.swift')
    check(run(*signer, 'public', keyfile) == public_key(), 'Unexpected update key')
    signature = run(*signer, 'sign', keyfile, manifest)
    verify(raw, signature)
    print(signature)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='action', required=True)
    stage = commands.add_parser('build')
    stage.add_argument('mod', choices=ORIGINALS)
    stage.add_argument('folder', type=Path)
    stage.add_argument('--reuse-dev-binary', type=Path)
    operator = commands.add_parser('sign')
    operator.add_argument('folder', type=Path)
    operator.add_argument('keyfile', type=Path)
    args = parser.parse_args()
    if args.action == 'build':
        item = build(args.mod, args.folder.resolve(), previous=args.reuse_dev_binary)
        print(item['tag'], item['channel'], item['bytes'], item['sha256'])
    else:
        sign(args.folder.resolve(), args.keyfile.absolute())
