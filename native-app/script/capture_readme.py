#!/usr/bin/env python3
"""Capture only real App windows. Never render mock UI or modify captured pixels."""
import argparse
import hashlib
import json
import plistlib
from pathlib import Path
import re
import subprocess
import time

parser=argparse.ArgumentParser()
parser.add_argument('bundle',type=Path);parser.add_argument('output',type=Path)
apple_languages = dict(zip(
    ('zh-CN','en','ja','ko','ru','es','de','fr','pt-BR','zh-TW'),
    ('zh-Hans','en','ja','ko','ru','es','de','fr','pt-BR','zh-Hant'),
))
parser.add_argument('--language',required=True,choices=apple_languages)
parser.add_argument('--bootstrap-chinese',action='store_true',help='Use only with an isolated capture-copy bundle identifier')
parser.add_argument('--fx-only',action='store_true',help='Capture only the Dashboard FX controls in an isolated read-only window')
dashboard_review = parser.add_mutually_exclusive_group()
dashboard_review.add_argument('--dashboard-graphics',action='store_true',help='Capture both runtime selector states in the graphics panel')
dashboard_review.add_argument('--dashboard-network',action='store_true',help='Capture the Dashboard network detail')
dashboard_review.add_argument('--interface-theme-shot',choices=['superEarth','annihilation'],help='Capture only Dashboard before and after scrolling to the theme controls')
parser.add_argument('--beta-ui-interactive',action='store_true',help='Wait for candidate-only native input and preserve its isolated tuning across launches')
parser.add_argument('--connection-settings-only',action='store_true',help='Capture the connection settings and product name')
dashboard_review.add_argument('--metalfx-ui-review',action='store_true',help='Capture the isolated Beta MetalFX control with no FPS data')
dashboard_review.add_argument('--beta-ui-review',action='store_true',help='Capture Game Performance and effect settings using an isolated display fixture')
parser.add_argument('--credentials-only',action='store_true',help='Capture only Settings, with no credential-store access')
parser.add_argument('--manual-credentials',action='store_true',help='Capture manual password controls in the isolated review profile')
parser.add_argument('--scroll-audit',action='store_true',help='Audit natural scroll extents and scroller visibility on all four pages')
parser.add_argument('--runtime-version-fixture', action='store_true', help='Show controlled installed and latest runtime version values')
parser.add_argument('--theme-cycle-footprint',action='store_true',help='Measure real window footprint across 24 isolated theme switches')
parser.add_argument('--visual-lifecycle-review',action='store_true',help='Run a read-only visual demo and hardware sampling window')
parser.add_argument('--capture-theme',choices=['superEarth','annihilation'],help='Apply this theme to all four review pages')
parser.add_argument('--metalfx-quality-review',action='store_true',help='Select experimental quality in the isolated MetalFX control')
parser.add_argument('--appearance',choices=['dark','light'],default='dark')
parser.add_argument('--width',type=int,default=1180)
parser.add_argument('--height',type=int,default=850)
args=parser.parse_args();bundle=args.bundle.resolve();output=args.output.resolve()
if args.width < 850 or args.height < 560:raise SystemExit('Requested window is below the app minimum')
info=plistlib.loads((bundle/'Contents/Info.plist').read_bytes())
if not info.get('CFBundleIdentifier','').startswith('com.lsjop.helldivers2fx.native.readme.'):
    raise SystemExit('Capture requires a separate capture bundle identifier')
initial='zh-CN' if args.bootstrap_chinese else args.language
output.mkdir(parents=True,exist_ok=True)
result_file=output/'readme-capture.json';request_file=output/'capture-request.json'
if result_file.exists() or request_file.exists():raise SystemExit('Use a fresh capture directory')
launch_args=['--readme-screenshots',str(output),args.language,
             '--capture-appearance',args.appearance,'--capture-width',str(args.width),'--capture-height',str(args.height),
             '-NativeLanguage',initial,'-AppleLanguages','('+apple_languages[initial]+')',
             '-NativeRememberedRuntimeRoot','',
             '-NativeCredentialAutoLoadDisabled','YES','-ApplePersistenceIgnoreState','YES','-NSQuitAlwaysKeepsWindows','NO']
if args.visual_lifecycle_review: launch_args.append('--visual-lifecycle-review')
if args.capture_theme: launch_args.extend(['--capture-theme',args.capture_theme])
if args.fx_only: launch_args.append('--fx-only')
if args.beta_ui_review: launch_args.append('--beta-ui-review')
if args.metalfx_quality_review and not args.metalfx_ui_review:
    parser.error('--metalfx-quality-review requires --metalfx-ui-review')
if args.metalfx_ui_review:
    if args.metalfx_quality_review: launch_args.append('--metalfx-quality-review')
    if not info.get('CFBundleIdentifier','').startswith('com.lsjop.helldivers2fx.native.readme.metalfx-') or info.get('HD2UpdateServiceEnabled') != 'NO':
        parser.error('--metalfx-ui-review requires a disposable capture ID and disabled updates')
    launch_args.append('--metalfx-ui-review')
if args.beta_ui_interactive:
    if not args.beta_ui_review: parser.error('--beta-ui-interactive requires --beta-ui-review')
    launch_args.append('--beta-ui-interactive')
if args.dashboard_graphics: launch_args.append('--dashboard-graphics')
if args.dashboard_network: launch_args.append('--dashboard-network')
if args.interface_theme_shot: launch_args.extend(['--interface-theme-shot',args.interface_theme_shot])
if args.theme_cycle_footprint:
    if args.interface_theme_shot != 'superEarth': parser.error('--theme-cycle-footprint requires Super Earth theme capture')
    launch_args.append('--theme-cycle-footprint')
if args.scroll_audit: launch_args.append('--scroll-audit')
if args.manual_credentials: launch_args.append('--capture-manual-credentials')
if args.connection_settings_only: launch_args.append('--connection-settings-only')
if args.credentials_only: launch_args.append('--credentials-only')
if args.runtime_version_fixture:
    if not (args.dashboard_graphics or args.connection_settings_only):
        parser.error('--runtime-version-fixture requires a graphics or settings capture')
    launch_args.append('--runtime-version-fixture')
subprocess.run(['/usr/bin/open','-n',str(bundle),'--args',*launch_args],check=True)
seen=set();started=time.monotonic();deadline=started+240;reopened=False
while time.monotonic()<deadline:
    if not reopened and time.monotonic()-started>3 and not request_file.exists():
        subprocess.run(['/usr/bin/open',str(bundle)],check=True) # Native reopen event if launch restored no window.
        reopened=True
    if result_file.exists():
        result=json.loads(result_file.read_text())
        if result.get('result')!='PASS':raise SystemExit(json.dumps(result))
        result['sha256']={name:hashlib.sha256((output/name).read_bytes()).hexdigest() for name in result['files']}
        result_file.write_text(json.dumps(result,indent=2)+'\n')
        print(json.dumps(result,indent=2));raise SystemExit(0)
    try:
        request=json.loads(request_file.read_text());token,name,window=request['token'],request['file'],request['window']
        if token not in seen:
            if not re.fullmatch(r'[A-Fa-f0-9-]{36}',token) or not re.fullmatch(r'[a-z-]+\.png',name) or type(window)is not int or window<=0:raise ValueError('Invalid capture request')
            seen.add(token)
            shot=subprocess.run(['/usr/sbin/screencapture','-x','-o','-l',str(window),str(output/name)],capture_output=True,timeout=5)
            (output/(token+'.ack')).write_text('OK' if shot.returncode==0 else 'FAIL')
    except FileNotFoundError:pass
    time.sleep(.05)
raise SystemExit('Real-window capture timed out; no screenshot acceptance claimed')
