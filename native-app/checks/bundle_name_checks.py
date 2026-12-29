#!/usr/bin/env python3
"""Check macOS bundle names and language coverage in source or a built app."""
import argparse
import base64
import json
import plistlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MICROPHONE = 'NSMicrophoneUsageDescription'
NAMES = {
    'en': 'HELLDIVERS 2 FX Launcher', 'zh-Hans': '绝地潜兵2 FX启动器',
    'zh-Hant': '絕地潛兵 2 FX 啟動器',
    **{language: 'HELLDIVERS 2 FX Launcher' for language in ('ja', 'ko', 'ru', 'es', 'de', 'fr', 'pt-BR')},
}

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
        assert data.get('CFBundleName') == data.get('CFBundleDisplayName') == expected + suffix, locale
        message = data.get(MICROPHONE)
        assert isinstance(message, str) and message.strip(), (locale, MICROPHONE)
        assert (message == purpose) == (locale == 'en'), (locale, MICROPHONE)
    print(f'PASS: {len(NAMES)} localized names and microphone descriptions with English fallback')

def check_in_app_names():
    # The independently selected App language should show the same brand as the
    # system bundle translation for that language; the two preferences may differ.
    catalog = json.loads((ROOT / 'Resources/native-locales.json').read_text())
    for language, entries in catalog.items():
        locale = {'zh-CN': 'zh-Hans', 'zh-TW': 'zh-Hant'}.get(language, language)
        assert entries.get('ui.brand.name') == NAMES[locale], language
    assert len(catalog) == len(NAMES)
    print(f'PASS: {len(catalog)} in-app brand names match bundle translations')

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--app', type=Path, help='also check a built .app bundle')
    args = parser.parse_args()
    config = (ROOT / 'Config/Updates.xcconfig').read_text()
    product = re.search(r'^HD2_LAUNCHER_PRODUCT_BASE = (.+)$', config, re.M)[1]
    assert product == NAMES['en']
    assert 'PRODUCT_NAME = $(HD2_LAUNCHER_PRODUCT_BASE)$(HD2_LAUNCHER_PRODUCT_SUFFIX)' in config
    assert re.search(r'^PRODUCT_MODULE_NAME = HELLDIVERS2FXLauncher$', config, re.M)
    project = ROOT / (product + '.xcodeproj')
    settings = (project / 'project.pbxproj').read_text()
    assert f'name = "{product}"; productName = "{product}";' in settings
    assert 'PRODUCT_NAME =' not in settings and 'HD2FXNative' not in settings
    scheme = project / 'xcshareddata/xcschemes' / (product + '.xcscheme')
    assert f'BuildableName="{product}.app" BlueprintName="{product}"' in scheme.read_text()
    check(plistlib.loads((ROOT / 'Info.plist').read_bytes()), ROOT / 'Localization', '$(PRODUCT_NAME)')
    check_in_app_names()
    if args.app:
        info = plistlib.loads((args.app / 'Contents/Info.plist').read_bytes())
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
        assert args.app.name == product + '.app'
        assert info['CFBundleExecutable'] == product
        binary = args.app / 'Contents/MacOS' / product
        assert binary.is_file() and not binary.is_symlink()
        check(info, args.app / 'Contents/Resources', product, suffix)
