// Adds up token usage from the session transcript. Only the numbers are kept.
import Foundation

extension Session {
    mutating func countTokens(_ e: [String: Any]) {
        guard let raw = e["transcript_path"] as? String,
              let fh = FileHandle(forReadingAtPath: (raw as NSString).expandingTildeInPath) else { return }
        defer { fh.closeFile() }

        let end = fh.seekToEndOfFile()
        if transcript != raw || end < (offset ?? 0) {
            transcript = raw; offset = 0; usage = nil; lastMessage = nil; lastUsage = nil
        }
        let start = offset ?? 0
        guard end > start else { return }
        fh.seek(toFileOffset: start)
        let data = fh.readDataToEndOfFile()
        // The last line may still be half written; leave it for next time.
        guard let cut = data.lastIndex(of: 10) else { return }
        offset = start + UInt64(data.distance(from: data.startIndex, to: cut)) + 1

        var total = usage ?? Usage()
        for line in data[data.startIndex..<cut].split(separator: 10) {
            guard let o = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            if let t = (o["customTitle"] ?? o["aiTitle"]) as? String, !t.isEmpty { title = t }
            guard let message = o["message"] as? [String: Any],
                  let u = message["usage"] as? [String: Any] else { continue }
            func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            let one = Usage(input: n("input_tokens") + n("cache_creation_input_tokens"),
                            cached: n("cache_read_input_tokens"), output: n("output_tokens"))
            // One reply is written as several lines with the same id; count it once.
            if let id = message["id"] as? String, id == lastMessage, let old = lastUsage {
                total.input -= old.input; total.cached -= old.cached; total.output -= old.output
            }
            total.input += one.input; total.cached += one.cached; total.output += one.output
            lastMessage = message["id"] as? String
            lastUsage = one
        }
        usage = total

        if let size = ((e["context_window"] as? [String: Any])?["context_window_size"] as? NSNumber)?.doubleValue,
           size > 0, let u = lastUsage, u.input + u.cached > 0 {
            contextPercent = min(100, Int((Double(u.input + u.cached) / size * 100).rounded()))
        }
    }
}
