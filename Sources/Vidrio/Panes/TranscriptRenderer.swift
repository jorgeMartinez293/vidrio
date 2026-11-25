import Foundation

/// Turns Claude Code transcript lines (JSONL) into terminal lines styled like Claude Code's
/// own output. The transcript format is undocumented, so anything unrecognized is skipped.
enum TranscriptRenderer {
    private static let reset = "\u{1B}[0m"
    private static let dim = "\u{1B}[2m"
    private static let bold = "\u{1B}[1m"
    private static let red = "\u{1B}[31m"
    private static let green = "\u{1B}[32m"

    /// Input keys that best describe a tool call, most telling first.
    private static let argumentKeys = ["command", "file_path", "pattern", "url", "query", "description", "prompt"]

    static func render(_ line: String) -> [String] {
        guard let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let message = json["message"] as? [String: Any]
        else { return [] }
        switch (json["type"] as? String, message["content"]) {
        case ("user", let prompt as String):
            return prompt.split(separator: "\n", omittingEmptySubsequences: false).prefix(3)
                .map { "\(dim)› \(truncated(sanitized(String($0)), 200))\(reset)" }
        case ("assistant", let blocks as [[String: Any]]):
            return blocks.flatMap(assistantLines)
        case ("user", let blocks as [[String: Any]]):
            return blocks.compactMap(resultLine)
        default:
            return []
        }
    }

    private static func assistantLines(_ block: [String: Any]) -> [String] {
        switch block["type"] as? String {
        case "text":
            guard let text = block["text"] as? String, !text.isEmpty else { return [] }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { sanitized(String($0)) }
            return ["● " + lines[0]] + lines.dropFirst()
        case "tool_use":
            let name = sanitized(block["name"] as? String ?? "Tool")
            return ["\(green)●\(reset) \(bold)\(name)\(reset)(\(argument(block["input"] as? [String: Any] ?? [:])))"]
        default:
            return []
        }
    }

    /// A tool call as the log writes it, without styling: `Name(argument)`.
    static func toolCall(name: String, input: [String: Any]) -> String {
        "\(sanitized(name))(\(argument(input)))"
    }

    private static func argument(_ input: [String: Any]) -> String {
        let argument = argumentKeys.lazy.compactMap { input[$0] as? String }.first
            ?? input.keys.sorted().lazy.compactMap { input[$0] as? String }.first
            ?? ""
        return truncated(sanitized(firstLine(argument)), 100)
    }

    private static func resultLine(_ block: [String: Any]) -> String? {
        guard block["type"] as? String == "tool_result" else { return nil }
        let text: String
        switch block["content"] {
        case let string as String: text = string
        case let parts as [[String: Any]]: text = parts.lazy.compactMap { $0["text"] as? String }.first ?? ""
        default: text = ""
        }
        let summary = truncated(sanitized(firstLine(text)), 100)
        return block["is_error"] as? Bool == true
            ? "\(red)  ⎿ ✗ \(summary)\(reset)"
            : "\(dim)  ⎿ \(summary)\(reset)"
    }

    /// Drops control characters (C0 except tab, DEL, C1). Transcripts hold text from files
    /// and web pages; their escape sequences would otherwise reach the pane's OSC handlers.
    static func sanitized(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            let v = scalar.value
            return (v >= 0x20 || v == 0x09) && !(0x7F...0x9F).contains(v)
        }))
    }

    private static func firstLine(_ text: String) -> String {
        String(text.prefix { $0 != "\n" })
    }

    private static func truncated(_ text: String, _ limit: Int) -> String {
        text.count > limit ? text.prefix(limit) + "…" : text
    }
}
