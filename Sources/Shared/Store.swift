// Everything the app and the hook tool exchange goes through these local files.
import Foundation

/// Written by the app while it runs, so hooks know whether anyone can answer.
struct AppInfo: Codable {
    var pid: Int32
    var answers: Bool
}

enum Store {
    static var root: URL {
        if let p = ProcessInfo.processInfo.environment["YARBAR_HOME"] { return URL(fileURLWithPath: p) }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/YarBar")
    }
    static var sessionsDir: URL { root.appendingPathComponent("sessions") }
    static var requestsDir: URL { root.appendingPathComponent("requests") }
    static var limitsFile: URL { root.appendingPathComponent("limits.json") }
    static var claudePathFile: URL { root.appendingPathComponent("claude-path") }
    static var appFile: URL { root.appendingPathComponent("app.json") }

    static func prepare() {
        for dir in [root, sessionsDir, requestsDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
        }
    }

    static func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }

    static func write<T: Encodable>(_ value: T, _ url: URL) {
        guard let d = try? JSONEncoder().encode(value) else { return }
        try? d.write(to: url, options: .atomic)
    }

    static func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }

    // MARK: Sessions

    static func sessionFile(_ id: String) -> URL {
        let safe = String(id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "_" }.prefix(80))
        return sessionsDir.appendingPathComponent(safe + ".json")
    }

    static func sessions(now: Double) -> [Session] {
        files(sessionsDir, "json").compactMap { url -> Session? in
            guard let s = read(Session.self, url) else { return nil }
            if now - s.updated > 12 * 3600 { remove(url); return nil }
            return s
        }
    }

    // MARK: Requests

    static func requestFile(_ id: String) -> URL { requestsDir.appendingPathComponent(id + ".json") }
    static func answerFile(_ id: String) -> URL { requestsDir.appendingPathComponent(id + ".answer") }

    /// Requests whose hook is still waiting, oldest first. Leftovers are deleted.
    static func requests() -> [Request] {
        files(requestsDir, "json").compactMap { url -> Request? in
            guard let r = read(Request.self, url) else { return nil }
            if !r.isAlive { close(r); return nil }
            return r
        }.sorted { $0.created < $1.created }
    }

    static func close(_ r: Request) {
        remove(requestFile(r.id))
        remove(answerFile(r.id))
    }

    private static func files(_ dir: URL, _ ext: String) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == ext }
    }
}
