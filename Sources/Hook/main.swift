// The small tool Claude Code runs on every event. It only writes local files: no network.
import Foundation

func now() -> Double { Date().timeIntervalSince1970 }

func readInput() -> [String: Any]? {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

/// Keeps two hooks that run at the same moment from overwriting each other.
func locked<T>(_ body: () -> T) -> T {
    let fd = open(Store.root.appendingPathComponent("lock").path, O_CREAT | O_RDWR, 0o600)
    if fd >= 0 { flock(fd, LOCK_EX) }
    defer { if fd >= 0 { close(fd) } }
    return body()
}

/// Drops requests that were already answered in Claude itself.
func closeAnswered(_ e: [String: Any], session: String) {
    let mine = Store.requests().filter { $0.session == session }
    for r in mine {
        switch e["hook_event_name"] as? String ?? "" {
        case "UserPromptSubmit", "Stop", "StopFailure", "Interrupt", "SessionEnd":
            Store.close(r)
        case "PostToolUse", "PostToolUseFailure":
            if r.key == Permission.key(e) { Store.close(r) }
        case "PreToolUse":
            // Claude moved on to a new call, so the old one was refused in the terminal.
            if !(e["agent_id"] is String), !r.fromSubagent, now() - r.created > 3 { Store.close(r) }
        default: break
        }
    }
}

func canAnswerHere() -> Bool {
    guard let app = Store.read(AppInfo.self, Store.appFile), app.answers, kill(app.pid, 0) == 0 else { return false }
    // Never hold up scripts that run Claude Code without a person watching.
    let entry = ProcessInfo.processInfo.environment["CLAUDE_CODE_ENTRYPOINT"] ?? ""
    return !entry.hasPrefix("sdk")
}

func recordEvent() {
    guard var e = readInput(), let id = e["session_id"] as? String else { return }
    let event = e["hook_event_name"] as? String ?? ""
    // Claude can move into subfolders while working; the project stays the same.
    if let dir = ProcessInfo.processInfo.environment["CLAUDE_PROJECT_DIR"], !dir.isEmpty { e["cwd"] = dir }
    Store.prepare()
    let file = Store.sessionFile(id)

    let request: Request? = locked {
        var s = Store.read(Session.self, file) ?? Session(id: id)
        closeAnswered(e, session: id)
        guard s.apply(e, now: now()) else { Store.remove(file); return nil }
        if let app = ProcessInfo.processInfo.environment["__CFBundleIdentifier"] { s.hostApp = app }
        if ["PostToolUse", "Stop"].contains(event), !(e["agent_id"] is String) { s.countTokens(e) }

        var new: Request?
        if event == "PermissionRequest", canAnswerHere() {
            let r = Permission.makeRequest(e, session: s, now: now())
            Store.write(r, Store.requestFile(r.id))
            new = r
        } else if s.phase == .working, let open = Store.requests().first(where: { $0.session == id }) {
            s.wait(for: open.tool)   // something else is still waiting
        }
        Store.write(s, file)
        return new
    }
    if let r = request { waitForAnswer(r, e, file) }
}

/// Waits for a tap. The dialog in Claude stays usable, and whichever answer comes first wins.
func waitForAnswer(_ r: Request, _ e: [String: Any], _ file: URL) {
    let parent = getppid()
    // For some subagents the dialog appears only after this hook ends, so don't hold it long.
    let limit: Double = r.choices.isEmpty ? 0 : (r.fromSubagent ? 30 : 570)
    defer { locked { Store.close(r) } }

    while now() - r.created < limit {
        if let d = try? Data(contentsOf: Store.answerFile(r.id)), !d.isEmpty {
            let choice = String(decoding: d, as: UTF8.self)
            guard let out = Permission.response(choice, e),
                  let json = try? JSONSerialization.data(withJSONObject: out) else { return }
            FileHandle.standardOutput.write(json)
            locked {
                Store.close(r)
                guard var s = Store.read(Session.self, file) else { return }
                if let next = Store.requests().first(where: { $0.session == r.session }) {
                    s.wait(for: next.tool)
                } else if s.phase == .needsYou {
                    s.resume(r.tool, now())
                }
                s.updated = now()
                Store.write(s, file)
            }
            return
        }
        if !FileManager.default.fileExists(atPath: Store.requestFile(r.id).path) { return } // answered elsewhere
        if getppid() != parent { return }                                                    // Claude quit
        usleep(100_000)
    }
}

/// Claude Code's status line: the only place that reports plan limits.
func statusLine() {
    guard let e = readInput() else { return }
    Store.prepare()
    let context = e["context_window"] as? [String: Any]
    let percent = (context?["used_percentage"] as? NSNumber)?.doubleValue
    var parts: [String] = []
    if let m = (e["model"] as? [String: Any])?["display_name"] as? String { parts.append(m) }
    if let p = percent { parts.append("context \(Int(p.rounded()))%") }

    if let r = e["rate_limits"] as? [String: Any] {
        func value(_ window: String, _ key: String) -> Double? {
            ((r[window] as? [String: Any])?[key] as? NSNumber)?.doubleValue
        }
        let l = Limits(fiveHour: value("five_hour", "used_percentage"), fiveHourReset: value("five_hour", "resets_at"),
                       sevenDay: value("seven_day", "used_percentage"), sevenDayReset: value("seven_day", "resets_at"), updated: now())
        if l.fiveHour != nil || l.sevenDay != nil { Store.write(l, Store.limitsFile) }
        if let p = l.fiveHour { parts.append("5h \(Int(p.rounded()))%") }
        if let p = l.sevenDay { parts.append("7d \(Int(p.rounded()))%") }
    }
    if let id = e["session_id"] as? String, let p = percent {
        locked {
            let file = Store.sessionFile(id)
            guard var s = Store.read(Session.self, file), s.contextPercent != Int(p.rounded()) else { return }
            s.contextPercent = Int(p.rounded())
            Store.write(s, file)
        }
    }
    print(parts.joined(separator: " · "))
}

let args = CommandLine.arguments
if ProcessInfo.processInfo.environment["YARBAR_SKIP"] != nil { exit(0) }
switch args.count > 1 ? args[1] : "" {
case "event": recordEvent()
case "status": statusLine()
case "usage":
    Store.prepare()
    let limits = PlanUsage.refresh()
    // Keep the last good numbers if this attempt failed.
    if limits.note == nil || Store.read(Limits.self, Store.limitsFile)?.note != nil
        || !FileManager.default.fileExists(atPath: Store.limitsFile.path) {
        Store.write(limits, Store.limitsFile)
    }
    func text(_ v: Double?) -> String { v.map { "\(Int($0))%" } ?? "-" }
    print("Plan limits: " + (limits.note ?? "5h \(text(limits.fiveHour)), 7d \(text(limits.sevenDay))"))
case "check":
    exit(HookInstaller.isInstalled(binary: args.count > 2 ? args[2] : args[0]) ? 0 : 1)
case "install", "uninstall":
    do {
        try HookInstaller.run(install: args[1] == "install", binary: args.count > 2 ? args[2] : args[0])
        print(args[1] == "install" ? "Claude Code hooks installed." : "Claude Code hooks removed.")
    } catch {
        let text = (error as? InstallError)?.message ?? error.localizedDescription
        FileHandle.standardError.write((text + "\n").data(using: .utf8)!)
        exit(1)
    }
default:
    print("usage: yarbar-hook event | status | usage | check [path] | install [path] | uninstall")
}
