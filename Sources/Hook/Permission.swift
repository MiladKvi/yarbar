// Turns a PermissionRequest event into Touch Bar buttons, and a tap into Claude Code's answer format.
import Foundation

enum Permission {
    /// Longer than this can't be reviewed on a Touch Bar, so no Allow button is offered.
    static let maxDetail = 2000

    static func key(_ e: [String: Any]) -> String {
        let input = e["tool_input"] as? [String: Any] ?? [:]
        let data = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys])) ?? Data()
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325   // FNV-1a
        for b in data { hash = (hash ^ UInt64(b)) &* 0x100_0000_01b3 }
        return (e["tool_name"] as? String ?? "") + "-" + String(hash, radix: 16)
    }

    static func makeRequest(_ e: [String: Any], session: Session, now: Double) -> Request {
        let tool = e["tool_name"] as? String ?? "Tool"
        let input = e["tool_input"] as? [String: Any] ?? [:]
        var title = "Allow \(tool)?"
        var detail = summary(input)
        var choices: [Choice] = []

        if tool == "AskUserQuestion" {
            title = "Claude asks"
            detail = "Answer in Claude"
            if let q = singleQuestion(input) {
                detail = q.text
                choices = q.labels.enumerated().map { Choice(id: "option-\($0.offset)", label: $0.element) }
            }
        } else if tool == "ExitPlanMode" {
            title = "Plan ready"
            detail = "Review the plan in Claude"
        } else if detail.count > maxDetail {
            title = "\(tool): too long to review here"
            detail = String(detail.prefix(200)) + "…"
        } else {
            choices.append(Choice(id: "allow", label: "Allow"))
            if let (_, label) = always(e) { choices.append(Choice(id: "always", label: label)) }
            choices.append(Choice(id: "deny", label: "Deny"))
        }
        return Request(id: UUID().uuidString, session: session.id, project: session.project,
                       fromSubagent: e["agent_id"] is String, tool: tool, key: key(e),
                       title: title, detail: detail, choices: choices,
                       pid: getpid(), created: now)
    }

    /// The JSON that Claude Code expects back, or nil to make no decision.
    static func response(_ choice: String, _ e: [String: Any]) -> [String: Any]? {
        var decision: [String: Any]
        switch choice {
        case "allow":
            decision = ["behavior": "allow"]
        case "always":
            guard let (rule, _) = always(e) else { return nil }
            decision = ["behavior": "allow", "updatedPermissions": [rule]]
        case "deny":
            decision = ["behavior": "deny", "message": "The user denied this from the Touch Bar."]
        default:
            guard choice.hasPrefix("option-"), let i = Int(choice.dropFirst(7)),
                  var input = e["tool_input"] as? [String: Any],
                  let q = singleQuestion(input), q.labels.indices.contains(i) else { return nil }
            input["answers"] = [q.text: q.labels[i]]
            decision = ["behavior": "allow", "updatedInput": input]
        }
        return ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision] as [String: Any]]
    }

    // MARK: Helpers

    private static func summary(_ input: [String: Any]) -> String {
        for name in ["command", "file_path", "notebook_path", "url", "query", "pattern", "path"] {
            if let s = input[name] as? String, !s.isEmpty {
                return s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ⏎ ")
            }
        }
        guard let d = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    /// The first "don't ask again" rule Claude Code suggests, if it is a simple one we can describe.
    private static func always(_ e: [String: Any]) -> ([String: Any], String)? {
        for s in e["permission_suggestions"] as? [[String: Any]] ?? [] {
            switch s["type"] as? String ?? "" {
            case "addRules":
                guard s["behavior"] as? String == "allow",
                      let rules = s["rules"] as? [[String: Any]], rules.count == 1,
                      let tool = rules[0]["toolName"] as? String else { continue }
                let what = rules[0]["ruleContent"] as? String ?? "all \(tool)"
                return (s, "Always: " + (what.count > 24 ? String(what.prefix(23)) + "…" : what))
            case "setMode" where s["mode"] as? String == "acceptEdits":
                return (s, "Allow all edits")
            default: continue
            }
        }
        return nil
    }

    private static func singleQuestion(_ input: [String: Any]) -> (text: String, labels: [String])? {
        guard let qs = input["questions"] as? [[String: Any]], qs.count == 1,
              qs[0]["multiSelect"] as? Bool != true,
              let text = qs[0]["question"] as? String,
              let options = qs[0]["options"] as? [[String: Any]] else { return nil }
        let labels = options.compactMap { $0["label"] as? String }
        guard !labels.isEmpty, labels.count == options.count, labels.count <= 4 else { return nil }
        return (text, labels)
    }
}
