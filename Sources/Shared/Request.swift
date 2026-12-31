// A permission request or question that can be answered from the Touch Bar.
import Foundation

struct Choice: Codable {
    var id: String      // allow, always, deny, or option-N
    var label: String
}

struct Request: Codable {
    var id: String
    var session: String
    var project: String
    var fromSubagent: Bool
    var tool: String
    var key: String         // identifies the exact call, to spot when it was answered elsewhere
    var title: String
    var detail: String
    var choices: [Choice]   // empty: can only be answered in Claude itself
    var pid: Int32          // the hook that is waiting for the answer
    var created: Double

    var isAlive: Bool { kill(pid, 0) == 0 }
}
