import Foundation

/// Reads the complete lines appended to a file since the last read.
struct TranscriptTail {
    let path: String
    private var offset: UInt64 = 0
    private var partial = Data()

    init(path: String) {
        self.path = path
    }

    /// A missing file reads as nothing yet: the hook can fire before the first write.
    mutating func readNewLines() -> [String] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil,
              let data = try? handle.readToEnd(), !data.isEmpty
        else { return [] }
        offset += UInt64(data.count)
        partial.append(data)
        guard let lastNewline = partial.lastIndex(of: 0x0A) else { return [] }
        let complete = partial[partial.startIndex..<lastNewline]
        partial = Data(partial[(lastNewline + 1)...])
        return complete.split(separator: 0x0A, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
    }
}

/// `Vidrio --agent-view <transcript.jsonl>`: what runs inside a subagent pane. Follows the
/// transcript and stays alive once it's finished, so the pane stays open until closed.
enum SubagentViewer {
    static let flag = "--agent-view"

    /// `fallbackTitle` names the pane until the transcript's description is known. The pane's
    /// working state is set by the app, not here: a late `working` would undo its `done`.
    static func run(transcriptPath: String, fallbackTitle: String?) -> Never {
        let metaPath = String(transcriptPath.dropLast(".jsonl".count)) + ".meta.json"
        var tail = TranscriptTail(path: transcriptPath)
        var titled = false
        var finished = false
        if let fallbackTitle, !fallbackTitle.isEmpty { setTitle(fallbackTitle) }
        while true {
            let lines = tail.readNewLines().flatMap(TranscriptRenderer.render)
            if !lines.isEmpty { write(lines.joined(separator: "\n") + "\n") }

            let meta = (try? Data(contentsOf: URL(fileURLWithPath: metaPath)))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            if !titled, let description = meta?["description"] as? String, !description.isEmpty {
                setTitle(description)
                titled = true
            }
            // Only once the last lines are out; `lines` is empty when nothing new was read.
            if !finished, meta?["finished"] as? Bool == true, lines.isEmpty {
                write("\n\u{1B}[2m✓ finished\u{1B}[0m\n\u{1B}]7771;done\u{07}")
                finished = true
            }
            // Keeps reading after the end, slowly, in case the last lines land after `finished`.
            usleep(finished ? 2_000_000 : 250_000)
        }
    }

    private static func setTitle(_ title: String) {
        write("\u{1B}]2;\(TranscriptRenderer.sanitized(title))\u{07}")
    }

    private static func write(_ text: String) {
        FileHandle.standardOutput.write(Data(text.utf8))
    }
}
