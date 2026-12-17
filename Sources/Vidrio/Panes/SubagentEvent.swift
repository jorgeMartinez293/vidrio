import Foundation

/// A Claude Code subagent starting or stopping in a pane, read from a file the agent hook
/// writes (`<pane-id>.<time>.<pid>.<start|stop>`, holding the hook's JSON input).
struct SubagentEvent: Equatable {
    enum Kind { case start, stop }

    let kind: Kind
    let parentPaneID: String
    let agentID: String
    let agentType: String
    /// The subagent's own transcript (JSONL).
    let transcriptPath: String

    static func parse(fileName: String, contents: Data) -> SubagentEvent? {
        let kind: Kind
        if fileName.hasSuffix(".start") { kind = .start }
        else if fileName.hasSuffix(".stop") { kind = .stop }
        else { return nil }
        guard let parent = fileName.split(separator: ".").first.map(String.init), !parent.isEmpty,
              let json = (try? JSONSerialization.jsonObject(with: contents)) as? [String: Any],
              let agentID = json["agent_id"] as? String, !agentID.isEmpty
        else { return nil }

        let transcript: String
        if let path = json["agent_transcript_path"] as? String, !path.isEmpty {
            transcript = path
        } else if let session = json["transcript_path"] as? String, session.hasSuffix(".jsonl") {
            // Subagent transcripts live next to the session's: `<session>/subagents/agent-<id>.jsonl`.
            transcript = String(session.dropLast(".jsonl".count)) + "/subagents/agent-\(agentID).jsonl"
        } else {
            return nil
        }
        return SubagentEvent(
            kind: kind, parentPaneID: parent, agentID: agentID,
            agentType: json["agent_type"] as? String ?? "", transcriptPath: transcript
        )
    }
}

/// Which subagents are running, per parent pane.
struct SubagentTracker {
    private var running: [String: String] = [:] // agent id -> parent pane id
    private var seen: Set<String> = []
    private var started: [String: Int] = [:] // parent pane id -> subagents started, ever

    /// The crab for the new subagent: the one its type is named after (`crabs:alfred`), else
    /// siblings take crabs 1...8 in turn. Nil for an agent already seen, so a repeated start
    /// never opens a second pane.
    mutating func start(agentID: String, parentPaneID: String, agentType: String = "") -> Int? {
        guard seen.insert(agentID).inserted else { return nil }
        running[agentID] = parentPaneID
        let n = started[parentPaneID, default: 0]
        started[parentPaneID] = n + 1
        return CrabSprites.number(forAgentType: agentType) ?? n % CrabSprites.count + 1
    }

    /// Drops the running agents of a parent whose Claude session ended: their stop may
    /// never come. Returns their ids.
    mutating func forget(parentPaneID: String) -> [String] {
        let ids = running.filter { $0.value == parentPaneID }.map(\.key).sorted()
        ids.forEach { running[$0] = nil }
        return ids
    }

    /// Nil for an agent that isn't running. `wasLast`: its parent has none left.
    mutating func stop(agentID: String) -> (parentPaneID: String, wasLast: Bool)? {
        guard let parent = running.removeValue(forKey: agentID) else { return nil }
        return (parent, !running.values.contains(parent))
    }
}
