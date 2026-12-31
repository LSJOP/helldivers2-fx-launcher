import Foundation

/// Only the normal Steam tool is staged. Both render libraries come from
/// the running FX installation's verified, read-only Guest layer.
enum CompatibleInstaller {
    static let version = "0.3.3"
    static let packageSHA256 = "b7e2b3a09eb538d254926e1de43c72aa669f18e631c2388bf6315f13f9410b9b"
    static let inventory = "ae710046c699d4c791d053f77518f83782dfdd94dff0249fac1d02ed0d6553be"

    // Use the verified bytes directly. Never import code from the Guest's
    // installed tool, user site, CWD, or a path reopened after verification.
    private static let bootstrap = #"""
    /usr/bin/python3 -I -B -c '
    import hashlib, io, os, stat, sys, tempfile, zipfile
    from pathlib import Path
    pin, action, boot = sys.argv[1:]
    base = Path("/run/user") / str(os.getuid())
    if base.resolve() != base or base.stat().st_uid != os.getuid() or stat.S_IMODE(base.stat().st_mode) != 0o700:
        sys.exit(71)
    if Path("/proc/sys/kernel/random/boot_id").read_text().strip() != boot:
        sys.exit(71)
    if action == "review-stream":
        import base64
        data = base64.b64decode(sys.stdin.buffer.read(1398106).strip(), validate=True)
        action = "review"
    else:
        try:
            fd = os.open(base / ("compatible-" + pin + ".zip"), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        except FileNotFoundError:
            sys.exit(78)
        with os.fdopen(fd, "rb") as src:
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_nlink != 1 or st.st_mode & 0o077:
                sys.exit(71)
            data = src.read(1048577)
    if len(data) > 1048576 or hashlib.sha256(data).hexdigest() != pin:
        sys.exit(78)
    with tempfile.TemporaryDirectory(dir=base) as tmp, zipfile.ZipFile(io.BytesIO(data)) as package:
        for entry in package.infolist():
            if entry.filename != Path(entry.filename).name:
                sys.exit(71)
            item = Path(tmp) / entry.filename
            with item.open("xb") as out:
                out.write(package.read(entry))
            item.chmod(0o755 if item.name == "run-proton-fx" else 0o600)
        sys.path.insert(0, tmp)
        import launcher_compatible as installer
        if action == "review":
            import json
            steam = Path.home() / ".local/share/Steam"
            installer.require(os.geteuid() != 0 and os.uname().machine == "aarch64")
            installer.require(steam.resolve(strict=True) == steam and steam.stat().st_uid == os.getuid())
            layer = installer.signed_layer_payload()
            for relative, digest in installer.manifest()["fx"]["dxmt_source_sha256"].items():
                installer.verified(layer / relative, digest)
            root = steam / "compatibilitytools.d" / installer.TOOL
            installer.require(root.parent.resolve() == root.parent)
            before = installer.snapshot(root)
            result = dict(boot=boot, compatible="missing", prefix="unknown")
            if before is not None:
                version = json.loads(before[-1])["version"]
                installer.require(version == installer.version() or version in installer.PRIOR)
                result["version"] = version
                try:
                    sources = installer.tool_files(root)
                except (FileNotFoundError, ValueError):
                    result["compatible"] = "damaged" if version == installer.version() else "prior"
                else:
                    result["compatible"] = "verified"
                    title = steam / installer.TITLE_DATA
                    if not installer.title_directory(root, title):
                        result["prefix"] = "pending" if not os.path.lexists(title / "pfx") else "unknown"
                    else:
                        # Inspect only files the installer itself is allowed to replace.
                        # Never call reconcile_prefix, which can create a lock.
                        try:
                            changes = installer.prefix_repairs(root, title, sources)
                            result["prefix"] = "repair" if changes else "ready"
                        except (OSError, ValueError, KeyError):
                            pass
                installer.require(installer.snapshot(root) == before)
            installer.require(installer.BOOT.read_text().strip() == boot)
            print(json.dumps(result))
            sys.exit(0)
        try:
            installer.main(action, boot)
        except installer.PrefixError:
            sys.exit(73)
        except (OSError, ValueError, KeyError):
            sys.exit(72)
    '
    """#

    /// A fresh boot has no cached installer. Send the pinned bytes over the
    /// existing channel into memory, without staging a package or a Prefix.
    static func review(boot: String, transport: SSHTransport, context: CoreContext) throws -> [String: JSONValue] {
        guard UUID(uuidString: boot)?.uuidString.lowercased() == boot else { throw CoreError("TARGET_CHANGED") }
        var result = try transport.run("\(bootstrap) \(packageSHA256) review \(boot)", timeout: 30, context: context)
        if result.status == 78 {
            guard let file = Bundle.main.url(forResource: "Compatible", withExtension: "zip"),
                  CoreFS.noSymlink(file), try CoreHash.sha256File(file, limit: 1 << 20) == packageSHA256 else {
                throw CoreError("ARTIFACT_HASH")
            }
            let data = try Data(contentsOf: file).base64EncodedString()
            result = try transport.run("\(bootstrap) \(packageSHA256) review-stream \(boot) <<'HD2_REVIEW'\n\(data)\nHD2_REVIEW\n",
                                       timeout: 45, context: context)
        }
        guard result.status == 0, result.stdout.utf8.count < 1024,
              let review = try? JSONDecoder().decode([String: String].self, from: Data(result.stdout.utf8)),
              review["boot"] == boot else { throw CoreError("COMPATIBILITY_CHECK_FAILED") }
        return review.filter { ["compatible", "version", "prefix"].contains($0.key) }.mapValues(JSONValue.string)
    }

    static func verify(disk: String, session: GuestSession, transport: SSHTransport, context: CoreContext,
                       prepareInputs: (() throws -> Void)? = nil) throws {
        let boot = session.boot
        guard context.verifiedSSHDiskFile == disk, !disk.isEmpty,
              UUID(uuidString: boot)?.uuidString.lowercased() == boot else { throw CoreError("TARGET_CHANGED") }
        func invoke(_ verb: String) throws -> CoreProcessResult {
            try transport.run("\(bootstrap) \(packageSHA256) \(verb) \(boot)",
                              timeout: verb == "check" ? 12 : 210, context: context)
        }
        var result = try invoke("check")
        if result.status == 78, prepareInputs != nil {
            guard let file = Bundle.main.url(forResource: "Compatible", withExtension: "zip"),
                  CoreFS.noSymlink(file), try CoreHash.sha256File(file, limit: 1 << 20) == packageSHA256 else {
                throw CoreError("ARTIFACT_HASH")
            }
            let identity = try transport.run("id -u", timeout: 3, context: context)
            guard identity.status == 0, let uid = UInt32(identity.stdout.trimmingCharacters(in: .newlines)),
                  uid > 0 else { throw CoreError("TARGET_CHANGED") }
            let base = "/run/user/\(uid)"
            let temp = base + "/compatible-" + UUID().uuidString
            let output = base + "/compatible-" + packageSHA256 + ".zip"
            let guardScript = """
                set -eu
                [ "$(cat /proc/sys/kernel/random/boot_id)" = "\(boot)" ]
                [ "$(stat -c '%u:%a' \(base))" = "\(uid):700" ]
                [ "$(realpath \(base))" = "\(base)" ]
                """
            guard try transport.run(guardScript + "\nmkdir -m 700 \(temp)", timeout: 3, context: context).status == 0 else {
                throw CoreError("TARGET_CHANGED")
            }
            defer { _ = try? transport.run(guardScript + "\nrm -f -- \(temp)/package; rmdir \(temp)", timeout: 3) }
            try transport.upload(file, to: temp + "/package", context: context, timeout: 12)
            guard try transport.run(guardScript + """

                chmod 600 \(temp)/package
                echo '\(packageSHA256)  \(temp)/package' | sha256sum -c - >/dev/null
                mv -T -- \(temp)/package \(output)
                """, timeout: 5, context: context).status == 0 else { throw CoreError("ARTIFACT_HASH") }
            result = try invoke("check")
        }
        if [72, 73].contains(result.status), let prepareInputs {
            if result.status == 72 { try prepareInputs() }
            result = try invoke("prepare")
        }
        guard result.status == 0, result.stdout.utf8.count <= 1024,
              let receipt = try? JSONDecoder().decode([String: String].self, from: Data(result.stdout.utf8)),
              receipt.count == 3, receipt["boot"] == boot, receipt["inventory"] == inventory,
              let prefix = receipt["prefix"], ["ready", "repaired", "pending"].contains(prefix) else {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", [
                "reason": .string(result.status == 73 ? "prefix_dependency" : "proton_fx_integrity")])
        }
        try context.check()
    }
}
