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
        #expect(started && !duplicate && startedB)
        #expect(first?.parentPaneID == "p" && first?.wasLast == false)
        #expect(again == nil)
        #expect(second?.parentPaneID == "p" && second?.wasLast == true)
        #expect(unknown == nil)
        #expect(!reopened)
    }

    @Test func testTrackerCountsPerParent() {
        var tracker = SubagentTracker()
        _ = tracker.start(agentID: "a", parentPaneID: "p")
        _ = tracker.start(agentID: "b", parentPaneID: "q")
        let stopped = tracker.stop(agentID: "a")
        #expect(stopped?.wasLast == true)
    }
}
