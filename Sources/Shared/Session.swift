// The state of each Claude Code session, and the rules that change it.
// Shared by the Touch Bar app and the small hook tool.
import Foundation

enum Phase: String, Codable {
    case ready, working, needsYou, done, failed

    var title: String {
        switch self {
        case .ready: return "Ready"
        case .working: return "Working"
        case .needsYou: return "Needs you"
        case .done: return "Done"
        case .failed: return "Error"
        }
    }

    /// With several sessions open, the highest number is the one shown.
    var priority: Int {
        switch self {
        case .needsYou: return 4
        case .working: return 3
        case .failed: return 2
        case .done: return 1
        case .ready: return 0
        }
    }
}

struct Usage: Codable, Equatable {
    var input = 0    // new input, including what was written to the cache
    var cached = 0   // input read back from the cache
    var output = 0
}

struct Session: Codable {
    var id: String
    var phase: Phase = .ready
    var project: String = ""
    var title: String?    // the name Claude gave the conversation
    var tool: String?
    var pendingTool: String?
    var model: String?
    var contextPercent: Int?
    var usage: Usage?
    var hostApp: String?
    var turnStarted: Double?
    var updated: Double = 0
    // Where we stopped reading the transcript, so each read covers only new lines
    var transcript: String?
    var offset: UInt64?
    var lastMessage: String?
    var lastUsage: Usage?
}

extension Session {
    static func projectName(_ path: String) -> String {
        // A worktree folder has a random name; show the project it belongs to.
        let base = path.range(of: "/.claude/worktrees/").map { String(path[..<$0.lowerBound]) } ?? path
        return base == NSHomeDirectory() ? "Home" : (base as NSString).lastPathComponent
    }

    /// The Claude app runs sessions without a project in folders like scratch-2026-12-30-ab12.
    var displayName: String {
        let scratch = project.range(of: "^scratch-[0-9]{4}-[0-9]{2}-[0-9]{2}", options: .regularExpression) != nil
        return scratch ? (title ?? "No project") : project
    }

    /// Applies one hook event. Returns false when the session has ended.
    mutating func apply(_ e: [String: Any], now: Double) -> Bool {
        let name = e["hook_event_name"] as? String ?? ""
        let toolName = e["tool_name"] as? String
        let fromSubagent = e["agent_id"] is String

        updated = now
        if let cwd = e["cwd"] as? String, !fromSubagent || project.isEmpty {
            project = Session.projectName(cwd)
        }
        if let t = e["session_title"] as? String, !t.isEmpty { title = t }
        if let m = e["model"] as? String, !fromSubagent { model = m }

        switch name {
        case "SessionStart":
            // Compaction sends this in the middle of a turn; ignore that one.
            if e["source"] as? String != "compact" { settle(.ready) }

        case "UserPromptSubmit":
            phase = .working
            turnStarted = now
            tool = nil
            pendingTool = nil

        case "PreToolUse":
            if fromSubagent {
                if phase == .working { tool = toolName }
            } else if toolName == "AskUserQuestion" {
                wait(for: toolName)
            } else {
                resume(toolName, now)
            }

        case "PostToolUse", "PostToolUseFailure":
            if phase == .needsYou {
                // Another tool running in parallel may finish while we still wait.
                if pendingTool == nil || pendingTool == toolName { resume(toolName, now) }
            } else if !fromSubagent {
                resume(toolName, now)
            }

        case "PermissionRequest":
            wait(for: toolName)

        case "Notification":
            switch e["notification_type"] as? String ?? "" {
            case "permission_prompt", "agent_needs_input", "elicitation_dialog", "elicitation_url_dialog":
                if phase != .needsYou { wait(for: nil) }
            case "idle_prompt":
                if phase == .working || phase == .needsYou { settle(.ready) }
            default: break
            }

        case "Stop": settle(.done)
        case "StopFailure": settle(.failed)
        case "Interrupt": settle(.ready)
        case "SessionEnd": return false
        default: break
        }
        return true
    }

    mutating func wait(for toolName: String?) {
        phase = .needsYou
        pendingTool = toolName
        if toolName != nil { tool = toolName }
    }

    mutating func resume(_ toolName: String?, _ now: Double) {
        phase = .working
        tool = toolName
        pendingTool = nil
        if turnStarted == nil { turnStarted = now }
    }

    private mutating func settle(_ p: Phase) {
        phase = p
        tool = nil
        pendingTool = nil
        turnStarted = nil
    }

    /// Ages out old states, so the cat does not work forever after a crash.
    func display(now: Double) -> Phase {
        let age = now - updated
        switch phase {
        case .working where age > 45 * 60: return .ready
        case .done where age > 5 * 60, .failed where age > 5 * 60: return .ready
        default: return phase
        }
    }
}

/// Plan limits. They belong to the account, not to one session.
struct Limits: Codable, Equatable {
    var fiveHour: Double?
    var fiveHourReset: Double?
    var sevenDay: Double?
    var sevenDayReset: Double?
    var updated: Double?
    var note: String?     // shown instead of numbers when there are none
}
