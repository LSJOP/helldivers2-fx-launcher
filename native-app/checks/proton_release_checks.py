"""Run the actual production Guest installer on isolated tiny archives; never SSH/VM."""
import base64, hashlib, io, json, os, pathlib, shutil, subprocess, sys, tarfile, tempfile, unittest, uuid
ROOT=pathlib.Path(__file__).resolve().parents[1]
SOURCE=(ROOT/'Core/ComponentDeploymentAdapters.swift').read_text().split('    static let python = #"""\n',1)[1].split('"""#',1)[0]
class ProtonReleaseChecks(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.root=pathlib.Path(self.temp.name).resolve();self.home=self.root/'home';self.home.mkdir();self.bin=self.root/'bin';self.bin.mkdir()
  self.boot=self.root/'boot';self.boot.write_text(str(uuid.uuid4()));self.archive=self.root/'fixture.tar.xz';self.version='proton-je-fixture'
  data=b'fixture-proton\n'
  with tarfile.open(self.archive,'w:xz') as tar:
   d=tarfile.TarInfo(self.version);d.type=tarfile.DIRTYPE;d.mode=0o755;tar.addfile(d)
   f=tarfile.TarInfo(self.version+'/proton');f.mode=0o755;f.size=len(data);tar.addfile(f,io.BytesIO(data))
   link=tarfile.TarInfo(self.version+'/alias');link.type=tarfile.SYMTYPE;link.linkname='proton';tar.addfile(link)
  self.manifest={'version':self.version,'files':{'proton':[hashlib.sha256(data).hexdigest(),0o755]},'links':{'alias':'proton'},'directories':[], 'archiveSHA256':hashlib.sha256(self.archive.read_bytes()).hexdigest(),'archiveBytes':self.archive.stat().st_size,'unpackedBytes':len(data),'url':'https://fixture.invalid/pinned.tar.xz'}
  self.checksum=self.root/'fixture.sha512sum';self.refresh_checksum()
  self.p=self.home/'.local/share/Steam/compatibilitytools.d'/self.version
  scripts={'curl':'#!/bin/sh\nwhile [ "$#" -gt 0 ]; do case "$1" in --output) shift; out="$1";; https://*) url="$1";; esac; shift; done\ncase "$url" in *.sha512sum) cp "$FIXTURE_CHECKSUM" "$out";; *) cp "$FIXTURE_ARCHIVE" "$out";; esac\n','pgrep':"""#!/bin/sh
for name in "$@"; do :; done
case "$name" in
 steam) printf '123 steam\n'; exit 0 ;;
 helldivers2.exe) [ ! -f "$HOME/game-running" ] || { printf '456 helldivers2.exe\n'; exit 0; } ;;
 reaper) [ ! -f "$HOME/steam-idle-reaper" ] || { printf '789 reaper SteamLaunch AppId=0 -- steam\n'; exit 0; } ;;
esac
exit 1
"""}
  for name,script in scripts.items():p=self.bin/name;p.write_text(script);p.chmod(0o755)
 def refresh_checksum(self):
  sha=hashlib.sha512(self.archive.read_bytes()).hexdigest();self.manifest['archiveSHA512']=sha;self.checksum.write_text(sha+'  '+self.manifest['version']+'.tar.xz\n')
 def tearDown(self):self.temp.cleanup()
 def run_script(self,mode,use_proxy=False,bundled=False,ticket=None,prior="missing"):
  prefix='MANIFEST='+repr(base64.b64encode(json.dumps(self.manifest).encode()).decode())+'\nMODE='+repr(mode)+'\nBOOT='+repr(self.boot.read_text())+'\nSUFFIX='+repr(ticket or str(uuid.uuid4()))+'\n'
  prefix+='USE_HOST_PROXY='+repr(use_proxy)+'\n'
  prefix+='BUNDLED='+repr(bundled)+'\nPRIOR='+repr(prior)+'\n'
  source=SOURCE.replace('/proc/sys/kernel/random/boot_id',str(self.boot))
  env=dict(os.environ,HOME=str(self.home),PATH=str(self.bin)+':/usr/bin:/bin',FIXTURE_ARCHIVE=str(self.archive),FIXTURE_CHECKSUM=str(self.checksum))
  return subprocess.run([sys.executable,'-'],input=prefix+source,env=env,capture_output=True,text=True,timeout=15)
 def test_readonly_probe(self):
  r=self.run_script('probe');self.assertEqual(r.returncode,0,r.stderr);self.assertIn('proton_package=missing',r.stdout);self.assertFalse(self.p.parent.exists())
 def test_install_with_running_steam_verify_and_recover(self):
  r=self.run_script('install');self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(os.readlink(self.p/'alias'),'proton')
  self.assertIn(self.manifest['archiveSHA256'],self.run_script('probe').stdout)
  self.assertNotEqual(self.run_script('install').returncode,0)
  r=self.run_script('recover');self.assertEqual(r.returncode,0,r.stderr);self.assertFalse(self.p.exists());self.assertEqual(len(list(self.p.parent.glob(self.version+'.hd2-recovered-*'))),1)
 def test_bundle_install_retains_one_readonly_archive_and_repairs_offline(self):
  (self.bin/'curl').write_text('#!/bin/sh\nexit 99\n')
  ticket=str(uuid.uuid4())
  r=self.run_script('prepare',bundled=True,ticket=ticket);self.assertEqual(r.returncode,0,r.stderr)
  remote=pathlib.Path(r.stdout.strip());shutil.copyfile(self.archive,remote)
  uploaded=remote.stat()
  r=self.run_script('install',bundled=True,ticket=ticket);self.assertEqual(r.returncode,0,r.stderr)
  self.assertEqual(self.run_script('cleanup',bundled=True,ticket=ticket).returncode,0)
  self.assertFalse(remote.parent.exists())
  self.assertIn(self.manifest['archiveSHA256'],self.run_script('probe').stdout)
  cache=self.cache_path();before=cache.stat()
  self.assertEqual(set(cache.parent.iterdir()),{cache})
  self.assertEqual((before.st_dev,before.st_ino),(uploaded.st_dev,uploaded.st_ino))
  self.assertEqual(before.st_mode&0o777,0o400)
  self.assertEqual(before.st_nlink,1)
  self.assertNotEqual(before.st_ino,(self.p/'proton').stat().st_ino)
  self.archive.unlink()
  (self.p/'proton').chmod(0o644)
  damaged=self.run_script('probe').stdout.splitlines()[0].split('=',1)[1]
  r=self.run_script('install_cached',prior=damaged)
  self.assertEqual((r.returncode,r.stdout.strip()),(0,'PROTON_JE_CACHE_INSTALLED'),r.stderr)
  self.assertEqual((self.p/'proton').stat().st_mode&0o777,0o755)
  self.assertEqual(cache.stat().st_ino,before.st_ino)
  self.assertFalse(list(self.p.parent.glob('.hd2-proton-incoming-*')))
  self.assertEqual(self.run_script('recover',prior=damaged).returncode,0)
  self.assertEqual((self.p/'proton').stat().st_mode&0o777,0o644)
 def test_cache_only_miss_leaves_untrusted_cache_and_installed_state_unchanged(self):
  cache=self.cache_path()
  self.assertEqual(self.run_script('install_cached').stdout.strip(),'PROTON_JE_CACHE_MISS')
  self.assertFalse(self.p.parent.exists())
  cache.parent.mkdir(mode=0o700,parents=True)
  cache.write_bytes(self.archive.read_bytes()) # Mutable copy is not a retained cache.
  cache.chmod(0o600)
  self.assertEqual(self.run_script('install_cached').stdout.strip(),'PROTON_JE_CACHE_MISS')
  cache.write_bytes(b'X'*self.manifest['archiveBytes']);cache.chmod(0o400)
  self.assertEqual(self.run_script('install_cached').stdout.strip(),'PROTON_JE_CACHE_MISS')
  self.assertEqual(cache.read_bytes(),b'X'*self.manifest['archiveBytes'])
  cache.unlink();cache.symlink_to(self.archive)
  self.assertEqual(self.run_script('install_cached').stdout.strip(),'PROTON_JE_CACHE_MISS')
  self.assertTrue(cache.is_symlink())
  self.assertFalse(self.p.parent.exists())
 def test_cache_only_attempt_honors_active_game_and_keeps_installed_tool(self):
  self.assertEqual(self.run_script('install').returncode,0)
  (self.home/'game-running').touch()
  r=self.run_script('install_cached')
  self.assertNotEqual(r.returncode,0)
  self.assertIn('GAME_RUNNING',r.stderr)
  self.assertEqual((self.p/'proton').read_bytes(),b'fixture-proton\n')
 def test_corrupt_tree_not_overwritten_or_recovered(self):
  self.assertEqual(self.run_script('install').returncode,0)
  (self.p/'proton').write_text('external-change')
  self.assertIn('unknown',self.run_script('probe').stdout)
  self.assertNotEqual(self.run_script('install').returncode,0);self.assertNotEqual(self.run_script('recover').returncode,0)
  self.assertEqual((self.p/'proton').read_text(),'external-change')
 def test_extra_file_rejected(self):
  self.assertEqual(self.run_script('install').returncode,0);(self.p/'extra').write_text('external')
  self.assertIn('unknown',self.run_script('probe').stdout)
 def test_hash_mismatch_never_installs(self):
  self.manifest['archiveSHA256']='0'*64
  self.assertNotEqual(self.run_script('install').returncode,0);self.assertFalse(self.p.exists())
 def test_game_prevents_install(self):
  (self.home/'game-running').touch();self.assertNotEqual(self.run_script('install').returncode,0);self.assertFalse(self.p.exists())
 def test_steam_idle_reaper_does_not_prevent_install(self):
  (self.home/'steam-idle-reaper').touch()
  r=self.run_script('install');self.assertEqual(r.returncode,0,r.stderr);self.assertTrue(self.p.exists())
 def test_symlink_parent_rejected(self):
  outside=self.root/'outside';outside.mkdir();(self.home/'.local').symlink_to(outside,target_is_directory=True)
  self.assertNotEqual(self.run_script('install').returncode,0);self.assertEqual(list(outside.iterdir()),[])
 def test_escaping_archive_link_rejected(self):
  with tarfile.open(self.archive,'w:xz') as tar:
   link=tarfile.TarInfo(self.version+'/alias');link.type=tarfile.SYMTYPE;link.linkname='../../escape';tar.addfile(link)
  self.manifest['archiveSHA256']=hashlib.sha256(self.archive.read_bytes()).hexdigest();self.manifest['archiveBytes']=self.archive.stat().st_size;self.refresh_checksum()
  self.assertNotEqual(self.run_script('install').returncode,0);self.assertFalse(self.p.exists());self.assertFalse((self.root/'escape').exists());self.assertFalse(self.cache_path().exists())
 def test_sha512_pin_mismatch_never_installs(self):
  self.manifest['archiveSHA512']='0'*128
  self.assertNotEqual(self.run_script('install').returncode,0);self.assertFalse(self.p.exists())
 def test_pinned_package_repairs_permission_and_rolls_back(self):
  self.assertEqual(self.run_script('install').returncode,0)
  tool=self.p/'proton';tool.chmod(0o644)
  damaged=self.run_script('probe').stdout.splitlines()[0].split('=',1)[1]
  self.assertRegex(damaged,r'^damaged:[a-f0-9]{64}$')
  self.assertEqual(self.run_script('install',prior=damaged).returncode,0)
  self.assertEqual(tool.stat().st_mode&0o777,0o755)
  self.assertEqual(self.run_script('recover',prior=damaged).returncode,0)
  self.assertEqual(tool.stat().st_mode&0o777,0o644)
 def cache_path(self):
  return self.home/'.cache/hd2fx-native/artifacts'/(self.manifest['archiveSHA256']+'.tar.xz')
 def test_verified_cache_avoids_archive_download(self):
  cache=self.cache_path();cache.parent.mkdir(parents=True);cache.write_bytes(self.archive.read_bytes());self.archive.unlink()
  r=self.run_script('install');self.assertEqual(r.returncode,0,r.stderr);self.assertTrue(self.p.is_dir())
 def test_download_retains_one_readonly_archive_and_repairs_offline(self):
  r=self.run_script('install');self.assertEqual(r.returncode,0,r.stderr)
  cache=self.cache_path()
  self.assertEqual(set(cache.parent.iterdir()),{cache})
  self.assertEqual(cache.read_bytes(),self.archive.read_bytes())
  before=cache.stat()
  self.assertEqual(before.st_mode&0o777,0o400)
  self.assertEqual(before.st_nlink,1)
  self.assertNotEqual(before.st_ino,(self.p/'proton').stat().st_ino)
  self.archive.unlink()
  (self.p/'proton').chmod(0o644)
  damaged=self.run_script('probe').stdout.splitlines()[0].split('=',1)[1]
  r=self.run_script('install',prior=damaged);self.assertEqual(r.returncode,0,r.stderr)
  self.assertEqual((self.p/'proton').stat().st_mode&0o777,0o755)
  self.assertEqual(cache.stat().st_ino,before.st_ino)
  self.assertEqual(cache.stat().st_nlink,1)
 def test_corrupt_cache_falls_back_to_verified_download(self):
  cache=self.cache_path();cache.parent.mkdir(parents=True);cache.write_bytes(b'corrupt')
  r=self.run_script('install');self.assertEqual(r.returncode,0,r.stderr);self.assertTrue(self.p.is_dir());self.assertEqual(cache.read_bytes(),b'corrupt')
 def test_symlink_cache_is_rejected(self):
  cache=self.cache_path();cache.parent.mkdir(parents=True);cache.symlink_to(self.archive)
  self.assertNotEqual(self.run_script('install').returncode,0);self.assertFalse(self.p.exists())
 def test_proxy_download_preserves_integrity_checks(self):
  r=self.run_script('install',use_proxy=True);self.assertEqual(r.returncode,0,r.stderr)
  self.assertIn(self.manifest['archiveSHA256'],self.run_script('probe').stdout)
 def add_python_cache(self):
  import py_compile
  source=self.p/'fixture_module.py';source.write_text('value=1\n');source.chmod(0o644)
  self.manifest['files']['fixture_module.py']=[hashlib.sha256(source.read_bytes()).hexdigest(),0o644]
  cache=source.parent/'__pycache__'/('fixture_module.'+sys.implementation.cache_tag+'.pyc')
  return pathlib.Path(py_compile.compile(str(source),cfile=str(cache),doraise=True))
 def test_generated_cache_does_not_invalidate_pinned_sources(self):
  self.assertEqual(self.run_script('install').returncode,0);self.add_python_cache()
  self.assertIn(self.manifest['archiveSHA256'],self.run_script('probe').stdout)
 def test_cache_cannot_hide_modified_source(self):
  self.assertEqual(self.run_script('install').returncode,0);self.add_python_cache();(self.p/'fixture_module.py').write_text('value=2\n')
  self.assertIn('proton_package=damaged:',self.run_script('probe').stdout)
 def test_unknown_module_cache_remains_a_conflict(self):
  self.assertEqual(self.run_script('install').returncode,0);cache=self.add_python_cache()
  self.manifest['files'].pop('fixture_module.py');(self.p/'fixture_module.py').unlink()
  self.assertIn('unknown',self.run_script('probe').stdout)
 def test_drift_with_generated_cache_repairs_pinned_tool(self):
  self.assertEqual(self.run_script('install').returncode,0)
  cache=self.add_python_cache()
  source=cache.parent.parent/'fixture_module.py'
  data=source.read_bytes()
  # Retain the fixture module in the approved archive used for automatic repair.
  with tarfile.open(self.archive,'r:xz') as tar:
   original=[(entry,tar.extractfile(entry).read() if entry.isfile() else None) for entry in tar.getmembers()]
  with tarfile.open(self.archive,'w:xz') as tar:
   for entry,payload in original:tar.addfile(entry,io.BytesIO(payload) if payload is not None else None)
   entry=tarfile.TarInfo(self.version+'/fixture_module.py')
   entry.size=len(data);entry.mode=0o644;tar.addfile(entry,io.BytesIO(data))
  self.manifest['archiveBytes']=self.archive.stat().st_size
  self.manifest['archiveSHA256']=hashlib.sha256(self.archive.read_bytes()).hexdigest()
  self.manifest['unpackedBytes']+=len(data)
  self.refresh_checksum()
  (self.p/'proton').chmod(0o644)
  probe=self.run_script('probe')
  fields=dict(line.split('=',1) for line in probe.stdout.splitlines())
  prior=fields['proton_package']
  self.assertRegex(prior,r'^damaged:[a-f0-9]{64}$')
  self.assertEqual(json.loads(fields['proton_diagnostic'])['reason'],'file_mode')
  repair=self.run_script('install',prior=prior)
  self.assertEqual(repair.returncode,0,repair.stderr)
  self.assertIn(self.manifest['archiveSHA256'],self.run_script('probe').stdout)
  self.assertFalse(cache.exists())
  self.assertEqual(self.run_script('recover',prior=prior).returncode,0)
  self.assertTrue(cache.exists())
 def test_symlink_runtime_cache_rejected(self):
  self.assertEqual(self.run_script('install').returncode,0);cache=self.add_python_cache();cache.unlink();cache.symlink_to(self.archive)
  self.assertIn('unknown',self.run_script('probe').stdout)
 def test_approved_metadata(self):
  m=json.loads((ROOT/'Resources/proton-je-approved.json').read_text())
  self.assertEqual(m['version'],'proton-je-11.0-20261014-3');self.assertEqual(m['archiveSHA256'],'aa5430696ca39451299e2f007ef652bc030e6419242776343d48947e21827485')
  self.assertTrue(all(not x.endswith('/') for x in m['directories']));self.assertEqual(len(m['files']),5609);self.assertEqual(len(m['links']),1896);self.assertIn('LICENSE',m['files'])
if __name__=='__main__':unittest.main(verbosity=2)
