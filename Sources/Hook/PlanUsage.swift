// Reads plan limits by asking the claude command itself: claude -p "/usage".
// That is a built-in report, not a message to the model. YarBar never sees any login details.
import Foundation

enum PlanUsage {
    static func claudePath() -> String? {
        let saved = (try? String(contentsOf: Store.claudePathFile, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let home = NSHomeDirectory()
        let known = [saved, "/opt/homebrew/bin/claude", home + "/.local/bin/claude", "/usr/local/bin/claude"]
            .compactMap { $0 }
            .first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
        return known ?? askShell()
    }

    /// Apps don't get the Terminal's PATH, so ask the login shell once and remember the answer.
    private static func askShell() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lic", "command -v claude"]
        guard let text = output(of: p, timeout: 10),
              let path = text.split(separator: "\n").last(where: { $0.hasPrefix("/") }).map(String.init),
              FileManager.default.isExecutableFile(atPath: path) else { return nil }
        try? Data(path.utf8).write(to: Store.claudePathFile)
        return path
    }

    static func refresh() -> Limits {
        var l = Limits(updated: Date().timeIntervalSince1970)
        guard let path = claudePath() else { l.note = "No claude CLI"; return l }
        guard let text = run(path) else { l.note = "Not available"; return l }
        l.fiveHour = percent("Current session", in: text)
        l.sevenDay = percent("Current week (all models)", in: text)
        if l.fiveHour == nil && l.sevenDay == nil { l.note = "Log in to CLI" }
        return l
    }

    static func percent(_ title: String, in text: String) -> Double? {
        for line in text.split(separator: "\n") where line.contains(title) {
            let rest = line[line.range(of: title)!.upperBound...]
            guard let end = rest.range(of: "%") else { continue }
            let digits = rest[..<end.lowerBound].reversed().prefix { $0.isNumber || $0 == "." }
            if let v = Double(String(digits.reversed())) { return v }
        }
        return nil
    }

    private static func run(_ path: String) -> String? {
        let folder = Store.root.appendingPathComponent("usage")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-p", "/usage", "--no-session-persistence", "--strict-mcp-config"]
        p.currentDirectoryURL = folder
        var env = ProcessInfo.processInfo.environment
        env["YARBAR_SKIP"] = "1"   // our own hooks must ignore this run
        env["PATH"] = (path as NSString).deletingLastPathComponent
            + ":/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        p.environment = env
        return output(of: p, timeout: 45)
    }

    private static func output(of p: Process, timeout: Double) -> String? {
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
