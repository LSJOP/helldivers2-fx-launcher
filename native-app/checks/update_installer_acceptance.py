"""Exercise the real installer with isolated signed macOS AppKit bundles."""
import sys
import atexit, base64, hashlib, json, os, plistlib, shutil, signal, stat, subprocess, tempfile, time, uuid
from pathlib import Path
repo = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(repo / 'native-app/script'))
from package_component_update import inventory, DESTINATIONS
from product_identity import APP, PRODUCT, LEGACY, ASSET
root = Path(tempfile.mkdtemp(prefix='hd2-helper-acceptance-', dir='/private/tmp'))
# Use the helper's actual test-ID-only cache location, never Stable's.
cache_root = (Path.home() / 'Library/Caches/HD2FXNativeUpdateTest/VerifiedUpdates').resolve()
cache_root.mkdir(parents=True, exist_ok=True)
beta_cache_root = (Path.home() / 'Library/Caches/Helldivers2FXLauncherBeta/VerifiedUpdates').resolve()
created_beta_cache = not beta_cache_root.exists()
created_beta_parent = not beta_cache_root.parent.exists()
beta_cache_root.mkdir(mode=0o700, parents=True, exist_ok=True)
created_requests = []
def cleanup():
    for path in created_requests:
        shutil.rmtree(path, ignore_errors=True)
    for path, created in ((beta_cache_root, created_beta_cache), (beta_cache_root.parent, created_beta_parent)):
        if created:
            try: path.rmdir()
            except OSError: pass  # Never remove a directory another process used.
    shutil.rmtree(root, ignore_errors=True)
atexit.register(cleanup)
test_id = 'com.lsjop.helldivers2fx.native.phase1.update-test'
beta_id = 'com.lsjop.helldivers2fx.native.phase1.beta'
print(root, flush=True)
def run(*args, **kw): return subprocess.check_output([str(a) for a in args], **kw)
cache = root / 'modules'
def swift(src, output, *more):
    run('xcrun','swiftc','-module-cache-path',cache,src,*more,'-o',output)
signer = root/'signer'
swift(repo/'native-app/script/update_signing.swift', signer)
key=root/'isolated.key'
public=run(signer,'generate',key).decode().strip()
helper=root/'HD2UpdateInstaller'
swift(repo/'native-app/UpdateHelper/UpdateInstaller.swift', helper,
      repo/'native-app/Services/UpdateReleaseService.swift',
      repo/'native-app/UpdateHelper/ArchivePathPolicy.swift',
      repo/'native-app/UpdateHelper/UpdateZIPPreflight.swift')
src = root/'fixture.swift'
src.write_text('''
import AppKit
final class Delegate: NSObject, NSApplicationDelegate {
    var helper: Process?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if args.count == 3 && args[1] == "--confirm-update-startup" {
            let failure = Bundle.main.object(forInfoDictionaryKey: "FixtureFailure") as? String
            if failure == "timeout" { return }
            if failure == "crash" { exit(42) }
            FileHandle.standardOutput.write(Data("HD2_UPDATE_READY \\(args[2])\\n".utf8))
            if failure == "receipt-crash" { exit(43) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { NSApp.terminate(nil) }
        } else if args.count == 2 && args[1] == "--standby-fixture" {
            // Remain active while another same-ID installation updates.
            return
        } else if args.count == 2 && args[1] == "--recover-fixture" {
            let bundle = Bundle.main.bundleURL
            let token = UUID().uuidString
            let process = Process()
            process.executableURL = bundle.appendingPathComponent("Contents/MacOS/HD2UpdateInstaller")
            process.arguments = ["--recover", String(getpid()), token]
            process.standardError = FileHandle.standardError
            do { try process.run() } catch { exit(20) }
            helper = process
            let directory = Bundle.main.bundleIdentifier?.hasSuffix(".beta") == true ? ".HD2FXNative-beta-update" : ".HD2FXNative-update"
            let ready = bundle.deletingLastPathComponent().appendingPathComponent(directory + "/recover-" + token)
            Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
                if FileManager.default.fileExists(atPath: ready.path) || !process.isRunning {
                    timer.invalidate()
                    NSApp.terminate(nil)
                }
            }
        } else if args.count == 2 {
            let process = Process()
            process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/HD2UpdateInstaller")
            process.arguments = [args[1], String(ProcessInfo.processInfo.processIdentifier)]
            process.standardError = FileHandle.standardError
            process.terminationHandler = { child in
                if child.terminationStatus != 0 { exit(19) }
            }
            do {
                try process.run()
                helper = process
                try String(process.processIdentifier).write(toFile: args[1] + "/helper-pid", atomically: true, encoding: .utf8)
                Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
                    if FileManager.default.fileExists(atPath: args[1] + "/prepared") {
                        timer.invalidate()
                        NSApp.terminate(nil)
                    }
                }
            } catch { exit(18) }
        }
    }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.run()
''')
binary=root/'fixture'
swift(src,binary)
def app(path, version, build, failure, *, identifier=test_id, channel='stable', marker='fixture', product=False):
    files=path/'Contents/MacOS'
    files.mkdir(parents=True)
    executable = 'HELLDIVERS 2 FX Launcher Beta' if identifier == beta_id else (PRODUCT if product else LEGACY)
    shutil.copy2(binary, files/executable)
    shutil.copy2(helper, files/'HD2UpdateInstaller')
    resources=path/'Contents/Resources'
    resources.mkdir()
    (resources/'signed-marker').write_text(marker)
    (path/'Contents/Info.plist').write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier=identifier,
        LSUIElement=True, CFBundleExecutable=executable, CFBundleName=executable, CFBundleDisplayName=executable, CFBundlePackageType='APPL',
        CFBundleVersion=str(build), CFBundleShortVersionString=version.split('-beta.')[0] if identifier == beta_id else version,
        HD2UpdateChannel=channel, SUPublicEDKey=public, FixtureFailure=failure,
        HD2BetaReleaseVersion=version if identifier == beta_id else '',
        HD2UpdateDistributionReady='YES' if identifier == beta_id else 'NO',
        HD2UpdateServiceEnabled='YES' if identifier == beta_id else 'NO',
        HD2PreviewServiceReady='NO', SUFeedURL='')))
    run('codesign','--force','--deep','--sign','-',path,stderr=subprocess.STDOUT)

def make_request(location, failure='success', *, version='1.0.2', channel='stable',
                 payload_id=test_id, payload_channel='stable', product=True):
    package=location/'package'/APP
    app(package,version,2,failure,identifier=payload_id,channel=payload_channel,product=product)
    request=cache_root/str(uuid.uuid4())
    request.mkdir(mode=0o700)
    created_requests.append(request)
    archive=request/'archive.zip'
    subprocess.run(['/usr/bin/zip','-qry',str(archive),package.name],cwd=package.parent,check=True)
    manifest=request/'manifest.json'
    manifest.write_text(json.dumps(dict(schema=2,bundleID=test_id,
        version=version,build=2,channel=channel,platform='macOS',architecture='arm64',
        minimumSystemVersion='14.0',archive=f'{ASSET}-v{version}-arm64.zip',
        length=archive.stat().st_size,sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),
        archiveEdSignature=run(signer,'sign',key,archive).decode().strip())))
    (request/'manifest.sig').write_bytes(base64.b64decode(run(signer,'sign',key,manifest).strip()))
    return request

def identity_and_contents(bundle):
    paths=[bundle, *sorted(bundle.rglob('*'))]
    return [(str(path.relative_to(bundle)), (entry:=path.lstat()).st_dev, entry.st_ino, entry.st_mode,
             hashlib.sha256(path.read_bytes()).hexdigest() if stat.S_ISREG(entry.st_mode) else None)
            for path in paths]

def peer_apps(location):
    legacy=location/'Old Installed Launcher.app'
    beta=location/'HELLDIVERS 2 FX Launcher Beta.app'
    app(legacy,'1.0.1',1,'success',marker='different path, same Stable-test identity')
    app(beta,'1.6.0-beta.1',2,'success',identifier=beta_id,channel='beta',marker='Beta neighbor')
    return [(path, identity_and_contents(path)) for path in (legacy,beta)]

def validate_peers(peers):
    for path, snapshot in peers:
        assert identity_and_contents(path) == snapshot, path
        run('codesign', '--verify', '--deep', '--strict', path)

for mode in ('success', 'crash', 'receipt-crash', 'timeout'):
    location=root/mode
    installed=location/APP
    app(installed,'1.0.1',1,'success')
    request=make_request(location,mode)
    peers=peer_apps(location)
    # Keep the non-target same-bundle-ID AppKit instance running during swap or rollback.
    peer=subprocess.Popen([peers[0][0]/'Contents/MacOS/HD2FXNative', '--standby-fixture'])
    try:
        stderr=location/'stderr'
        with stderr.open('wb') as error:
            old=subprocess.Popen([installed/'Contents/MacOS/HD2FXNative',str(request)],stderr=error)
            try:
                for i in range(400):
                    logs=list(location.glob('.HD2FXNative-update-*/journal.log'))
                    if logs: break
                    if old.poll() not in (None,0): raise RuntimeError(stderr.read_text())
                    time.sleep(.1)
                else: raise RuntimeError('No finalized journal: '+stderr.read_text())
            finally:
                if old.poll() is None: old.terminate()
                old.wait(timeout=5)
        print(mode, logs[0].read_text(),flush=True)
        assert plistlib.loads((installed/'Contents/Info.plist').read_bytes())['CFBundleVersion']==('2' if mode=='success' else '1')
        info = plistlib.loads((installed/'Contents/Info.plist').read_bytes())
        assert info['CFBundleExecutable'] == (PRODUCT if mode=='success' else LEGACY)
        assert not (installed/'Contents/MacOS'/(LEGACY if mode=='success' else PRODUCT)).exists()
        expected='old version restored and confirmed' if mode!='success' else ': confirmed'
        assert expected in logs[0].read_text()
        assert peer.poll() is None, 'non-target same-ID process exited'
        validate_peers(peers)
    finally:
        if peer.poll() is None: peer.terminate()
        peer.wait(timeout=5)

# Correct fixture signatures do not authorize an isolated Beta into the updater.
for mode, kwargs, reason in (
    ('legacy-executable', dict(product=False), b'integrity'),
    ('beta-channel', dict(channel='beta'), b'incompatible'),
    ('beta-version', dict(channel='preview', version='1.6.0-beta.1'), b'incompatible'),
    ('beta-bundle', dict(payload_id=beta_id, payload_channel='beta'), b'integrity'),
    ('beta-metadata', dict(payload_channel='beta'), b'integrity'),
):
    location = root / mode
    installed = location / APP
    app(installed, '1.0.1', 1, 'success')
    before = identity_and_contents(installed)
    request = make_request(location, **kwargs)
    denied = subprocess.run([installed/'Contents/MacOS/HD2FXNative', request], capture_output=True, timeout=15)
    assert denied.returncode == 19 and reason in denied.stderr, denied.stderr
    assert identity_and_contents(installed) == before
    run('codesign', '--verify', '--deep', '--strict', installed)
    print('PASS rejects signed cross-channel fixture: ' + mode, flush=True)

# Exercise Beta success, rollback and rejection of a Stable target with disposable fixture keys.
def beta_request(location, failure, *, incoming_channel='beta', incoming_id=beta_id, modular=False, assembled=False):
    package = location/'package/HELLDIVERS 2 FX Launcher Beta.app'
    version = '1.6.0-beta.10'
    app(package, version, 11, failure, identifier=incoming_id, channel=incoming_channel)
    if modular:
        for identifier, relative in DESTINATIONS.items():
            component = package/relative
            component.mkdir(parents=True)
            (component/'fixture').write_text(f'test isolated shared payload: {identifier}')
        run('codesign','--force','--deep','--sign','-',package,stderr=subprocess.STDOUT)
    request = beta_cache_root/str(uuid.uuid4())
    request.mkdir(mode=0o700)
    created_requests.append(request)
    archive = request/'archive.zip'
    subprocess.run(['/usr/bin/zip','-qry',str(archive),package.name], cwd=package.parent, check=True)
    manifest = request/'manifest.json'
    signed = dict(schema=3 if modular else 2, bundleID=incoming_id, version=version, build=11,
        channel=incoming_channel, platform='macOS', architecture='arm64', minimumSystemVersion='14.0',
        archive=f'HELLDIVERS2-FX-Launcher-v{version}-arm64-update.zip', sourceCommit='0'*40,
        length=archive.stat().st_size, sha256=hashlib.sha256(archive.read_bytes()).hexdigest())
    if modular:
        tag = 'v' + version
        release = f'https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/{tag}/'
        target, size = inventory(package)
        modules = []
        for identifier, relative in DESTINATIONS.items():
            tree, expanded = inventory(package/relative)
            modules.append(dict(id=identifier, path=relative, version='fixture-1', treeSHA256=tree,
                artifact=dict(url=f'{release}beta-{identifier}-{tree}.zip', length=300, sha256='1'*64, expandedBytes=expanded)))
        core_bytes = size - sum(item['artifact']['expandedBytes'] for item in modules)
        signed['components'] = dict(protocolVersion=1, minimumBaseBuild=1, targetTreeSHA256=target, targetBytes=size,
            core=dict(url=f'{release}HELLDIVERS2-FX-Launcher-{tag}-core-arm64.zip', length=400,
                      sha256='2'*64, expandedBytes=core_bytes), modules=modules)
        if assembled:
            shutil.copytree(package, request/package.name, symlinks=True)
            archive.unlink()  # The installer cannot silently use a fallback.
    else:
        signed['archiveEdSignature'] = run(signer,'sign',key,archive).decode().strip()
    manifest.write_text(json.dumps(signed))
    (request/'manifest.sig').write_bytes(base64.b64decode(run(signer,'sign',key,manifest).strip()))
    return request

for mode in ('success', 'crash', 'stable', 'modular-assembled', 'modular-full'):
    location = root / ('beta-' + mode)
    installed = location/'HELLDIVERS 2 FX Launcher Beta.app'
    app(installed, '1.6.0-beta.9', 10, 'success', identifier=beta_id, channel='beta')
    peer = location/'HELLDIVERS 2 FX Launcher.app'
    app(peer, '1.6.0', 10, 'success')
    before = identity_and_contents(peer)
    request = beta_request(location, mode, incoming_channel='stable' if mode == 'stable' else 'beta',
                           incoming_id=test_id if mode == 'stable' else beta_id, modular=mode.startswith('modular-'),
                           assembled=mode == 'modular-assembled')
    executable = installed/'Contents/MacOS/HELLDIVERS 2 FX Launcher Beta'
    if mode == 'stable':
        denied = subprocess.run([executable, request], capture_output=True, timeout=15)
        assert denied.returncode == 19 and b'incompatible' in denied.stderr, denied.stderr
    else:
        err = location/'stderr'
        with err.open('wb') as diagnostics:
            old = subprocess.Popen([executable, request], stderr=diagnostics)
            try:
                for i in range(400):
                    logs = list(location.glob('.HD2FXNative-beta-update-*/journal.log'))
                    if logs: break
                    if old.poll() not in (None,0): raise RuntimeError(err.read_text())
                    time.sleep(.1)
                else: raise RuntimeError('No finalized Beta journal: ' + err.read_text())
            finally:
                if old.poll() is None: old.terminate()
                old.wait(timeout=5)
        expected = 'old version restored and confirmed' if mode == 'crash' else ': confirmed'
        journal = logs[0].read_text()
        assert expected in journal, journal
        if mode == 'modular-assembled': assert 'checking assembled target' in journal and 'staging full archive' not in journal
        if mode == 'modular-full': assert 'staging full archive' in journal
    info = plistlib.loads((installed/'Contents/Info.plist').read_bytes())
    assert info['HD2BetaReleaseVersion'] == ('1.6.0-beta.9' if mode in ('stable', 'crash') else '1.6.0-beta.10')
    assert not list(location.glob('.HD2FXNative-update*'))
    validate_peers([(peer, before)])
    print('PASS isolated signed Beta route: ' + mode, flush=True)

# Deny writes to the real installation parent while leaving the old bundle runnable.
location = root / 'unwritable-install'
installed = location / APP
app(installed, '1.0.1', 1, 'success')
request = make_request(location)
executable = installed / 'Contents/MacOS/HD2FXNative'
original = (installed.stat().st_ino, executable.read_bytes())
location.chmod(0o500)
try:
    denied = subprocess.run([executable, request], capture_output=True, timeout=10)
    assert denied.returncode == 19 and (b'13' in denied.stderr or b'Permission denied' in denied.stderr), denied.stderr
    assert not list(location.glob('.HD2FXNative-update*'))
    assert (installed.stat().st_ino, executable.read_bytes()) == original
    run('codesign', '--verify', '--deep', '--strict', installed)
    print('PASS unwritable installation preserves signed original', flush=True)
finally:
    location.chmod(0o700)

for old_layout in (False, True):
    # Force the installing helper to exit after the atomic exchange, while the
    # new process is still unconfirmed. Relaunching that bundle takes over.
    location = root / ('interrupted-old-layout' if old_layout else 'interrupted-after-exchange')
    installed = location / APP
    app(installed, '1.0.1', 1, 'success')
    request = make_request(location, 'timeout')
    peers = peer_apps(location)
    competing_request = make_request(location / 'peer-install')
    transaction = location / '.HD2FXNative-update'
    old = subprocess.Popen([installed/'Contents/MacOS/HD2FXNative', str(request)])
    try:
        for _ in range(700):
            old.poll()  # Reap the exited parent so the helper can observe ESRCH.
            state = transaction / 'state.json'
            if state.exists() and json.loads(state.read_text())['phase'] == 'awaitingStartup' and list(transaction.glob('startup-*')):
                helper_pid = int((request/'helper-pid').read_text())
                break
            time.sleep(.05)
        else:
            raise RuntimeError('No exchange before interrupt')
        old.wait(timeout=5)
        # Both stable-test copies have the same identifier and publish key, but the
        # selected transaction is exclusive to its original installation path.
        pending = identity_and_contents(transaction)
        target = identity_and_contents(installed)
        competing = subprocess.run([peers[0][0]/'Contents/MacOS/HD2FXNative', competing_request],
                                   capture_output=True, timeout=10)
        assert competing.returncode == 19 and (b'17' in competing.stderr or b'File exists' in competing.stderr), competing.stderr
        assert identity_and_contents(transaction) == pending
        assert identity_and_contents(installed) == target
        validate_peers(peers)
        os.kill(helper_pid, signal.SIGKILL)
        # The unconfirmed process is a fixture on this exact installation.
        # Capture its PID from ps by exact executable and fixture startup flag.
        executable = str(installed/'Contents/MacOS'/PRODUCT)
        for line in run('ps','-axo','pid=,command=').decode().splitlines():
            pid, _, command = line.strip().partition(' ')
            if command.startswith(tuple(path + ' --confirm-update-startup ' for path in (executable, executable.replace('/private/tmp/', '/tmp/', 1)))):
                os.kill(int(pid), signal.SIGTERM)
        # Force a recovery attempt from the other same-ID local copy, then Beta.
        # Neither may consume this installation's journal or touch either bundle.
        pending = identity_and_contents(transaction)
        target = identity_and_contents(installed)
        for path, _ in peers:
            info = plistlib.loads((path/'Contents/Info.plist').read_bytes())
            subprocess.run([path/'Contents/MacOS'/info['CFBundleExecutable'], '--recover-fixture'],
                           capture_output=True, timeout=10, check=True)
            assert identity_and_contents(transaction) == pending
            assert identity_and_contents(installed) == target
            validate_peers(peers)
        if old_layout:
            # Emulate the on-disk journal left by the immutable 1.6.5 helper.
            record = json.loads(state.read_bytes())
            assert record.pop('productLayout') and record['phase'] == 'awaitingStartup'
            (transaction/APP).rename(transaction/(LEGACY+'.app'))
            state.write_text(json.dumps(record))
        recovery = subprocess.Popen([executable, '--recover-fixture'])
        recovery.wait(timeout=10)
        for _ in range(200):
            logs = list(location.glob('.HD2FXNative-update-*/journal.log'))
            if logs:
                assert 'interrupted exchange rolled back and original confirmed' in logs[0].read_text()
                break
            time.sleep(.05)
        else:
            raise RuntimeError('Recovery did not finalize')
        assert plistlib.loads((installed/'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '1'
        validate_peers(peers)
        print('PASS interrupted exchange recovery protects same-ID and Beta neighbors', location.name, flush=True)
    finally:
        if old.poll() is None: old.terminate()
