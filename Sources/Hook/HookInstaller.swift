// Adds our hooks to Claude Code's settings.json, or removes them, and leaves everything else alone.
import Foundation

struct InstallError: Error { let message: String }

enum HookInstaller {
    static let marker = "yarbar-hook"
    static let events = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
        "PermissionRequest", "Notification", "Stop", "StopFailure", "Interrupt", "SessionEnd",
    ]

    static var settingsURL: URL {
        let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
        return URL(fileURLWithPath: dir).appendingPathComponent("settings.json").resolvingSymlinksInPath()
    }

    /// True when every hook is present and points at this copy of the tool.
    static func isInstalled(binary: String) -> Bool {
        guard let data = try? Data(contentsOf: settingsURL),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hooks = root["hooks"] as? [String: Any] else { return false }
        let quoted = "'" + binary.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return events.allSatisfy { event in
            (hooks[event] as? [[String: Any]] ?? []).contains { group in
                (group["hooks"] as? [[String: Any]] ?? []).contains {
                    (($0["command"] as? String) ?? "").contains(quoted)
                }
            }
        }
    }

    static func run(install: Bool, binary: String) throws {
        let fm = FileManager.default
        let url = settingsURL
        var root: [String: Any] = [:]
        let exists = fm.fileExists(atPath: url.path)

        if exists {
            let data = try Data(contentsOf: url)
            if !data.isEmpty {
                guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    throw InstallError(message: "settings.json is not valid JSON, so nothing was changed: \(url.path)")
                }
                root = obj
            }
        } else if !install { return }

        if let h = root["hooks"], !(h is [String: Any]) {
            throw InstallError(message: "The hooks section of settings.json has an unexpected shape, so nothing was changed.")
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let original = root as NSDictionary
        var changed = false

        // Remove any earlier version of our own hooks first
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            var kept: [[String: Any]] = []
            var touched = false
            for var g in groups {
                guard let list = g["hooks"] as? [[String: Any]] else { kept.append(g); continue }
                let rest = list.filter { !(($0["command"] as? String) ?? "").contains(marker) }
                if rest.count == list.count { kept.append(g); continue }
                touched = true
                if !rest.isEmpty { g["hooks"] = rest; kept.append(g) }
            }
            if touched {
                changed = true
                hooks[event] = kept.isEmpty ? nil : kept
            }
        }

        if install {
            let q = "'" + binary.replacingOccurrences(of: "'", with: "'\\''") + "'"
            // If the app has been deleted, the hook quietly does nothing.
            let command = "if [ -x \(q) ]; then exec \(q) event; fi"
            for event in events {
                guard hooks[event] == nil || hooks[event] is [[String: Any]] else {
                    throw InstallError(message: "hooks.\(event) in settings.json has an unexpected shape, so nothing was changed.")
                }
                var groups = hooks[event] as? [[String: Any]] ?? []
                groups.append(["hooks": [["type": "command", "command": command, "timeout": event == "PermissionRequest" ? 600 : 5] as [String: Any]]])
                hooks[event] = groups
            }
            changed = true
        }

        // The status line is the only source of plan limits. Never replace one the user already has.
        let line = root["statusLine"] as? [String: Any]
        let isOurs = ((line?["command"] as? String) ?? "").contains(marker)
        if install && (root["statusLine"] == nil || isOurs) {
            let q = "'" + binary.replacingOccurrences(of: "'", with: "'\\''") + "'"
            root["statusLine"] = ["type": "command", "command": "if [ -x \(q) ]; then exec \(q) status; fi"]
        } else if !install && isOurs {
            root["statusLine"] = nil
            changed = true
        } else if install {
            print("You already have a custom status line, so it was left alone. Plan limits then come only from claude /usage.")
        }
        guard changed else { return }

        root["hooks"] = hooks.isEmpty ? nil : hooks
        if original.isEqual(to: root) { return }   // nothing new, leave the file untouched
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if exists {
            var backup = url.path + ".yarbar-backup-\(Int(Date().timeIntervalSince1970))"
            while fm.fileExists(atPath: backup) { backup += "-2" }
            try fm.copyItem(atPath: url.path, toPath: backup)
            print("Backup: \(backup)")
        }
        try out.write(to: url, options: .atomic)
    }
}
