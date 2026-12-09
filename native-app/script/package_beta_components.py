#!/usr/bin/env python3
"""Prepare Beta schema-3 assets from the exact signed app; never invokes a signer."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

from beta_release_notes import read_highlights, verify_offline_highlights
from package_component_update import DESTINATIONS, ROOT, asset, inventory, published_asset, zip_app

BETA_ID = 'com.lsjop.helldivers2fx.native.phase1.beta'
BETA_ROOT = 'HELLDIVERS 2 FX Launcher Beta.app'
BETA_VERSION = r'(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)-beta\.[1-9][0-9]*'
BETA_STEM = 'beta-update-manifest'


def copy_tree(source, target, *, skip=()):
    """Copy the sealed tree without descending into partitions owned by modules."""
    def ignore(path, names):
        return [n for n in names if Path(path, n).relative_to(source).as_posix() in skip]
    shutil.copytree(source, target, symlinks=True, ignore=ignore)


def previous_modules(previous, public_key, verifier):
    if previous is None:
        return {}
    path = previous / (BETA_STEM + '.json')
    if path.stat().st_size > 65_536:
        raise ValueError('Previous Beta manifest exceeds the protocol limit')
    old = json.loads(path.read_bytes())
    if (old['schema'] != 3 or old['channel'] != 'beta' or old['bundleID'] != BETA_ID
            or not re.fullmatch(BETA_VERSION, old['version'])):
        raise ValueError('Previous catalogue is not a modular Beta')
    # Authenticate previous exact bytes with the same pinned Beta key. This
    # deliberately cannot use the Stable signer or the Stable manifest names.
    if verifier is None:
        raise ValueError('An independent Beta manifest verifier is required to reuse previous assets')
    subprocess.run([str(verifier), public_key, str(path), str(previous / (BETA_STEM + '.sig')),
                    '--manifest-only'], check=True)
    modules = old['components']['modules']
    if len(modules) != len(DESTINATIONS) or {item['id'] for item in modules} != set(DESTINATIONS):
        raise ValueError('Invalid previous Beta destinations')
    return {item['id']: item for item in modules}


def stage(app, output, previous, minimum_build, verifier=None):
    if app.name != BETA_ROOT or not app.is_absolute() or app.resolve() != app or not output.is_dir() or any(output.iterdir()):
        raise ValueError('Expected the canonical Beta App and an empty private staging directory')
    resources = app / 'Contents/Resources'
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    version = info['HD2BetaReleaseVersion']
    build = int(info['CFBundleVersion'])
    if (info['CFBundleIdentifier'] != BETA_ID or info['HD2UpdateChannel'] != 'beta'
            or not re.fullmatch(BETA_VERSION, version)
            or not version.startswith(info['CFBundleShortVersionString'] + '-beta.')
            or not 0 < minimum_build < build):
        raise ValueError('App identity or minimum base build is not supported by Beta packaging')
    metadata = json.loads((resources / 'BuildMetadata.json').read_bytes())
    commit = subprocess.check_output(['git', '-C', str(ROOT), 'rev-parse', 'HEAD'], text=True).strip()
    if (not re.fullmatch(r'[0-9a-f]{40}', commit) or metadata['commit'] != commit or metadata['source_dirty']
            or metadata['configuration'] != 'Release' or metadata['version'] != info['CFBundleShortVersionString']
            or str(metadata['build']) != str(build)):
        raise ValueError('Beta App does not match the exact source checkout')

    tag = 'v' + version
    highlights = read_highlights(ROOT, tag)
    verify_offline_highlights(ROOT, tag, highlights)
    full = output / f'HELLDIVERS2-FX-Launcher-{tag}-arm64-update.zip'
    core_zip = output / f'HELLDIVERS2-FX-Launcher-{tag}-core-arm64.zip'
    target_hash, target_size = inventory(app)
    excluded = 'Contents/Resources/Deployment/SteamLinuxRuntime_4'
    if os.path.lexists(app / excluded):
        raise ValueError('Steam-managed Runtime must not be bundled')
    for identifier, relative in DESTINATIONS.items():
        part = app / relative
        if part.resolve() != part or not part.is_dir():
            raise ValueError(f'Signed modular Beta requires the complete {identifier} payload')
    catalogue = json.loads((resources / 'deployment-components-v1.json').read_bytes())
    versions = {item['name']: item['version'] for item in catalogue['bundleArchives']}
    versions['rf-fex'] = json.loads((resources / 'rf-fex-package-v1.json').read_bytes())['version']
    versions['proton-je'] = versions['Proton-JE']

    old = previous_modules(previous, info['SUPublicEDKey'], verifier)
    zip_app(app, full)
    full_artifact = asset(full, tag)
    if full_artifact['expandedBytes'] != target_size:
        raise ValueError('Full ZIP differs from the signed target size')
    modules = []
    with tempfile.TemporaryDirectory(dir=output) as scratch:
        work = Path(scratch)
        core = work / 'core' / BETA_ROOT
        copy_tree(app, core, skip=DESTINATIONS.values())
        zip_app(core, core_zip)

        roundtrip = work / 'assembled'
        roundtrip.mkdir()
        subprocess.run(['/usr/bin/ditto', '-x', '-k', str(core_zip), str(roundtrip)], check=True)
        assembled = roundtrip / BETA_ROOT
        for identifier, relative in DESTINATIONS.items():
            source = app / relative
            tree, expanded = inventory(source)
            archive = output / f'beta-{identifier}-{tree}.zip'
            item = old.get(identifier)
            if item and item['treeSHA256'] == tree and item['path'] == relative:
                packed = published_asset(item['artifact'], archive.name)
                copy_tree(source, assembled / relative)
            else:
                part = work / identifier / BETA_ROOT
                target = part / relative
                target.parent.mkdir(parents=True)
                copy_tree(source, target)
                zip_app(part, archive)
                packed = asset(archive, tag)
                extracted = work / (identifier + '-unzip')
                extracted.mkdir()
                subprocess.run(['/usr/bin/ditto', '-x', '-k', str(archive), str(extracted)], check=True)
                validated = extracted / BETA_ROOT / relative
                if inventory(validated) != (tree, expanded):
                    raise ValueError('Packed module differs from the target')
                shutil.move(str(validated), str(assembled / relative))
            if packed['expandedBytes'] != expanded:
                raise ValueError('Module archive size differs from the signed target')
            modules.append(dict(id=identifier, version=versions[identifier], path=relative,
                                treeSHA256=tree, artifact=packed))
        if inventory(assembled) != (target_hash, target_size):
            raise ValueError('Core and modules cannot reassemble the signed target')
        subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict', str(assembled)], check=True)
    core_artifact = asset(core_zip, tag)
    if core_artifact['expandedBytes'] + sum(module['artifact']['expandedBytes'] for module in modules) != target_size:
        raise ValueError('Signed target inventory does not match the protocol')
    manifest = dict(schema=3, bundleID=BETA_ID, channel='beta', platform='macOS', architecture='arm64',
                    minimumSystemVersion=info['LSMinimumSystemVersion'], version=version, build=build,
                    archive=full.name, length=full_artifact['length'], sha256=full_artifact['sha256'],
                    sourceCommit=commit, releaseHighlights=highlights, components=dict(protocolVersion=1, minimumBaseBuild=minimum_build,
                        targetTreeSHA256=target_hash, targetBytes=target_size, core=core_artifact, modules=modules))
    (output / (BETA_STEM + '.json')).write_text(json.dumps(manifest, sort_keys=True, separators=(',', ':')) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', type=Path)
    parser.add_argument('empty_staging_directory', type=Path)
    parser.add_argument('--previous', type=Path)
    parser.add_argument('--previous-verifier', type=Path)
    parser.add_argument('--minimum-build', type=int, default=1)
    arguments = parser.parse_args()
    stage(arguments.app, arguments.empty_staging_directory, arguments.previous, arguments.minimum_build, arguments.previous_verifier)
