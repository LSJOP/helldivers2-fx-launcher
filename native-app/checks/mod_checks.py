"""Exercise the real importer and the on-demand Guest worker on disposable files."""
import copy
import ctypes
import hashlib
import io
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch as mock
import uuid
import zipfile
import zlib

APP = Path(__file__).resolve().parents[1]
RES = APP / "Resources"
INSPECT = Path(os.getenv("MOD_IMPORT_CHECK", APP / "build/ModImportChecks")).resolve()
ORIGINALS = os.getenv("HD2_MOD_ORIGINALS")
BANK = "abababab01234567"
TEXTURE = 0xcd4238c6a0c69e32


def digest(data):
    return hashlib.sha256(data).hexdigest()


def patch(resource=37, kind=TEXTURE, content=b"fixture", stream=0, gpu=0):
    raw = bytearray(192)
    struct.pack_into("<III", raw, 0, 0xf0000011, 1, 1)
    struct.pack_into("<QQ", raw, 80, kind, 1)
    struct.pack_into("<QQQQQ", raw, 104, resource, kind, 192, 0, 0)
    struct.pack_into("<III", raw, 160, len(content), stream, gpu)
    return bytes(raw) + content


def mac_move(src, dest, exchange):
    # Darwin's equivalents of Linux RENAME_EXCHANGE and RENAME_NOREPLACE.
    if ctypes.CDLL(None, use_errno=True).renamex_np(os.fsencode(src), os.fsencode(dest), 2 if exchange else 4):
        raise OSError(ctypes.get_errno(), "renamex_np")


def worker():
    env = {"__name__": "fixture"}
    for script in ("graphics-mode-guest.txt", "mod-guest.txt"):
        exec(compile((RES / script).read_bytes(), script, "exec"), env)
    if sys.platform == "darwin":
        env["display_move"] = mac_move
    return env


def run_import(paths, payload=None, code=None, skip="", preview=None):
    env = dict(os.environ)
    if preview is not None:
        env["MOD_FIXTURE_PREVIEW"] = str(preview)
    env["MOD_FIXTURE_SKIP"] = skip
    if payload:
        env["MOD_FIXTURE_PAYLOAD"] = str(payload)
    p = subprocess.run([INSPECT, *paths], cwd=APP, capture_output=True, env=env, text=True, timeout=35)
    if code is not None:
        assert p.returncode == 2 and p.stdout.split()[0] == code, (p.returncode, p.stdout, p.stderr)
        return
    assert p.returncode == 0, (p.stdout, p.stderr)
    return json.loads(p.stdout)


def write_zip(path, entries):
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for key, data in entries:
            z.writestr(key, data)


def review_batch(paths, variant=None):
    env = dict(os.environ, MOD_FIXTURE_BATCH="1")
    if variant is not None:
        env["MOD_FIXTURE_VARIANT"] = str(variant)
    result = subprocess.run([INSPECT, *paths], env=env, cwd=APP, capture_output=True, text=True, timeout=35)
    assert result.returncode == 0, (result.stdout, result.stderr)
    return json.loads(result.stdout)


def rar_stored(name, data):
    # One uncompressed RAR4 member, generated locally for the system reader.
    def header(kind, flags, body):
        raw = struct.pack("<BHH", kind, flags, 7 + len(body)) + body
        return struct.pack("<H", zlib.crc32(raw) & 0xffff) + raw
    file = struct.pack("<IIBIIBBHI", len(data), len(data), 3, zlib.crc32(data), 0, 20,
                       0x30, len(name), 0o100644) + name.encode()
    return (b"Rar!\x1a\x07\x00" + header(0x73, 0, bytes(6)) + header(0x74, 0x8000, file) +
            data + header(0x7b, 0x4000, b""))


class Import(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.zip = self.root / "Model v1.2.zip"
        self.name = BANK + ".patch_2"

    def test_mixed_batch(self):
        folder = self.root / "collection"
        folder.mkdir()
        for i, name in enumerate(["Red", "Gold"]):
            sub = folder / name / "data"
            sub.mkdir(parents=True)
            (sub / self.name).write_bytes(patch(52 + i))
            (sub.parent / "manifest.json").write_text(json.dumps({"Name": name, "ModVersion": "1.0",
                                                                   "Dependencies": ["hudkit"]}))
        write_zip(folder / "White.zip", [(self.name, patch(54))])
        write_zip(self.zip, [(self.name, patch(55))])
        files = [(self.name, patch(56, stream=2, gpu=2)), (self.name + ".stream", b"12"),
                 (self.name + ".gpu_resources", b"34")]
        for name, data in files:
            (self.root / name).write_bytes(data)
        broken = self.root / "incorrect.zip"
        write_zip(broken, [(self.name, patch(88)), ("run.exe", b"ignored")])
        unknown = self.root / "unsupported.bin"
        unknown.write_bytes(b"unknown")
        review = review_batch([self.zip, folder, broken, unknown, *[self.root / k for k, _ in files[::-1]]])
        rows = {row["name"] for row in review["rows"] if row["selected"]}
        self.assertEqual(rows, {"Model", "Red", "Gold", "White", self.name})
        self.assertEqual(sorted(review["dependencies"]), ["hudkit", "mdl3"])
        self.assertEqual(review["queue"], 5)
        self.assertCountEqual([r["invalid"] for r in review["rows"] if r["invalid"]], ["unsupported", "script"])
        self.assertEqual(next(r["files"] for r in review["rows"] if r["name"] == self.name),
                         [self.name, self.name + ".gpu_resources", self.name + ".stream"])
        broken.unlink()
        unknown.unlink()
        # Selecting a loose main patch must not implicitly open either sibling.
        self.assertEqual(review_batch([self.root / self.name])["rows"][0]["invalid"], "incomplete")

    def test_batch_variants_and_confirmation(self):
        write_zip(self.zip, [("Blue/" + self.name, patch(1)), ("Gold/" + self.name, patch(2)),
                             ("manifest.json", json.dumps({"Name": "Set", "Options": ["Blue", "Gold"]}))])
        review = review_batch([self.zip])
        self.assertEqual(review["queue"], 0)
        self.assertEqual(review["rows"][0]["options"], ["Blue", "Gold"])
        selected = [review_batch([self.zip], i)["rows"][0] for i in (0, 1)]
        self.assertTrue(all(r["selected"] for r in selected))
        self.assertEqual(selected[0]["id"], selected[1]["id"])
        self.assertNotEqual(selected[0]["digest"], selected[1]["digest"])
        # Multiple manifests with the same GUID are one choice, not two installs.
        meta = json.dumps({"Name": "Alternative", "Guid": str(uuid.uuid4())})
        write_zip(self.zip, [("A/" + self.name, patch(3)), ("A/manifest.json", meta),
                             ("B/" + self.name, patch(4)), ("B/manifest.json", meta)])
        review = review_batch([self.zip])
        self.assertEqual([x["options"] for x in review["rows"]], [["A", "B"]])
        loose = [self.root / (BANK + ".patch_" + str(i)) for i in range(2)]
        for index, path in enumerate(loose):
            path.write_bytes(patch(index))
        review = review_batch(loose)
        self.assertEqual(review["queue"], 0)
        self.assertTrue(all(row["review"] and not row["selected"] for row in review["rows"]))

    def test_batch_declared_files(self):
        second = BANK + ".patch_3"
        options = [{"Name": "Ocean", "Files": [self.name]}, {"Name": "Sun", "Files": [second]}]
        def build():
            data = {"Name": "Mixed", "Options": options}
            write_zip(self.zip, [("Bundle/manifest.json", json.dumps(data)),
                                 ("Bundle/" + self.name, patch(15, gpu=1)),
                                 ("Bundle/" + self.name + ".gpu_resources", b"x"),
                                 ("Bundle/" + second, patch(16))])
        build()
        row = review_batch([self.zip])["rows"][0]
        self.assertEqual(row["options"], ["Ocean", "Sun"])
        self.assertFalse(row["selected"])
        self.assertEqual(review_batch([self.zip], 0)["rows"][0]["files"], [self.name, self.name + ".gpu_resources"])
        self.assertEqual(review_batch([self.zip], 1)["rows"][0]["files"], [second])
        for ambiguous in ["../" + second, self.name]:
            options[1]["Files"] = [ambiguous]
            build()
            self.assertEqual(review_batch([self.zip])["rows"][0]["invalid"], "options")

    def test_batch_internal_conflicts(self):
        inputs = []
        for name, data in [("Red", patch(1)), ("Copy", patch(1)), ("Blue", patch(1, content=b"other")),
                           ("Green v1.0", patch(2)), ("Green v2.0", patch(3))]:
            target = self.root / (name + ".zip")
            write_zip(target, [(self.name, data)])
            inputs.append(target)
        rows = review_batch(inputs)["rows"]
        self.assertEqual(rows[1]["duplicate"], "Red")
        self.assertEqual(rows[0]["overlap"], ["Blue"])
        self.assertEqual(rows[2]["overlap"], ["Red"])
        self.assertEqual([r["conflict"] for r in rows[-2:]], ["version", "version"])

    def test_nested_and_paired(self):
        parts = [(self.name, patch(stream=2, gpu=3)), (self.name + ".stream", b"12"),
                 (self.name + ".gpu_resources", b"345"), (BANK + ".patch", patch(38))]
        meta = {"Name": "Example", "Author": "Tester", "Version": 1, "ModVersion": "1.2", "Guid": str(uuid.uuid4())}
        parts += [("manifest.json", json.dumps(meta).encode())]
        write_zip(self.zip, [("Wrapper/data/" + k, v) for k, v in parts])
        top = self.root / "files" / "data"
        top.mkdir(parents=True)
        for name, value in parts:
            (top / name).write_bytes(value)
        result = run_import([self.zip])
        self.assertEqual(result, run_import([top.parent]))
        self.assertEqual((result[0]["author"], result[0]["version"]), ("Tester", "1.2"))
        self.assertEqual(len(result[0]["files"]), 4)

    def test_bad_archives(self):
        link = zipfile.ZipInfo("link")
        link.create_system = 3
        link.external_attr = 0o120777 << 16
        for entries, code in [
                ([("../" + self.name, patch())], "unsafe"), ([("/x", b"")], "unsafe"),
                ([("C:/x", b"")], "unsafe"), ([(link, b"x")], "unsafe"),
                ([("Top/file", b""), ("top/other", b"")], "unsafe"),
                ([("e\u0301/file", b""), ("\u00e9/other", b"")], "unsafe"),
                ([("x.txt", bytes(2 << 20))], "unsafe"),
                ([(str(i), b"") for i in range(2049)], "unsafe"),
                ([(self.name, patch()), ("install.sh", b"exit 0")], "script"),
                ([(self.name, patch(kind=0xa14e8dfa2cd117e2))], "script"),
                ([(self.name, patch(stream=5))], "incomplete"),
                ([(self.name + ".stream", b"1")], "incomplete"),
                ([(self.name, b"not a patch")], "invalid"),
                ([(self.name, patch()), ("alt/" + self.name, patch(38))], "options")]:
            with self.subTest(code=code, name=entries[0][0]):
                write_zip(self.zip, entries)
                run_import([self.zip], code=code)
        write_zip(self.zip, [(self.name, patch())])
        raw = bytearray(self.zip.read_bytes())
        raw[30] ^= 1
        self.zip.write_bytes(raw)
        run_import([self.zip], code="unsafe")
        raw[30] ^= 1
        raw[14] ^= 1
        raw[raw.index(b"PK\x01\x02") + 16] ^= 1
        self.zip.write_bytes(raw)
        run_import([self.zip], code="invalid")

    def test_linked_folder(self):
        folder = self.root / "dir"
        folder.mkdir()
        src = self.root / "outside"
        src.write_bytes(patch())
        item = folder / self.name
        item.symlink_to(src)
        run_import([folder], code="unsafe")
        item.unlink()
        os.link(src, item)
        run_import([folder], code="unsafe")

    def test_loose_patch_and_archive_formats(self):
        src = self.root / self.name
        src.write_bytes(patch())
        expected, = run_import([src])
        target = self.root / "Wrapped v1.1.7.7z"
        subprocess.run(["/usr/bin/bsdtar", "--format=7zip", "-cf", target, "-C", self.root, self.name],
                       check=True, env=dict(os.environ, COPYFILE_DISABLE="1"))
        rar = self.root / "Wrapped v1.1.7.rar"
        rar.write_bytes(rar_stored(self.name, patch()))
        items = [rar, target]
        for suffix, mode in (("tar", "w"), ("tar.gz", "w:gz"), ("tgz", "w:gz"),
                             ("tar.bz2", "w:bz2"), ("tar.xz", "w:xz")):
            dest = self.root / ("Wrapped v1.1.7." + suffix)
            with tarfile.open(dest, mode) as out:
                out.add(src, "./payload/" + self.name)
            items.append(dest)
        for path in items:
            with self.subTest(path=path.name):
                mod, = run_import([path])
                self.assertEqual(mod["files"], expected["files"])
                self.assertEqual((mod["name"], mod["version"]), ("Wrapped", "1.1.7"))
        src.write_bytes(patch(stream=2))
        side = self.root / (self.name + ".stream")
        side.write_bytes(b"ab")
        run_import([src], code="incomplete")
        self.assertEqual(len(run_import([src, side])[0]["files"]), 2)
        run_import([side], code="incomplete")

    def test_non_zip_safety(self):
        target = self.root / "file.tar"
        for name, kind in (("../" + self.name, tarfile.REGTYPE), ("/root", tarfile.REGTYPE),
                           ("file", tarfile.SYMTYPE), ("file", tarfile.LNKTYPE), ("named", tarfile.FIFOTYPE)):
            with tarfile.open(target, "w") as out:
                item = tarfile.TarInfo(name)
                item.type = kind
                if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE):
                    item.linkname = "../foreign"
                out.addfile(item)
            run_import([target], code="unsafe")
        with tarfile.open(target, "w") as out:
            for name in (self.name, self.name.upper()):
                info = tarfile.TarInfo(name)
                info.size = len(patch())
                out.addfile(info, io.BytesIO(patch()))
        run_import([target], code="unsafe")
        target = self.root / "bad.rar"
        target.write_bytes(rar_stored(self.name, patch())[:-21])
        run_import([target], code="invalid")
        write_zip(target, [(self.name, patch())])
        run_import([target], code="invalid")

    def test_declared_dependencies(self):
        for deps, error in ((["MDL3", "HD2 Data Hub"], None), ({"hub": "0.7.5", "MDL3": "3.6.0-dev.1"}, None),
                            ([{"Name": "HD2 Data Hub"}, {"Id": "mdl3", "Version": "3.6.0-dev.1"}], None),
                            (["unknown"], "missing"), ({"hub": "0.6.0"}, "version"),
                            ([{"Name": "MDL3", "Source": "https://example.net"}], "missing")):
            write_zip(self.zip, [(self.name, patch()), ("manifest.json", json.dumps({"Dependencies": deps}))])
            result = run_import([self.zip], code=error)
            if not error:
                self.assertEqual(result[0]["requires"], {"hub": "0.7.5", "mdl3": "3.6.0-dev.1"})


class Interrupted(BaseException):
    pass


class Transaction(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.env = worker()
        self.home = Path(temp.name).resolve()
        self.apps = self.home / ".local/share/Steam/steamapps"
        self.data = self.apps / "common/Helldivers 2/data"
        self.data.mkdir(parents=True)
        self.prefix = self.apps / "compatdata/553850-proton-fx-reclaim/pfx/drive_c"
        self.prefix.mkdir(parents=True)
        self.build = "27243501"
        self.target = "0" * 64
        self.catalog = json.loads((RES / "mod-catalog.json").read_text())
        self.parts = {}
        for spec in self.catalog["items"]:
            if not spec["files"]:
                continue
            key = spec["id"]
            payload = b""
            for f in spec["files"]:
                data = (key.encode() if f["bytes"] else b"")
                if not ORIGINALS or spec["role"] in ("legacyPlugin", "legacySupport"):
                    f.update(sha=digest(data), bytes=len(data))
                payload += data
            self.parts[key] = (dict(self.env["labels"](spec), files=spec["files"]), payload)
        if ORIGINALS:
            payload = self.home / "original"
            packages = run_import(sorted(Path(ORIGINALS).glob("*.zip")), payload)
            self.assertEqual({p["id"] for p in packages}, {"ping", "hub", "mdl3"})
            with payload.open("rb") as src:
                for p in packages:
                    self.parts[p["id"]] = (p, src.read(sum(f["bytes"] for f in p["files"])))
            kept = self.home / "reuse"
            only = run_import(sorted(Path(ORIGINALS).glob("*.zip")), kept, skip="hub")
            self.assertEqual({p["id"] for p in only}, {"ping", "mdl3"})
            self.assertEqual(kept.read_bytes(), b"".join(self.parts[p["id"]][1] for p in only))
            only_hub = run_import(sorted(Path(ORIGINALS).glob("MDL3*.zip")), skip="mdl3")
            self.assertEqual(only_hub, [self.parts["hub"][0]])
        self.verify = lambda: None
        self.error = self.env["Refused"]

    def inventory(self):
        return self.env["Inventory"]((self.home, self.apps, self.build, self.target), self.catalog, self.verify)

    def call(self, action, *ids, upload=(), **params):
        inv = self.inventory()
        req = dict(token=inv.token, operation=action, ids=list(ids))
        req.update(params)
        if upload:
            packages, blocks = zip(*(self.parts[k] for k in upload))
            data = b"".join(blocks)
            req.update(transfer=uuid.uuid4().hex, size=len(data), sha=digest(data), packages=copy.deepcopy(packages))
            path = Path(inv.execute(req, True)["upload"])
            path.write_bytes(data)
        self.inventory().execute(req)
        return self.inventory().report()

    def p0(self):
        result = self.call("install", upload=("ping", "hub", "mdl3"))
        self.assertEqual([x["id"] for x in result["items"]], ["hub", "ping", "mdl3"])
        self.assertEqual(len(list(self.data.iterdir())), 8)
        for i, key in enumerate(["hub", "ping", "mdl3"]):
            for f in self.parts[key][0]["files"]:
                name = f["key"].replace("patch_0", f"patch_{i}")
                self.assertEqual(digest((self.data / name).read_bytes()), f["sha"])
        return result

    def asset(self, label, resource, version="1.0"):
        z = self.home / (label + " v" + version + ".zip")
        out = self.home / uuid.uuid4().hex
        write_zip(z, [(BANK + ".patch_0", patch(resource, content=label.encode() + version.encode()))])
        package = run_import([z], out)[0]
        self.parts[label] = (package, out.read_bytes())
        return package["id"]

    def install_queue(self, inputs, *, fail_once=None, stop_after=None):
        # Drive the same Swift queue and per-item worker used in the App. Only
        # this temporary directory stands in for the verified Guest target.
        env = dict(os.environ, MOD_FIXTURE_BATCH="1", MOD_FIXTURE_QUEUE="1", MOD_FIXTURE_RETRY="1")
        if stop_after is not None:
            env["MOD_FIXTURE_STOP"] = str(stop_after)
        inv = self.inventory().report()
        messages, operations = [], []
        with subprocess.Popen([INSPECT, *inputs], env=env, cwd=APP, text=True, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
            try:
                print(json.dumps(inv), file=process.stdin, flush=True)
                for line in process.stdout:
                    entry = json.loads(line)
                    if "install" not in entry:
                        messages.append(entry)
                        continue
                    self.assertEqual(entry["token"], self.inventory().token)
                    self.assertFalse(entry["approve"])
                    item, path = entry["install"], Path(entry["payload"])
                    self.assertTrue(path.parent.name.startswith("HD2Mod-") and path.is_file() and not path.is_symlink())
                    name = item["name"]
                    operations.append(name)
                    self.parts[name] = (item, path.read_bytes())
                    if name == fail_once:
                        fail_once = None
                        before = {p.name: p.read_bytes() for p in self.data.iterdir()}
                        cls = self.env["Inventory"]
                        exchange = cls.exchange
                        injected = False
                        def fail(obj, step, slot):
                            nonlocal injected
                            exchange(obj, step, slot)
                            if not injected:
                                injected = True
                                raise OSError("injected single-item failure")
                        with mock.object(cls, "exchange", fail), self.assertRaisesRegex(self.error, "restored"):
                            self.call("install", upload=(name,))
                        self.assertEqual(before, {p.name: p.read_bytes() for p in self.data.iterdir()})
                        print("error=restored", file=process.stdin, flush=True)
                    else:
                        result = self.call("install", upload=(name,))
                        print(json.dumps(result), file=process.stdin, flush=True)
            finally:
                process.stdin.close()
            self.assertEqual(process.wait(timeout=15), 0, process.stderr.read()[:280])
        self.assertEqual(len(messages), 3)
        return messages, operations

    def test_independent_batch_transactions(self):
        prior = self.asset("Prior", 12)
        self.call("install", upload=("Prior",))
        paths = []
        for index, name in enumerate(["A", "B", "C"]):
            archive = self.home / (name + ".zip")
            write_zip(archive, [(BANK + ".patch_0", patch(20 + index))])
            paths.append(archive)
        paths.append(self.home / "Prior v1.0.zip")
        (plan, first, retry), operations = self.install_queue(paths, fail_once="B")
        self.assertEqual(operations, ["A", "B", "C", "B"])
        self.assertEqual(plan["rows"][-1]["duplicate"], "Prior")
        self.assertEqual((first["success"], first["failed"], first["skipped"]), (2, 1, 1))
        self.assertEqual((retry["success"], retry["failed"]), (1, 0))
        installed = self.inventory().report()["items"]
        self.assertEqual([i["name"] for i in installed], ["Prior", "A", "C", "B"])
        self.assertEqual(len(installed[1]["resourceKeys"]), 1)
        self.call("remove", *[i["id"] for i in installed if i["id"] != prior])
        self.assertEqual((self.data / (BANK + ".patch_0")).read_bytes(), self.parts["Prior"][1])

    def test_batch_stop_and_resume(self):
        paths = []
        for index, name in enumerate(["First", "Second", "Third"]):
            archive = self.home / (name + ".zip")
            write_zip(archive, [(BANK + ".patch_0", patch(41 + index))])
            paths.append(archive)
        (_, first, resumed), operations = self.install_queue(paths, stop_after=1)
        self.assertEqual((first["success"], first["skipped"], first["cancelled"]), (1, 2, True))
        self.assertEqual((resumed["success"], resumed["cancelled"]), (2, False))
        self.assertEqual(operations, ["First", "Second", "Third"])
        self.assertTrue(all(item["filesOK"] for item in self.inventory().report()["items"]))

    def test_author_lifecycle_and_config(self):
        self.p0()
        before = {p.name: p.read_bytes() for p in self.data.iterdir()}
        with self.assertRaisesRegex(self.error, "shared"):
            self.call("remove", "mdl3")
        self.call("disable", "ping")
        self.assertEqual(len(list(self.data.iterdir())), 5)
        self.call("enable", "ping")
        self.assertEqual(before, {p.name: p.read_bytes() for p in self.data.iterdir()})
        self.call("disableAll")
        self.assertFalse(any(self.data.iterdir()))
        self.call("enable", "ping")
        cfg = self.inventory().path("MDL.cfg")
        cfg.parent.mkdir(parents=True)
        cfg.write_text("return {}")
        result = self.call("remove", "ping", includeUnused=True)
        self.assertFalse(result["items"] or any(self.data.iterdir()))
        self.assertEqual(cfg.read_text(), "return {}")
        self.assertFalse(any(self.inventory().root.glob("blob-*")))

    def test_no_bundled_third_party_archives(self):
        stage = runpy.run_path(str(APP / "script/stage_featured_mods.py"))["stage"]
        folder = self.home / "Featured"
        for verify in (False, True):
            stage(self.home, verify)
            self.assertFalse(folder.exists())
        folder.mkdir()
        for name in ("session.zip", "hudkit.zip", "supplies.zip", "reminder.zip", "unexpected"):
            stale = folder / name
            stale.write_bytes(b"fixture-stale")
            for verify in (False, True):
                with self.assertRaisesRegex(ValueError, "Unapproved Featured"):
                    stage(self.home, verify)
                self.assertEqual(stale.read_bytes(), b"fixture-stale")
            stale.unlink()
        folder.rmdir()
        folder.symlink_to(self.data)
        with self.assertRaisesRegex(ValueError, "Invalid app resource"):
            stage(self.home, False)
        self.assertFalse(any(self.data.iterdir()))

    def test_legacy_archive_scope_and_shared_components(self):
        # These synthetic payloads stand in for the old user-owned files.
        # Simulate an old inventory and verify the reader never edits its labels.
        self.call("install", upload=("session", "hudkit", "mdl3"))
        self.call("install", upload=("supplies", "hub"))
        inv = self.inventory()
        old = inv.db
        for key in ("session", "supplies", "hudkit"):
            item = old["mods"][key]
            item.update(author="HD2FX", name="FX " + item["name"])
        receipt = inv.root / "inventory.json"
        receipt.write_text(self.env["encoded"](old))
        previous = receipt.read_bytes()
        result = self.inventory().report()
        self.assertEqual(receipt.read_bytes(), previous)
        for item in result["items"]:
            if item["id"] in ("session", "supplies", "hudkit"):
                self.assertTrue(item["filesOK"])
                self.assertEqual(item["author"], "Unverified")
                self.assertFalse(item["name"].startswith("FX "))
                self.assertFalse(item["changed"])
        for key in ("session", "supplies", "hudkit", "reminder"):
            spec = next(e for e in self.catalog["items"] if e["id"] == key)
            self.assertIn(spec["role"], ("legacyPlugin", "legacySupport"))
            self.assertNotEqual(spec["license"], "project")
            self.assertFalse(spec.get("download"))
            alias = copy.deepcopy(self.parts[key][0])
            alias.update(author="HD2FX", name="FX " + alias["name"])
            self.assertTrue(self.env["pinned"](alias, spec))
            alias["files"][0]["sha"] = digest(b"fixture-foreign")
            self.assertFalse(self.env["pinned"](alias, spec))
        self.assertEqual(self.inventory().db["order"], ["hub", "hudkit", "session", "supplies", "mdl3"])
        self.call("disable", "supplies")
        with self.assertRaisesRegex(self.error, "shared"):
            self.call("remove", "hub")
        self.call("remove", "session", includeUnused=True)
        self.assertEqual(self.inventory().db["order"], ["hub", "hudkit", "supplies", "mdl3"])
        self.call("disableAll")
        self.assertFalse(any(self.data.iterdir()))
        self.call("enable", "supplies")
        self.assertEqual(len(list(self.data.iterdir())), 11)
        self.call("restore")
        self.assertFalse(any(self.data.iterdir()))
        self.call("remove", *self.inventory().db["order"])
        self.assertFalse(any(self.inventory().root.glob("blob-*")))
        self.assertFalse(self.call("scan")["items"])

    def test_runtime_receipt_preserves_modified_and_preexisting_files(self):
        paths = self.catalog["items"][1]["runtimeFiles"]
        for name in paths:
            paths[name] = [len(name.encode()), digest(name.encode())]
        present = "ProgramData/MDL3/config.json"
        edited = "ProgramData/MDL/Helldivers2/Languages/en.json"
        old = self.prefix / present
        old.parent.mkdir(parents=True)
        old.write_text(present)
        self.p0()
        for name in paths:
            path = self.prefix / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if name != present:
                path.write_text("!" * len(name) if name == edited else name)
        notes = old.parent / "my-config.json"
        notes.write_text("user")
        self.call("remove", "ping", includeUnused=True)
        self.assertEqual(notes.read_text(), "user")
        self.assertEqual({k for k in paths if (self.prefix / k).exists()}, {present, edited})
        self.assertFalse(self.inventory().db["runtime"])

    def test_preview_duplicate_while_disabled_and_unknown_bank(self):
        item = self.asset("source", 42)
        self.call("install", upload=("source",))
        self.call("disable", item)
        original = self.home / "source v1.0.zip"
        renamed = self.home / "another.zip"
        shutil.copyfile(original, renamed)
        preview = self.home / "scan.json"
        preview.write_text(json.dumps(self.call("scan")))
        run_import([renamed], preview=preview, code="duplicate")
        package, = run_import([renamed])
        self.parts["other"] = package, self.parts["source"][1]
        with self.assertRaisesRegex(self.error, "duplicate"):
            self.call("install", upload=("other",))
        self.call("remove", item)
        manual = self.data / (BANK + ".patch_0")
        manual.write_bytes(b"third party")
        preview.write_text(json.dumps(self.call("scan")))
        run_import([renamed], preview=preview, code="unindexed")
        self.assertEqual(manual.read_bytes(), b"third party")

    def test_no_incidental_removal_of_unrelated_components(self):
        local = self.asset("unrelated", 62)
        self.call("install", upload=("unrelated", "hub", "mdl3"))
        self.call("remove", local, includeUnused=True)
        self.assertEqual(self.inventory().db["order"], ["hub", "mdl3"])
        self.call("remove", "hub", "mdl3")
        self.assertFalse(any(self.data.iterdir()))

    def test_repair_is_scoped_and_never_replaces_a_changed_file(self):
        self.p0()
        original = {p: (p.stat().st_ino, p.read_bytes()) for p in self.data.iterdir()}
        path = self.data / "9ba626afa44a3aa3.patch_0"
        _, raw = original.pop(path)
        path.unlink()
        report = self.call("scan")
        self.assertEqual([i["id"] for i in report["items"] if i["repairable"]], ["hub"])
        with self.assertRaisesRegex(self.error, "changed"):
            self.call("repair", "mdl3")
        self.call("repair", "hub")
        self.assertEqual(path.read_bytes(), raw)
        self.assertTrue(all((p.stat().st_ino, p.read_bytes()) == value for p, value in original.items()))
        path.write_bytes(b"user replacement")
        with self.assertRaisesRegex(self.error, "changed"):
            self.call("repair", "hub")
        self.assertEqual(path.read_bytes(), b"user replacement")

    def test_custom_shared_dependency(self):
        local = self.asset("Dependent", 55)
        self.parts["Dependent"][0]["requires"] = {"hub": "0.7.5"}
        with self.assertRaisesRegex(self.error, "missing"):
            self.call("install", upload=("Dependent", "hub"))
        result = self.call("install", upload=("Dependent", "hub", "mdl3"))
        self.assertEqual(result["items"][0]["requiredBy"], ["Dependent"])
        loader = next(p for p, (owner, _) in self.inventory().db["placements"].items()
                      if owner == "mdl3" and p.endswith(".patch_1"))
        (self.data / loader).unlink()
        self.assertEqual({x["id"] for x in self.call("scan")["items"] if x["dependencyIssue"]}, {local, "hub"})
        self.assertFalse(any(i["dependencyIssue"] for i in self.call("repair", "mdl3")["items"]))
        self.call("disable", local)
        with self.assertRaisesRegex(self.error, "shared"):
            self.call("remove", "hub")
        self.call("disableAll")
        self.assertTrue(all(i["enabled"] for i in self.call("enable", local)["items"]))
        self.assertFalse(self.call("remove", local, includeUnused=True)["items"])

    def test_component_update_uses_only_the_new_catalog_pin(self):
        self.p0()
        before = self.inventory().db["placements"]
        hub = next(x for x in self.catalog["items"] if x["id"] == "hub")
        # Synthetic replacement with its own identity. Never edit an author package.
        raw = b"next local component fixture"
        hub["version"] = "fixture-2"
        hub["files"] = [dict(f, sha=digest(raw), bytes=len(raw)) if f["key"].endswith(".patch_0") else
                        dict(f, sha=digest(b""), bytes=0) for f in hub["files"]]
        with self.assertRaisesRegex(self.error, "version"):
            self.call("install", upload=("hub",))
        self.parts["new"] = (dict(self.env["labels"](hub), files=hub["files"]), raw)
        result = self.call("install", upload=("new",))
        self.assertEqual([x["version"] for x in result["items"] if x["id"] == "hub"], ["fixture-2"])
        after = self.inventory().db["placements"]
        for name, state in before.items():
            if state[0] != "hub":
                self.assertEqual(state, after[name])

    def test_explicit_cleanup(self):
        self.p0()
        cfg = self.inventory().path("MDL.cfg")
        cfg.parent.mkdir(parents=True)
        cfg.write_text("return {}")
        dll = self.inventory().path("mdl_core.dll")
        dll.parent.mkdir(parents=True)
        dll.write_bytes(b"native")
        with self.assertRaisesRegex(self.error, "changed"):
            self.call("remove", "ping", includeUnused=True, cleanConfig=True)
        self.catalog["items"][1]["nativeSHA"] = digest(b"native")
        self.call("remove", "ping", includeUnused=True, cleanConfig=True)
        self.assertFalse(cfg.exists() or dll.exists())

    def test_deps_and_cycles(self):
        with self.assertRaisesRegex(self.error, "missing"):
            self.call("install", upload=("ping",))
        self.catalog["items"][1]["requires"] = {"ping": "0.1.3"}
        with self.assertRaisesRegex(self.error, "cycle"):
            self.call("install", upload=("ping", "mdl3"))
        self.catalog["items"][1]["requires"] = {}
        self.catalog["items"][0]["requires"] = {"mdl3": "100"}
        with self.assertRaisesRegex(self.error, "version"):
            self.call("install", upload=("ping", "mdl3"))
        self.assertFalse(any(self.data.iterdir()))

    def test_external_read_only_adoption_and_restore(self):
        for i, key in enumerate(["hub", "ping", "mdl3"]):
            package, raw = self.parts[key]
            for f in package["files"]:
                path = self.data / f["key"].replace("patch_0", f"patch_{i}")
                path.write_bytes(raw[:f["bytes"]])
                raw = raw[f["bytes"]:]
        if ORIGINALS:
            # An optional, privately localized Ping remains the user's own
            # copy. Only the independently pinned digest is tracked.
            localized = Path(ORIGINALS) / "可选中文标签" / "9ba626afa44a3aa3.patch_1"
            if localized.is_file():
                self.assertEqual(digest(localized.read_bytes()), self.catalog["items"][0]["localizedSHA"])
                shutil.copyfile(localized, self.data / localized.name)
                self.assertTrue(next(i for i in self.call("scan")["items"] if i["id"] == "ping")["localized"])
        orig = {p.name: p.read_bytes() for p in self.data.iterdir()}
        self.assertTrue(all(x["origin"] == "external" for x in self.call("scan")["items"]))
        self.assertFalse(self.inventory().root.exists())
        with self.assertRaisesRegex(self.error, "stale"):
            self.call("remove", "ping")
        self.call("adopt", "mdl3", "ping", "hub")
        self.call("disableAll")
        self.assertFalse(any(self.data.iterdir()))
        result = self.call("restore")
        self.assertTrue(result["external"])
        self.assertEqual(orig, {p.name: p.read_bytes() for p in self.data.iterdir()})

    def test_identity_running_and_version(self):
        self.p0()
        token = self.inventory().token
        self.target = "1" * 64
        with self.assertRaisesRegex(self.error, "target"):
            self.call("disableAll")
        self.target = "0" * 64
        self.verify = lambda: self.env["check"](False, "running")
        with self.assertRaisesRegex(self.error, "running"):
            self.call("remove", "ping")
        self.verify = lambda: None
        self.build = "99999999"
        self.assertTrue(all(x["stale"] for x in self.call("scan")["items"]))
        with self.assertRaisesRegex(self.error, "stale"):
            self.call("disableAll", token=token)
        name = self.data / "9ba626afa44a3aa3.patch_1"
        name.unlink()
        self.assertTrue(self.call("scan")["items"][1]["changed"])
        self.call("reapply")
        self.assertTrue(name.exists())
        name.write_bytes(b"external")
        with self.assertRaisesRegex(self.error, "changed"):
            self.call("remove", "ping")
        self.assertEqual(name.read_bytes(), b"external")

    def test_library_and_process_guards(self):
        # Use the real binding and dispatch with synthetic procfs/pgrep observations.
        steam = self.apps.parent
        library = self.apps / "libraryfolders.vdf"
        library.write_text(f'"path"\t"{steam}"\n')
        manifest = self.apps / "appmanifest_553850.acf"
        valid = '"appid" "553850"\n"StateFlags" "4"\n"installdir" "Helldivers 2"\n"buildid" "27243501"\n'
        manifest.write_text(valid)
        (self.data.parent / "bin").mkdir()
        (self.data.parent / "bin/helldivers2.exe").write_bytes(b"fixture")
        boot = str(uuid.uuid4())
        identity = {"/etc/machine-id": "1" * 32, "/proc/sys/kernel/random/boot_id": boot}

        def dispatch():
            return self.env["run_mods"](boot, self.target, self.catalog, dict(operation="scan"))

        with mock.object(Path, "home", return_value=self.home), \
                mock.object(Path, "read_text", lambda path: identity[str(path)]), \
                mock("subprocess.run", return_value=subprocess.CompletedProcess([], 1, b"")) as probe:
            self.assertEqual(dispatch()["result"]["build"], self.build)
            for bad in (valid.replace("553850", "123"), valid.replace('"4"', '"1026"'), valid * 2):
                manifest.write_text(bad)
                with self.assertRaises(self.error):
                    dispatch()
            manifest.write_text(valid)
            other = self.home / "second"
            (other / "steamapps").mkdir(parents=True)
            (other / "steamapps" / manifest.name).write_text(valid)
            library.write_text(f'"path"\t"{steam}"\n"path"\t"{other}"\n')
            with self.assertRaisesRegex(self.error, "target"):
                dispatch()
            library.write_text(f'"path"\t"{steam}"\n')
            for code, msg in [(0, b"123 helldivers2.exe"), (2, b"")]:
                probe.return_value = subprocess.CompletedProcess([], code, msg)
                with self.assertRaisesRegex(self.error, "running"):
                    dispatch()
        self.assertFalse(self.inventory().root.exists())

    def test_no_old_backup_after_game_update(self):
        self.p0()
        root = self.inventory().root
        # Simulate an exact external group on a game library with no inventory.
        root.rename(root.with_name("fixture"))
        self.call("adopt", "hub", "ping", "mdl3")
        self.call("disableAll")
        self.build = "27243502"
        self.assertTrue(all(x["stale"] for x in self.call("scan")["items"]))
        with self.assertRaisesRegex(self.error, "update"):
            self.call("enable", "ping")
        self.assertTrue(all(not x["enabled"] and not x["stale"] for x in self.call("reapply")["items"]))
        self.call("enable", "ping")
        self.call("disableAll")
        with self.assertRaisesRegex(self.error, "update"):
            self.call("restore")
        self.assertFalse(any(self.data.iterdir()))

    def test_low_space_disconnect_and_damaged_receipt(self):
        obj = self.inventory()
        req = dict(operation="install", transfer=uuid.uuid4().hex, size=10, token=obj.token)
        full = shutil.disk_usage(self.home)._replace(free=0)
        with mock("shutil.disk_usage", return_value=full), self.assertRaisesRegex(self.error, "space"):
            obj.execute(req, True)
        path = Path(obj.execute(req, True)["upload"])
        path.write_bytes(b"partial")
        self.assertTrue(self.call("scan")["pending"])
        self.assertFalse(self.call("recover")["pending"])
        self.assertFalse(path.exists())
        self.p0()
        inv = self.inventory()
        db = inv.db
        one = next(iter(db["placements"]))
        db["placements"][one][1][2] = "1" * 64
        inv.path("inventory.json").write_text(json.dumps(db))
        with self.assertRaisesRegex(self.error, "damaged"):
            self.call("disableAll")
        self.assertEqual(len(list(self.data.iterdir())), 8)

    def test_shared_loader_reuse_and_repeated_import(self):
        self.call("install", upload=("hub", "mdl3"))
        self.call("install", upload=("hub", "mdl3", "ping"))
        with self.assertRaisesRegex(self.error, "duplicate"):
            self.call("install", upload=("hub", "mdl3", "ping"))
        before = self.inventory().db["placements"]
        self.call("disable", "ping")
        self.call("enable", "ping")
        self.assertEqual(len(before), len(self.inventory().db["placements"]))
        self.call("remove", "hub", includeUnused=True)
        self.assertEqual({x["id"] for x in self.call("scan")["items"]}, {"ping", "mdl3"})
        self.call("remove", "ping", includeUnused=True)
        self.assertFalse(any(self.data.iterdir()))

    def test_order_update_and_conflict(self):
        a, b = self.asset("A", 17), self.asset("B", 19)
        self.call("install", upload=("A", "B"))
        dest = self.data / (BANK + ".patch_0")
        self.assertEqual(dest.read_bytes(), self.parts["A"][1])
        self.call("down", a)
        self.assertEqual(dest.read_bytes(), self.parts["B"][1])
        self.call("undoOrder")
        old = dest.read_bytes()
        self.assertEqual(self.asset("A", 17, "2.0"), a)
        self.call("install", upload=("A",))
        self.assertNotEqual(dest.read_bytes(), old)
        self.call("rollback", a)
        self.assertEqual(dest.read_bytes(), old)
        c = self.asset("C", 17)
        with self.assertRaisesRegex(self.error, "overlap"):
            self.call("install", upload=("C",))
        self.call("install", upload=("C",), acceptOverlap=True)
        self.call("disable", c)
        self.call("enable", c)
        self.call("remove", a, b, c)
        self.assertFalse(any(self.data.iterdir()))
        dest.write_bytes(b"external")
        with self.assertRaisesRegex(self.error, "unindexed"):
            self.call("install", upload=("C",), acceptOverlap=True)
        self.assertEqual(dest.read_bytes(), b"external")

    def test_drag_edges_dates_defaults_and_overlap_winner(self):
        a, b, c = self.asset("A", 11), self.asset("B", 12), self.asset("C", 11)
        first = self.call("install", upload=("A", "B"))
        self.assertTrue(all(x["installedAt"] == x["updatedAt"] for x in first["items"]))
        self.call("install", upload=("C",), acceptOverlap=True)
        initial = {p.name: p.read_bytes() for p in self.data.iterdir()}
        with self.assertRaisesRegex(self.error, "overlap"):
            self.call("move", a, c)
        self.assertEqual(initial, {p.name: p.read_bytes() for p in self.data.iterdir()})
        moved = self.call("move", a, c, acceptOverlap=True)
        self.assertTrue(moved["canResetOrder"] and moved["canUndoOrder"])
        self.assertEqual([x["id"] for x in moved["items"]], [b, c, a])
        self.assertEqual((self.data / (BANK + ".patch_0")).read_bytes(), self.parts["B"][1])
        with self.assertRaisesRegex(self.error, "overlap"):
            self.call("resetOrder")
        reset = self.call("resetOrder", acceptOverlap=True)
        self.assertFalse(reset["canResetOrder"])
        self.assertEqual(initial, {p.name: p.read_bytes() for p in self.data.iterdir()})
        self.asset("A", 11, "2.0")
        changed = self.call("install", upload=("A",), acceptOverlap=True)["items"][0]
        self.assertEqual(changed["installedAt"], first["items"][0]["installedAt"])
        self.assertGreater(changed["updatedAt"], changed["installedAt"])
        self.call("remove", a, b, c)
        self.assertFalse(list(self.data.iterdir()))

    def test_order_protects_prerequisites_and_preserves_legacy_receipts(self):
        self.call("install", upload=("supplies", "session", "hudkit", "hub", "mdl3"))
        before = self.inventory().db["order"]
        self.assertEqual(before, ["hub", "hudkit", "supplies", "session", "mdl3"])
        for source, target in (("session", "hudkit"), ("mdl3", "session"), ("hub", "supplies")):
            with self.assertRaisesRegex(self.error, "order"):
                self.call("move", source, target)
        self.assertEqual(self.inventory().db["order"], before)
        obj = self.inventory()
        legacy = obj.db
        del legacy["defaultOrder"]
        for item in legacy["mods"].values():
            del item["installedAt"], item["updatedAt"]
        (obj.root / "inventory.json").write_text(self.env["encoded"](legacy))
        moved = self.call("move", "session", "supplies")
        self.assertTrue(moved["canResetOrder"])
        self.assertTrue(all(x["installedAt"] is None for x in moved["items"]))
        self.call("resetOrder")
        self.assertEqual(self.inventory().db["order"], before)
        self.call("remove", *before)

    @unittest.skipUnless(os.getenv("MOD_ONLINE_STAGED"), "requires explicit public downloads")
    def test_online_install(self):
        folder = Path(os.environ["MOD_ONLINE_STAGED"]).resolve()
        self.catalog = json.loads((RES / "mod-catalog.json").read_text())
        packages = json.loads((folder / "packages.json").read_text())
        with (folder / "payload.bin").open("rb") as stream:
            for p in packages:
                self.parts[p["id"]] = (p, stream.read(sum(f["bytes"] for f in p["files"])))
            self.assertEqual(stream.read(), b"")
        selection = tuple(p["id"] for p in packages)
        self.assertEqual(set(selection), {"reminder", "hudkit", "mdl3"})
        original = self.data / "game-original"
        original.write_bytes(b"preserve")
        installed = self.call("install", upload=selection)
        self.assertEqual([x["id"] for x in installed["items"]], ["hudkit", "reminder", "mdl3"])
        if os.getenv("MOD_REVIEW_LIBRARY"):
            subprocess.run([APP / "build/ModDirectoryChecks", "--offline", os.environ["MOD_REVIEW_LIBRARY"]],
                           cwd=APP, input=json.dumps(installed), text=True, check=True, timeout=15)
        for item in installed["items"]:
            spec = self.parts[item["id"]][0]
            self.assertEqual(sorted(digest((self.data / name).read_bytes()) for name in item["files"]),
                             sorted(f["sha"] for f in spec["files"]))
        with self.assertRaisesRegex(self.error, "shared"):
            self.call("remove", "hudkit")
        self.call("disable", "reminder")
        self.call("enable", "reminder")
        self.call("remove", "reminder", includeUnused=True)
        self.assertEqual(list(self.data.iterdir()), [original])
        self.assertEqual(original.read_bytes(), b"preserve")

    def test_profile_order_shared_dependencies_and_atomic_restore(self):
        a, b = self.asset("A", 11), self.asset("B", 12)
        self.parts["A"][0]["requires"] = {"mdl3": "3.6.0-dev.1"}
        self.call("install", upload=("A", "B", "mdl3"))
        original = {p.name: p.read_bytes() for p in self.data.iterdir()}
        with self.assertRaisesRegex(self.error, "order"):
            self.call("profile", "mdl3", a, b, enabledIDs=["mdl3", a])
        with self.assertRaisesRegex(self.error, "shared"):
            self.call("profile", a, b, "mdl3", enabledIDs=[a])
        with self.assertRaisesRegex(self.error, "stale"):
            self.call("profile", a, "absent", enabledIDs=[a])
        self.assertEqual(original, {p.name: p.read_bytes() for p in self.data.iterdir()})
        cls = self.env["Inventory"]
        exchange = cls.exchange
        def fail(obj, step, slot):
            exchange(obj, step, slot)
            if step[0] == BANK + ".patch_0" and step[2] and step[2][2] == digest(self.parts["B"][1]):
                raise OSError()
        cls.exchange = fail
        with self.assertRaises(self.error):
            self.call("profile", b, a, "mdl3", enabledIDs=[b])
        cls.exchange = exchange
        self.assertEqual(original, {p.name: p.read_bytes() for p in self.data.iterdir()})
        report = self.call("profile", b, a, "mdl3", enabledIDs=[b])
        self.assertEqual([row["id"] for row in report["items"] if row["enabled"]], [b])
        self.assertTrue(all(row["filesOK"] for row in report["items"]))
        self.assertEqual((self.data / (BANK + ".patch_0")).read_bytes(), self.parts["B"][1])
        self.call("profile", a, b, "mdl3", enabledIDs=[a, b, "mdl3"])
        self.assertEqual(original, {p.name: p.read_bytes() for p in self.data.iterdir()})

    def test_shared_profile_is_atomic_and_does_not_replace(self):
        first = self.asset("Original", 14)
        second = self.asset("Other", 15)
        third = self.asset("Unrelated", 16)
        self.call("install", upload=("Original", "Unrelated"))
        before = {p.name: p.read_bytes() for p in self.data.iterdir()}
        with self.assertRaisesRegex(self.error, "invalid"):
            self.call("install", first, second, upload=("Other",), enabledIDs=["unknown"])
        self.assertEqual(before, {p.name: p.read_bytes() for p in self.data.iterdir()})
        with self.assertRaisesRegex(self.error, "conflict"):
            self.call("install", first, second, upload=("Original", "Other"), enabledIDs=[second])
        result = self.call("install", second, first, upload=("Other",), enabledIDs=[second])
        self.assertEqual([(x["id"], x["enabled"]) for x in result["items"]],
                         [(second, True), (first, False), (third, False)])
        self.assertTrue(all(x["filesOK"] for x in result["items"]))

    def test_prune_preserves_previous_and_last_restorable(self):
        a = self.asset("Shared", 7)
        first = self.parts["Shared"][1]
        self.call("install", upload=("Shared",))
        for version in ("2.0", "3.0"):
            self.asset("Shared", 7, version)
            self.call("install", upload=("Shared",))
        tx = self.inventory()
        report = tx.report()
        self.assertEqual(report["storage"]["reclaimable"], len(first))
        self.assertEqual(report["storage"]["prunable"], [a])
        self.assertEqual(report["storage"]["backups"], len(first) * 2)
        self.assertEqual(report["storage"]["installed"], len(self.parts["Shared"][1]))
        original = self.data / "unmanaged"
        original.write_bytes(b"not owned")
        pruned = self.call("pruneHistory", a)
        self.assertEqual([r["version"] for r in pruned["items"][0]["backups"]], ["2.0"])
        self.assertEqual(pruned["storage"]["reclaimable"], 0)
        self.assertFalse(tx.object(digest(first)).exists())
        self.assertEqual(self.call("rollback", a)["items"][0]["version"], "2.0")
        self.assertEqual(original.read_bytes(), b"not owned")
        record = copy.deepcopy(tx.db["mods"][a])
        record["previous"]["build"] = "12345678"
        self.assertEqual(tx.retained_history(a, record), record["history"])

    def test_version_history_cleanup_and_damaged_backup(self):
        a = self.asset("A", 7)
        raw = self.parts["A"][1]
        self.call("install", upload=("A",))
        config = self.prefix / "preferences.cfg"
        config.write_bytes(b"user preferences")
        for version in ("2.0", "3.0"):
            self.assertEqual(a, self.asset("A", 7, version))
            self.call("install", upload=("A",))
        current = self.call("scan")["items"][0]
        self.assertEqual([r["version"] for r in current["backups"]], ["2.0", "1.0"])
        self.assertEqual(current["fileSHA256"], [digest(self.parts["A"][1])])
        self.assertTrue(current["filesOK"])
        backup = current["backups"][-1]
        with self.assertRaisesRegex(self.error, "update"):
            self.call("rollback", a, backupID="bogus")
        receipt = self.call("rollback", a, backupID=backup["id"])["items"][0]
        self.assertEqual(receipt["version"], "1.0")
        self.assertEqual((self.data / (BANK + ".patch_0")).read_bytes(), raw)
        self.assertEqual([r["version"] for r in receipt["backups"]], ["3.0", "2.0"])
        self.call("disable", a)
        ref = self.inventory().object(digest(self.parts["A"][1]))
        ref.write_bytes(b"tampered")
        with self.assertRaisesRegex(self.error, "damaged"):
            self.call("rollback", a)
        self.assertEqual(self.inventory().db["mods"][a]["version"], "1.0")
        clean = self.call("clearBackups", a)["items"][0]
        self.assertFalse(clean["backups"])
        self.assertTrue(clean["filesOK"])
        self.assertEqual(ref.read_bytes(), b"tampered")
        self.call("enable", a)
        self.assertEqual((self.data / (BANK + ".patch_0")).read_bytes(), raw)
        self.assertEqual(config.read_bytes(), b"user preferences")

    def test_two_version_pin_is_restore_only(self):
        self.call("install", upload=("session", "hudkit", "mdl3"))
        session = next(x for x in self.catalog["items"] if x["id"] == "session")
        old = copy.deepcopy(session)
        old_version = old["version"]
        session["previousPins"] = [dict(version=old_version, targetBuild=self.build,
            files=old["files"], requires=old["requires"])]
        session["version"] = "2.0.0"
        payload = b"fixture replacement"
        session["files"] = [dict(f, sha=digest(payload), bytes=len(payload)) if f["bytes"] else f for f in old["files"]]
        self.parts["next"] = (dict(self.env["labels"](session), files=session["files"]), payload)
        self.call("install", upload=("next",))
        with self.assertRaisesRegex(self.error, "version"):
            self.call("install", upload=("session",))
        after = self.call("rollback", "session")
        item = next(x for x in after["items"] if x["id"] == "session")
        self.assertEqual(item["version"], old_version)
        self.assertTrue(item["filesOK"])
        self.call("clearBackups", "session")
        self.assertEqual(self.call("scan")["items"][-1]["id"], "mdl3")

    def test_failure_and_restart(self):
        a = self.asset("A", 1)
        self.call("install", upload=("A",))
        path = self.data / (BANK + ".patch_0")
        before = path.read_bytes()
        self.asset("A", 1, "2.0")
        cls = self.env["Inventory"]
        exchange = cls.exchange
        for failure in (OSError, Interrupted):
            def interrupt(obj, step, slot):
                exchange(obj, step, slot)
                if step[0].endswith("patch_0") and step[2] and step[2][2] == digest(self.parts["A"][1]):
                    raise failure()
            cls.exchange = interrupt
            with self.assertRaises((self.error, Interrupted)):
                self.call("install", upload=("A",))
            cls.exchange = exchange
            if failure == Interrupted:
                self.assertTrue(self.call("scan")["pending"])
                self.call("recover")
            self.assertEqual(path.read_bytes(), before)
            self.assertEqual(self.inventory().db["mods"][a]["version"], "1.0")
            self.assertFalse(self.call("scan")["pending"])

    def test_unexpected_replacement_after_crash(self):
        self.p0()
        cls = self.env["Inventory"]
        exchange = cls.exchange

        def interrupt(obj, step, slot):
            exchange(obj, step, slot)
            raise Interrupted()
        cls.exchange = interrupt
        with self.assertRaises(Interrupted):
            self.call("disableAll")
        cls.exchange = exchange
        missing = next(f["key"] for f in self.parts["hub"][0]["files"] if not (self.data / f["key"]).exists())
        path = self.data / missing
        path.write_bytes(b"newer")
        with self.assertRaisesRegex(self.error, "recovery"):
            self.call("recover")
        self.assertEqual(path.read_bytes(), b"newer")


if __name__ == "__main__":
    unittest.main(verbosity=2)
