#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation

// FX instance identity regression checks. Pure fixtures only; no FX/ps/network is touched.
var passed = 0
var failed = 0
func ok(_ c: Bool, _ name: String) { if c { passed += 1; print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") } }

func row(_ pid: Int, _ ppid: Int, _ command: String) -> LaunchService.ProcessRow {
    LaunchService.ProcessRow(pid: pid, ppid: ppid, start: "Tue Nov  3 22:27:41 2026", command: command)
}
let fxExe = "/Applications/FX Steam Launcher.app/Contents/MacOS/steamac-vm"
let otherExe = "/Applications/FX 绝地潜兵2（脚本专用）.app/Contents/MacOS/steamac-vm"

@main
struct FXIdentityChecks {
    static func main() {
        // 1. processTable parser: real ps format, multi-space columns, path with spaces.
        let sample = """
        55802     1 Tue Nov  3 22:27:41 2026     /Applications/FX Steam Launcher.app/Contents/MacOS/steamac-vm
        55809 55802 Tue Nov  3 22:27:41 2026     /Applications/FX Steam Launcher.app/Contents/MacOS/steamac-vm
        55804 55803 Tue Nov  3 22:27:41 2026     /Volumes/Thunderbolt2TB/HD2-App-Builds/Latest/HD2FXNative.app/Contents/Resources/launch/gvproxy-eim
        """
        let parsed = LaunchService.parseProcessTable(sample)
        ok(parsed[55802]?.ppid == 1, "parser ppid")
        ok(parsed[55809]?.ppid == 55802, "parser child ppid")
        ok(parsed[55802]?.command == fxExe, "parser full path with spaces")
        ok(parsed[55804]?.command.hasSuffix("gvproxy-eim") == true, "parser gvproxy path")

        let external = "/Volumes/Unopened/My FX.app"
        let externalExe = external + "/Contents/MacOS/CustomFX"
        ok(LaunchService.rememberedBundleHasProcess(external, rows: [90: row(90, 1, externalExe)]),
           "external FX running hint is path-only and supports renamed executables")
        ok(!LaunchService.rememberedBundleHasProcess(external, rows: [90: row(90, 1, externalExe + "/Nested")]),
           "external FX hint rejects nested command lookalikes")
        ok(!LaunchService.rememberedBundleHasProcess(external, rows: [90: row(90, 1, fxExe)]),
           "external FX hint never matches a different installation")

        // 2. fxSupervisorPID: single process.
        let single = [1: row(1, 99, fxExe)]
        ok((try? LaunchService.fxSupervisorPID(rows: single, executable: fxExe)) == 1, "supervisor: single process")

        // 3. fxSupervisorPID: supervisor + VM child (parent of child is the other process).
        let pair = [10: row(10, 1, fxExe), 11: row(11, 10, fxExe)]
        ok((try? LaunchService.fxSupervisorPID(rows: pair, executable: fxExe)) == 10, "supervisor: 2-process topology")

        let starting = [10: row(10, 1, fxExe)]
        let startupProof = try? LaunchService.credentialSupervisor(rows: starting, executable: fxExe)
        ok(startupProof != nil && startupProof == (try? LaunchService.credentialSupervisor(rows: pair, executable: fxExe)),
           "FX cold-start child appears without changing supervisor credential identity")
        let restarted = [10: LaunchService.ProcessRow(pid: 10, ppid: 1, start: "Wed Nov 4 22:27:41 2026", command: fxExe),
                         11: row(11, 10, fxExe)]
        ok(startupProof != (try? LaunchService.credentialSupervisor(rows: restarted, executable: fxExe)),
           "FX supervisor PID reuse never matches the old credential identity")
        let foreignSupervisor = [12: row(12, 1, fxExe)]
        ok(startupProof != (try? LaunchService.credentialSupervisor(rows: foreignSupervisor, executable: fxExe)),
           "FX restart requires fresh authorization while retaining disk-scoped password")

        // 4. fxSupervisorPID: zero processes.
        do { _ = try LaunchService.fxSupervisorPID(rows: [:], executable: fxExe); ok(false, "supervisor: none fails") }
        catch let e as CoreError { ok(e.code == "FX_IDENTITY_UNVERIFIED", "supervisor: none fails closed") }
        catch { ok(false, "supervisor: none unexpected") }

        // Verified parentage, not the number of same-image helper processes.
        let triple = [20: row(20, 1, fxExe), 21: row(21, 20, fxExe), 22: row(22, 20, fxExe)]
        ok((try? LaunchService.fxSupervisorPID(rows: triple, executable: fxExe)) == 20,
           "supervisor: multiple same-instance descendants")
        let indirect = [23: row(23, 1, fxExe), 24: row(24, 23, "/bin/sh"), 25: row(25, 24, fxExe)]
        ok((try? LaunchService.fxSupervisorPID(rows: indirect, executable: fxExe)) == 23,
           "supervisor: intermediate helper")
        let group = try? LaunchService.fxProcessGroup(rows: indirect, executable: fxExe)
        ok(group?.members.map(\.pid).sorted() == [23, 25] && group?.rows[24]?.pid == 24,
           "disk holders use the exact executable while preserving intermediary ancestry")
        ok((try? group?.credentialIdentity) == (try? LaunchService.credentialSupervisor(rows: indirect, executable: fxExe)),
           "credential and disk observations use the same verified supervisor")
        do {
            let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            let alias = folder.appendingPathComponent("renamed FX")
            let program = folder.appendingPathComponent("original")
            try Data().write(to: program)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: program)
            let table = [71: row(71, 1, alias.path), 72: row(72, 71, alias.path)]
            let first = try LaunchService.runningFX(rows: table, executable: program.path)
            try FileManager.default.removeItem(at: alias)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: URL(fileURLWithPath: "/bin/sh"))
            let next = try LaunchService.runningFX(rows: table, executable: program.path)
            ok(first?.members.count == 2 && next == nil, "alias changes are rechecked on the next snapshot")
        } catch { ok(false, "process alias fixture") }
        let duplicate = [26: row(26, 1, fxExe), 27: row(27, 1, fxExe)]
        do { _ = try LaunchService.fxSupervisorPID(rows: duplicate, executable: fxExe); ok(false, "independent same executable rejected") }
        catch let e as CoreError { ok(e.details["reason"]?.text == "duplicate_fx_processes", "independent same executable rejected") }
        catch { ok(false, "independent same executable unexpected error") }
        let disconnectedCycle = [60: row(60, 1, fxExe), 61: row(61, 62, fxExe), 62: row(62, 61, fxExe)]
        ok((try? LaunchService.fxSupervisorPID(rows: disconnectedCycle, executable: fxExe)) == nil,
           "unrelated cycle cannot join a valid supervisor")

        func procArgs(_ argv: [String], env: [String], executable: String = fxExe) -> [UInt8] {
            var count = Int32(argv.count)
            var bytes: [UInt8] = withUnsafeBytes(of: &count) { Array($0) }
            bytes.append(contentsOf: executable.utf8)
            bytes.append(contentsOf: [0, 0, 0])
            for field in argv + env {
                bytes.append(contentsOf: field.utf8)
                bytes.append(0)
            }
            return bytes
        }
        let rawLaunch = procArgs(["steamac-vm", "--cmdline", "", "--perf-stats"], env: ["WMTR_DRAWABLES=3"])
        let parsedLaunch = GraphicsModeService.parseObservedLaunch(rawLaunch, expectedExecutable: fxExe)
        ok(parsedLaunch?.arguments == ["steamac-vm", "--cmdline", "", "--perf-stats"],
           "kernel argv: non-path argv0 and an empty argument are preserved")
        ok(parsedLaunch?.environment == ["WMTR_DRAWABLES=3"], "kernel argv: environment cannot shift into arguments")
        ok(GraphicsModeService.parseObservedLaunch(procArgs(["steamac-vm"], env: [], executable: otherExe),
                                                  expectedExecutable: fxExe) == nil, "kernel argv: reject foreign executable")

        // 6. fxSupervisorPID: cycle (parent's parent == child) is rejected.
        let cycle = [30: row(30, 31, fxExe), 31: row(31, 30, fxExe)]
        do { _ = try LaunchService.fxSupervisorPID(rows: cycle, executable: fxExe); ok(false, "supervisor: cycle rejected") }
        catch let e as CoreError { ok(e.code == "FX_IDENTITY_UNVERIFIED", "supervisor: cycle rejected") }
        catch { ok(false, "supervisor: cycle unexpected") }

        // 7. foreignProcesses: same FX (both processes) is not foreign.
        ok(LaunchService.foreignProcesses(rows: pair, executable: fxExe).isEmpty, "foreign: same FX not foreign")

        // 8. foreignProcesses: a different copy is detected as foreign.
        let mixed = [40: row(40, 1, fxExe), 41: row(41, 40, otherExe)]
        let foreign = LaunchService.foreignProcesses(rows: mixed, executable: fxExe)
        ok(foreign.count == 1 && foreign.first?.command == otherExe, "foreign: different copy detected")

        // 9. normalizedCommand resolves a symlinked app path to the real path.
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fx-identity-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: tmp.appendingPathComponent("real/Contents/MacOS", isDirectory: true), withIntermediateDirectories: true)
        try! Data("#!/bin/sh\nexit 0\n".utf8).write(to: tmp.appendingPathComponent("real/Contents/MacOS/steamac-vm"))
        let link = tmp.appendingPathComponent("Linked.app")
        try! FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: tmp.appendingPathComponent("real").path)
        let normalized = LaunchService.normalizedExecutable(link)
        ok(normalized == tmp.appendingPathComponent("real/Contents/MacOS/steamac-vm").resolvingSymlinksInPath().standardizedFileURL.path,
           "normalizedCommand resolves symlink")
        let renamedBundle = tmp.appendingPathComponent("FX 玩家使用.app")
        let renamedExecutable = renamedBundle.appendingPathComponent("Contents/MacOS/FXRuntime")
        try! FileManager.default.createDirectory(at: renamedExecutable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("#!/bin/sh\nexit 0\n".utf8).write(to: renamedExecutable)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: renamedExecutable.path)
        let renamedInfo = renamedBundle.appendingPathComponent("Contents/Info.plist")
        let validInfo = ["CFBundleIdentifier": FXDiscoveryService.officialBundleIdentifier, "CFBundleExecutable": "FXRuntime"]
        try! PropertyListSerialization.data(fromPropertyList: validInfo, format: .xml, options: 0).write(to: renamedInfo)
        let renamedPath = renamedExecutable.resolvingSymlinksInPath().path
        ok(FXDiscoveryService.identity(of: renamedBundle.path)?.executable == renamedExecutable,
           "metadata selects the executable in a renamed FX bundle")
        ok(LaunchService.normalizedExecutable(renamedBundle) == renamedPath,
           "canonical executable is independent of Fx filename")
        let renamedRows = [101: row(101, 1, renamedPath), 102: row(102, 1, fxExe)]
        ok(LaunchService.hasFXProcess(renamedBundle, rows: renamedRows), "snapshot matches renamed executable")
        ok(!LaunchService.hasFXProcess(renamedBundle, rows: [102: row(102, 1, fxExe)]) &&
           !LaunchService.hasFXProcess(renamedBundle, rows: [:]), "foreign and empty snapshots are not running")
        ok(LaunchService.foreignProcesses(rows: renamedRows, executable: fxExe).map(\.pid) == [101],
           "other recognized FX executable is a separate conflict candidate")
        let invalidInfo = ["CFBundleIdentifier": FXDiscoveryService.officialBundleIdentifier, "CFBundleExecutable": "../FXRuntime"]
        try! PropertyListSerialization.data(fromPropertyList: invalidInfo, format: .xml, options: 0).write(to: renamedInfo)
        ok(FXDiscoveryService.identity(of: renamedBundle.path) == nil, "bundle executable cannot escape MacOS")
        ok(!LaunchService.hasFXProcess(renamedBundle, rows: renamedRows), "new scan does not cache a former executable")
        // Foundation's previous identity must retain every bit for existing
        // cached records and credentials, including subsecond birth times.
        func legacyIdentity(_ url: URL, type: FileAttributeType) -> String? {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attrs[.type] as? FileAttributeType == type,
                  let inode = attrs[.systemFileNumber] as? NSNumber,
                  let birth = attrs[.creationDate] as? Date,
                  let volume = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            else { return nil }
            return "\(volume.lowercased()):\(inode.stringValue):\(birth.timeIntervalSince1970.bitPattern)"
        }
        let previousBundle = legacyIdentity(renamedBundle, type: .typeDirectory)
        ok(previousBundle != nil && FXDiscoveryService.bundleFileIdentity(at: renamedBundle.path) == previousBundle,
           "bundle metadata preserves legacy volume, inode and birth bits")
        var disksMatch = true
        for index in 0..<48 {
            let disk = tmp.appendingPathComponent("镜像 \(index).img")
            try! Data([0]).write(to: disk)
            let previous = legacyIdentity(disk, type: .typeRegular)
            if previous == nil || FXDiscoveryService.diskMetadata(at: disk.path) != previous { disksMatch = false }
        }
        ok(disksMatch, "48 disks retain exact legacy subsecond birth bits")
        let disk = tmp.appendingPathComponent("镜像 0.img")
        let movedDisk = tmp.appendingPathComponent("renamed.img")
        let copiedDisk = tmp.appendingPathComponent("copy.img")
        let diskLink = tmp.appendingPathComponent("linked.img")
        let previousDisk = FXDiscoveryService.diskMetadata(at: disk.path)
        try! FileManager.default.moveItem(at: disk, to: movedDisk)
        try! FileManager.default.copyItem(at: movedDisk, to: copiedDisk)
        try! FileManager.default.createSymbolicLink(at: diskLink, withDestinationURL: movedDisk)
        ok(previousDisk != nil && previousDisk == FXDiscoveryService.diskMetadata(at: movedDisk.path) &&
           previousDisk != FXDiscoveryService.diskMetadata(at: copiedDisk.path),
           "same-volume disk rename retains identity, copy does not")
        ok(FXDiscoveryService.diskMetadata(at: diskLink.path) == nil &&
           FXDiscoveryService.bundleFileIdentity(at: link.path) == nil &&
           FXDiscoveryService.bundleFileIdentity(at: link.path + "/") == nil,
           "identity never follows terminal symlinks, even with a trailing slash")
        ok(FXDiscoveryService.bundleFileIdentity(at: renamedBundle.path + "/") == previousBundle &&
           FXDiscoveryService.diskMetadata(at: movedDisk.path + "/") == nil &&
           FXDiscoveryService.bundleFileIdentity(at: movedDisk.path) == nil &&
           FXDiscoveryService.diskMetadata(at: renamedBundle.path) == nil &&
           FXDiscoveryService.diskMetadata(at: disk.path) == nil &&
           FXDiscoveryService.diskMetadata(at: "relative.img") == nil &&
           FXDiscoveryService.diskMetadata(at: movedDisk.path + "\0suffix") == nil,
           "identity enforces paths and object type")
        try? FileManager.default.removeItem(at: tmp)

        let networkRows = [10: row(10, 1, fxExe), 12: row(12, 10, "/bin/sh"),
                           13: row(13, 12, "/selected/Contents/Resources/gvproxy"),
                           14: row(14, 1, "/selected/Contents/Resources/gvproxy")]
        ok(LaunchService.descendant(13, of: 10, rows: networkRows), "network descendant through launcher shell")
        ok(!LaunchService.descendant(14, of: 10, rows: networkRows), "same network path with foreign parent rejected")
        ok(!LaunchService.descendant(30, of: 10, rows: cycle), "cyclic ancestry terminates without trust")
        let spoof = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fx-network-spoof-\(UUID().uuidString).app")
        try! FileManager.default.createDirectory(at: spoof.appendingPathComponent("Contents/Resources"), withIntermediateDirectories: true)
        let fake = spoof.appendingPathComponent("Contents/Resources/gvproxy")
        try! Data("#!/bin/sh\nexit 0\n".utf8).write(to: fake)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        do { _ = try LaunchService.diagnosticNetworkExecutable(fx: spoof, context: nil); ok(false, "unsigned diagnostic network rejected") }
        catch let e as CoreError { ok(e.code == "FX_IDENTITY_UNVERIFIED", "unsigned diagnostic network rejected") }
        catch { ok(false, "unsigned diagnostic network unexpected error") }
        try? FileManager.default.removeItem(at: spoof)

        let bundled = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/launch/gvproxy-eim")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("hd2-network-identity-" + UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let copied = directory.appendingPathComponent("gvproxy-eim")
            try FileManager.default.copyItem(at: bundled, to: copied)
            let processes = [1: row(1, 0, fxExe), 2: row(2, 1, copied.path)]
            ok(LaunchService.verifiedBundledNetworkPath(rows: processes, supervisor: 1) == copied.path, "reviewed network is reusable across App bundle locations")
            ok(LaunchService.verifiedBundledNetworkPath(rows: processes, supervisor: 99) == nil, "reviewed hash never replaces selected-FX ancestry")
            try Data("changed-network".utf8).write(to: copied)
            ok(LaunchService.verifiedBundledNetworkPath(rows: processes, supervisor: 1) == nil, "changed network binary rejected across bundle locations")
        } catch { ok(false, "isolated network identity fixture") }
        print("TOTAL \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
