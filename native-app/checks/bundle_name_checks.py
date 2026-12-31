#!/usr/bin/env python3
"""Check macOS bundle names and language coverage in source or a built app."""
import argparse
import base64
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MICROPHONE = 'NSMicrophoneUsageDescription'
sys.path.insert(0, str(ROOT / 'script'))
from product_identity import APP, BRANDS as NAMES, BUNDLE_ID, CONFIG, LEGACY, PRODUCT, require_names


def strings(path):
    # Detect duplicate declarations before the plist parser collapses them.
    content = path.read_bytes()
    try:
        source = content.decode('utf-8')
    except UnicodeDecodeError:
        source = ''  # Compiled binary strings files have already passed source checks.
    if source:
        keys = re.findall(r'^\s*"(CFBundle(?:Name|DisplayName)|NSMicrophoneUsageDescription)"\s*=', source, re.M)
        assert sorted(keys) == ['CFBundleDisplayName', 'CFBundleName', MICROPHONE], (path, keys)
    converted = subprocess.check_output(['/usr/bin/plutil', '-convert', 'xml1', '-o', '-', str(path)])
    return plistlib.loads(converted)

def check(info, resources, product_name, suffix=""):
    assert info['CFBundleDevelopmentRegion'] == 'en'
    assert set(info['CFBundleLocalizations']) == set(NAMES)
    assert info['CFBundleName'] == product_name
    # Finder localizes only when the unlocalized display name matches the .app filename.
    assert info['CFBundleDisplayName'] == product_name
    # TCC checks the responsible launcher even when signed FX opens the device.
    purpose = info.get(MICROPHONE)
    assert isinstance(purpose, str) and purpose.strip(), MICROPHONE
    for locale, expected in NAMES.items():
        data = strings(resources / (locale + '.lproj') / 'InfoPlist.strings')
        assert LEGACY.casefold() not in str(data).casefold() and 'CFBundleExecutable' not in data
        assert data.get('CFBundleName') == data.get('CFBundleDisplayName') == expected + suffix, locale
        message = data.get(MICROPHONE)
        assert isinstance(message, str) and message.strip(), (locale, MICROPHONE)
        assert (message == purpose) == (locale == 'en'), (locale, MICROPHONE)
    print(f'PASS: {len(NAMES)} localized names and microphone descriptions with English fallback')

def check_in_app_names(resources):
    # The independently selected App language should show the same brand as the
    # system bundle translation for that language; the two preferences may differ.
    catalog = json.loads((resources / 'native-locales.json').read_text())
    assert LEGACY.casefold() not in json.dumps(catalog, ensure_ascii=False).casefold()
    for language, entries in catalog.items():
        locale = {'zh-CN': 'zh-Hans', 'zh-TW': 'zh-Hant'}.get(language, language)
        assert entries.get('ui.brand.name') == NAMES[locale], language
    assert len(catalog) == len(NAMES)
    print(f'PASS: {len(catalog)} in-app brand names match bundle translations')

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--app', type=Path, help='also check a built .app bundle')
    args = parser.parse_args()
    if not __debug__:
        raise SystemExit("Name checks require assertions")
    config = CONFIG
    product = PRODUCT
    assert (APP, NAMES['zh-Hans'], NAMES['zh-Hant']) == (
        'HELLDIVERS 2 FX Launcher.app', '绝地潜兵 2 FX 启动器', '絕地潛兵 2 FX 啟動器')
    assert re.findall(r'^EXECUTABLE_NAME = (.*)$', config, re.M) == ['$(PRODUCT_NAME)']
    assert re.findall(r'^HD2_LAUNCHER_PRODUCT_SUFFIX =(.*)$', config, re.M) == ['']
    assert BUNDLE_ID == 'com.lsjop.helldivers2fx.native.phase1'
    # The standalone Helper must pin its own allowlist, even outside an App.
    service = (ROOT / 'Services/UpdateReleaseService.swift').read_text()
    assert f'static let productName = "{product}"' in service
    assert 'PRODUCT_NAME = $(HD2_LAUNCHER_PRODUCT_BASE)$(HD2_LAUNCHER_PRODUCT_SUFFIX)' in config
    assert re.search(r'^PRODUCT_MODULE_NAME = HELLDIVERS2FXLauncher$', config, re.M)
    project = ROOT / (product + '.xcodeproj')
    settings = (project / 'project.pbxproj').read_text()
    assert f'name = "{product}"; productName = "{product}";' in settings
    assert not re.search(r'\b(?:PRODUCT_NAME|EXECUTABLE_NAME)\s*=', settings) and LEGACY not in settings
    scheme = project / 'xcshareddata/xcschemes' / (product + '.xcscheme')
    assert f'BuildableName="{product}.app" BlueprintName="{product}"' in scheme.read_text()
    source = plistlib.loads((ROOT / 'Info.plist').read_bytes())
    assert source['CFBundleExecutable'] == '$(EXECUTABLE_NAME)' and 'HD2LegacyNameMigration' not in source
    check(source, ROOT / 'Localization', '$(PRODUCT_NAME)')
    check_in_app_names(ROOT / 'Resources')
    if args.app:
        info = plistlib.loads((args.app / 'Contents/Info.plist').read_bytes())
        assert not args.app.is_symlink() and not (args.app / 'Contents/MacOS').is_symlink()
        assert require_names(info) == args.app.stem
        suffix = ''
        if info.get('HD2UpdateChannel') == 'beta':
            suffix = ' Beta'
            product += suffix
            assert info['CFBundleIdentifier'] == 'com.lsjop.helldivers2fx.native.phase1.beta'
            version = info['CFBundleShortVersionString']
            assert re.fullmatch(re.escape(version) + r'-beta\.[1-9][0-9]*', info['HD2BetaReleaseVersion'])
            assert not info.get('SUFeedURL')
            enabled = info['HD2UpdateServiceEnabled']
            assert enabled == info['HD2UpdateDistributionReady'] and enabled in ('YES', 'NO')
            key = info.get('SUPublicEDKey') or ''
            if enabled == 'YES':
                stable_key = re.search(r'^HD2_UPDATE_PUBLIC_KEY = (.+)$', config, re.M)[1]
                assert len(base64.b64decode(key, validate=True)) == 32
                assert base64.b64decode(key, validate=True) != base64.b64decode(stable_key, validate=True)
            else:
                assert not key
            assert info["HD2PreviewServiceReady"] == "NO"
        else:
            assert info['CFBundleIdentifier'] == BUNDLE_ID
        assert args.app.name == product + '.app'
        assert not any(LEGACY.casefold() in x.name.casefold() for x in (args.app / 'Contents/MacOS').iterdir())
        assert info['CFBundleExecutable'] == product
        binary = args.app / 'Contents/MacOS' / product
        assert binary.is_file() and not binary.is_symlink() and binary.stat().st_mode & 0o111
        check_in_app_names(args.app / 'Contents/Resources')
        check(info, args.app / 'Contents/Resources', product, suffix)
