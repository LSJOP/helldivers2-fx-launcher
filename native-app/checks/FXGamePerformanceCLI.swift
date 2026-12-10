import Foundation

/// Developer-side, opt-in reader. No background service, network, SSH or FX writes.
@main struct FXGamePerformanceCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        let home = FileManager.default.homeDirectoryForCurrentUser
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let result: Data
            switch args.first {
            case "session":
                let iso = ISO8601DateFormatter()
                guard args.count == 4, let rendered = FXGamePerformance.Renderer(rawValue: args[1]),
                      let start = iso.date(from: args[2]), let end = iso.date(from: args[3]),
                      end >= start, end.timeIntervalSince(start) <= 30 else { throw Input.invalid }
                guard let session = try FXGamePerformance.localSession(FXGamePerformance.storeURL(in: home),
                                                                        ended: start...end, renderer: rendered) else {
                    throw Input.notVerified
                }
                result = try encoder.encode(session)
            case "bridge":
                // The test operator must already have a confirmed stationary
                // DXMT bridge with one live FX / no other active games. Take a
                // single bookmark and one bounded end read, not a live tail.
                guard args.count == 2, let seconds = Int(args[1]), (92...180).contains(seconds) else { throw Input.invalid }
                let log = FXGamePerformance.logURL(in: home)
                let anchor = try FXGamePerformance.captureLog(log)
                Thread.sleep(forTimeInterval: Double(seconds))
                let rows = FXGamePerformance.completeBridgeWindows(try FXGamePerformance.logAppend(log, since: anchor))
                guard rows.reduce(0, { $0 + $1.seconds }) >= 60 else { throw Input.notVerified }
                result = try encoder.encode(rows)
            case "transition":
                // Mark the start of the final cinematic and first playable bridge
                // manually. One bookmark and one end read, no continuous tail.
                guard args.count == 1 else { throw Input.invalid }
                let log = FXGamePerformance.logURL(in: home)
                FileHandle.standardError.write(Data("Press Return at the start of the final cinematic, then again when the bridge responds.\n".utf8))
                guard readLine() != nil else { throw Input.invalid }
                let start = Date()
                let uptime = ProcessInfo.processInfo.systemUptime
                let zone = TimeZone.current.secondsFromGMT(for: start)
                let marker = try FXGamePerformance.captureLog(log)
                guard readLine() != nil else { throw Input.invalid }
                let end = Date()
                let elapsed = ProcessInfo.processInfo.systemUptime - uptime
                guard end >= start, elapsed > 0, elapsed <= 180,
                      abs(elapsed - end.timeIntervalSince(start)) < 0.25,
                      TimeZone.current.secondsFromGMT(for: end) == zone,
                      let frames = FXGamePerformance.transitionLongFrames(
                        try FXGamePerformance.logAppend(log, since: marker),
                        within: start...end, fixedUTCOffsetSeconds: zone) else { throw Input.notVerified }
                result = try encoder.encode(Transition(secondsBetweenOperatorMarks: elapsed, start: start, end: end,
                                                       sampledLongFrames: frames))
            default: throw Input.invalid
            }
            FileHandle.standardOutput.write(result + Data([10]))
        } catch {
            let text = """
            Read unavailable or interval not verified (\(error)).
            Usage: fx-performance session dxmt|vulkan UTC_EXIT_START UTC_EXIT_END
              or: fx-performance bridge SECONDS (92–180; confirm unique FX/game and stationary DXMT scene first)
              or: fx-performance transition (interactive; unique FX/HD2 DXMT; ≤180 seconds)
            Session timing alone cannot prove instance identity. No data was uploaded.
            """
            FileHandle.standardError.write(Data((text + "\n").utf8))
            exit(1)
        }
    }
    struct Transition: Encodable {
        let secondsBetweenOperatorMarks: Double
        let start, end: Date
        let sampledLongFrames: [FXGamePerformance.LongFrame]
    }

    enum Input: Error { case invalid, notVerified }
}
