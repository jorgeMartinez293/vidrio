import Foundation

/// What a subagent pane's header shows, reduced from the subagent's transcript lines and its
/// `.meta.json`. The viewer sends it to the app as `OSC 7772;<base64 JSON>`.
struct SubagentStatus: Codable, Equatable {
    var prompt = ""
    var tool = ""
    var toolRunning = false
    var tools = 0
    var errors = 0
    /// Context size of the last assistant message; summing turns would count it many times.
    var tokens = 0
    var startedAt: Date?
    var finishedAt: Date?
    var work = ""
    /// Id of the last tool call, so only its result clears `toolRunning`.
    var runningID = ""
    /// Newest line timestamp, which becomes `finishedAt` once the meta says finished.
    var lastSeenAt: Date?

    static let oscCode = 7772
    /// The header shows at most 3 lines; prompts can hold tens of KB of pasted context,
    /// which would be re-sent on every status change and re-measured on every redraw.
    static let promptLimit = 1000

    nonisolated(unsafe) private static let dateParser: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// Unknown or malformed lines leave the status unchanged.
    mutating func apply(line: String) {
        guard let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let message = json["message"] as? [String: Any]
        else { return }
        if let stamp = json["timestamp"] as? String, let date = Self.dateParser.date(from: stamp) {
            if startedAt == nil { startedAt = date }
            lastSeenAt = date
        }
        switch (json["type"] as? String, message["content"]) {
        case ("user", let text as String):
            let head = text.count > Self.promptLimit ? text.prefix(Self.promptLimit) + "…" : text
            prompt = head.split(separator: "\n", omittingEmptySubsequences: false)
                .map { TranscriptRenderer.sanitized(String($0)) }.joined(separator: "\n")
        case ("assistant", let blocks as [[String: Any]]):
            for block in blocks where block["type"] as? String == "tool_use" {
                tool = TranscriptRenderer.toolCall(name: block["name"] as? String ?? "Tool",
                                                   input: block["input"] as? [String: Any] ?? [:])
                runningID = block["id"] as? String ?? ""
                toolRunning = true
                tools += 1
            }
            if let usage = message["usage"] as? [String: Any] {
                tokens = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
                    .reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
            }
        case ("user", let blocks as [[String: Any]]):
            for block in blocks where block["type"] as? String == "tool_result" {
                if block["is_error"] as? Bool == true { errors += 1 }
                if block["tool_use_id"] as? String == runningID { toolRunning = false }
            }
        default:
            break
        }
    }

    mutating func apply(meta: [String: Any]) {
        let description = meta["description"] as? String ?? ""
        let word = description.split(whereSeparator: \.isWhitespace).first
            .map { String($0.filter(\.isLetter)).capitalized } ?? ""
        work = !word.isEmpty ? word : TranscriptRenderer.sanitized(meta["agentType"] as? String ?? "")
        if meta["finished"] as? Bool == true, finishedAt == nil { finishedAt = lastSeenAt ?? Date() }
    }

    func oscPayload() -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return ((try? encoder.encode(self)) ?? Data()).base64EncodedString()
    }

    static func parse(oscPayload: String) -> SubagentStatus? {
        guard let data = Data(base64Encoded: oscPayload) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(SubagentStatus.self, from: data)
    }
}
