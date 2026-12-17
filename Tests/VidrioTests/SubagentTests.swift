import Testing
import Foundation
@testable import Vidrio

struct SubagentEventTests {
    @Test func testParsesStartDerivingTranscript() {
        let json = #"{"session_id":"s","transcript_path":"/p/s.jsonl","agent_id":"a1","agent_type":"Explore"}"#
        #expect(SubagentEvent.parse(fileName: "pane-1.17.42.start", contents: Data(json.utf8))
            == SubagentEvent(kind: .start, parentPaneID: "pane-1", agentID: "a1", agentType: "Explore",
                             transcriptPath: "/p/s/subagents/agent-a1.jsonl"))
    }

    @Test func testParsesStopPreferringAgentTranscript() {
        let json = #"{"transcript_path":"/p/s.jsonl","agent_id":"a1","agent_transcript_path":"/q/agent-a1.jsonl"}"#
        let event = SubagentEvent.parse(fileName: "pane-1.1.2.stop", contents: Data(json.utf8))
        #expect(event?.kind == .stop)
        #expect(event?.agentType == "")
        #expect(event?.transcriptPath == "/q/agent-a1.jsonl")
    }

    @Test func testRejectsBadEvents() {
        #expect(SubagentEvent.parse(fileName: "pane-1.1.2.start", contents: Data("not json".utf8)) == nil)
        #expect(SubagentEvent.parse(fileName: "pane-1.1.2.start", contents: Data(#"{"transcript_path":"/p/s.jsonl"}"#.utf8)) == nil)
        #expect(SubagentEvent.parse(fileName: "pane-1.1.2.start", contents: Data(#"{"agent_id":"a"}"#.utf8)) == nil)
        #expect(SubagentEvent.parse(fileName: "pane-1.1.2.other", contents: Data(#"{"agent_id":"a","transcript_path":"/p/s.jsonl"}"#.utf8)) == nil)
    }

    @Test func testTracker() {
        var tracker = SubagentTracker()
        let started = tracker.start(agentID: "a", parentPaneID: "p")
        let duplicate = tracker.start(agentID: "a", parentPaneID: "p")
        let startedB = tracker.start(agentID: "b", parentPaneID: "p")
        let first = tracker.stop(agentID: "a")
        let again = tracker.stop(agentID: "a")
        let second = tracker.stop(agentID: "b")
        let unknown = tracker.stop(agentID: "zzz")
        let reopened = tracker.start(agentID: "a", parentPaneID: "p")
        #expect(started == 1 && duplicate == nil && startedB == 2)
        #expect(first?.parentPaneID == "p" && first?.wasLast == false)
        #expect(again == nil)
        #expect(second?.parentPaneID == "p" && second?.wasLast == true)
        #expect(unknown == nil)
        #expect(reopened == nil)
    }

    @Test func testCrabRoundRobin() {
        var tracker = SubagentTracker()
        let crabs = (1...9).map { tracker.start(agentID: "a\($0)", parentPaneID: "p") }
        #expect(crabs == Array(1...8) + [1])
        _ = tracker.forget(parentPaneID: "p")
        #expect(tracker.start(agentID: "b", parentPaneID: "p") == 2)
        #expect(tracker.start(agentID: "c", parentPaneID: "q") == 1)
        #expect(tracker.start(agentID: "c", parentPaneID: "q") == nil)
    }

    @Test func testCrabNamedByAgentType() {
        var tracker = SubagentTracker()
        #expect(tracker.start(agentID: "a", parentPaneID: "p", agentType: "crabs:watson") == 5)
        #expect(tracker.start(agentID: "b", parentPaneID: "p", agentType: "crabs:watson") == 5)
        #expect(tracker.start(agentID: "c", parentPaneID: "p", agentType: "Little-John") == 6)
        #expect(tracker.start(agentID: "d", parentPaneID: "p", agentType: "Explore") == 4)
    }

    @Test func testTrackerForgetsEndedParent() {
        var tracker = SubagentTracker()
        _ = tracker.start(agentID: "a", parentPaneID: "p")
        _ = tracker.start(agentID: "b", parentPaneID: "q")
        let forgotten = tracker.forget(parentPaneID: "p")
        let stoppedA = tracker.stop(agentID: "a")
        let stoppedB = tracker.stop(agentID: "b")
        #expect(forgotten == ["a"])
        #expect(stoppedA == nil)
        #expect(stoppedB?.wasLast == true)
    }

    @Test func testTrackerCountsPerParent() {
        var tracker = SubagentTracker()
        _ = tracker.start(agentID: "a", parentPaneID: "p")
        _ = tracker.start(agentID: "b", parentPaneID: "q")
        let stopped = tracker.stop(agentID: "a")
        #expect(stopped?.wasLast == true)
    }
}

struct TranscriptRendererTests {
    private func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
    }

    private func line(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    @Test func testRendersToolUse() {
        let l = line(["type": "assistant", "message": ["content": [
            ["type": "tool_use", "name": "Bash", "input": ["command": "ls -la\nmore", "description": "List"]],
        ]]])
        #expect(TranscriptRenderer.render(l).map(plain) == ["● Bash(ls -la)"])
    }

    @Test func testToolUseFallsBackToFirstString() {
        let l = line(["type": "assistant", "message": ["content": [
            ["type": "tool_use", "name": "Custom", "input": ["count": 3, "thing": "x"]],
            ["type": "tool_use", "name": "Empty", "input": [:] as [String: Any]],
        ]]])
        #expect(TranscriptRenderer.render(l).map(plain) == ["● Custom(x)", "● Empty()"])
    }

    @Test func testRendersTextAndSkipsThinking() {
        let l = line(["type": "assistant", "message": ["content": [
            ["type": "thinking", "thinking": ""], ["type": "text", "text": "Now the lab.\nSecond"],
        ]]])
        #expect(TranscriptRenderer.render(l).map(plain) == ["● Now the lab.", "Second"])
    }

    @Test func testRendersResults() {
        let error = line(["type": "user", "message": ["content": [
            ["type": "tool_result", "content": "boom\nstack", "is_error": true],
        ]]])
        let out = TranscriptRenderer.render(error)
        #expect(out.map(plain) == ["  ⎿ error: boom"])
        #expect(out.first?.contains("✗") == false)
        #expect(out.first?.contains("\u{1B}[31m") == true)
        let blocks = line(["type": "user", "message": ["content": [
            ["type": "tool_result", "content": [["type": "text", "text": "ok\nrest"]]],
        ]]])
        #expect(TranscriptRenderer.render(blocks).map(plain) == ["  ⎿ ok"])
    }

    @Test func testSkipsUnknownAndMalformed() {
        #expect(TranscriptRenderer.render(#"{"type":"api-request","params":{}}"#).isEmpty)
        #expect(TranscriptRenderer.render(#"{"type":"future-thing"}"#).isEmpty)
        #expect(TranscriptRenderer.render("{not json").isEmpty)
        #expect(TranscriptRenderer.render("").isEmpty)
    }

    @Test func testStripsControlSequencesFromTranscript() {
        let hostile = "hi\u{1B}]9;pwned\u{07}\u{9B}2J\tok"
        let text = line(["type": "assistant", "message": ["content": [["type": "text", "text": hostile]]]])
        let result = line(["type": "user", "message": ["content": [["type": "tool_result", "content": hostile]]]])
        let tool = line(["type": "assistant", "message": ["content": [
            ["type": "tool_use", "name": "X\u{1B}]52;c;Zm9v\u{07}", "input": ["command": hostile]],
        ]]])
        #expect(TranscriptRenderer.render(text).map(plain) == ["● hi]9;pwned2J\tok"])
        #expect(TranscriptRenderer.render(result).map(plain) == ["  ⎿ hi]9;pwned2J\tok"])
        #expect(TranscriptRenderer.render(tool).map(plain) == ["● X]52;c;Zm9v(hi]9;pwned2J\tok)"])
        #expect(TranscriptRenderer.sanitized("a\u{1B}b\u{7F}c\u{85}d") == "abcd")
    }

    @Test func testDropsPromptNowShownInHeader() {
        #expect(TranscriptRenderer.render(line(["type": "user", "message": ["content": "Find X\nmore"]])).isEmpty)
    }
}

struct TranscriptTailTests {
    @Test func testTailBuffersPartialLines() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        var tail = TranscriptTail(path: url.path)
        let missing = tail.readNewLines()
        try Data("one\ntw".utf8).write(to: url)
        let first = tail.readNewLines()
        let handle = try FileHandle(forWritingTo: url)
        handle.seekToEndOfFile()
        handle.write(Data("o\nthree\n".utf8))
        try handle.close()
        let second = tail.readNewLines()
        let third = tail.readNewLines()
        #expect(missing.isEmpty)
        #expect(first == ["one"])
        #expect(second == ["two", "three"])
        #expect(third.isEmpty)
    }
}
