import Testing
import Foundation
@testable import Vidrio

struct SubagentStatusTests {
    private func prompt(_ text: String, at time: String = "2026-11-25T14:44:10.811Z") -> String {
        let content = String(data: try! JSONSerialization.data(withJSONObject: [text], options: .fragmentsAllowed), encoding: .utf8)!
        return #"{"type":"user","timestamp":"\#(time)","message":{"content":\#(content.dropFirst().dropLast())}}"#
    }

    private func toolUse(_ id: String, _ name: String, _ input: String) -> String {
        #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":\#(input)}]}}"#
    }

    private func result(_ id: String, error: Bool = false) -> String {
        #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"\#(id)","is_error":\#(error),"content":"x"}]}}"#
    }

    private func usage(input: Int, creation: Int, read: Int, output: Int) -> String {
        #"{"type":"assistant","message":{"content":[],"usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(creation),"cache_read_input_tokens":\#(read),"output_tokens":\#(output)}}}"#
    }

    private func date(_ iso: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: iso)!
    }

    @Test func testTracksPromptToolAndCounters() {
        var status = SubagentStatus()
        status.apply(line: prompt("Find X"))
        status.apply(line: toolUse("t1", "Grep", #"{"pattern":"Auth"}"#))
        status.apply(line: result("t1", error: true))
        #expect(status.prompt == "Find X")
        #expect(status.tool == "Grep(Auth)")
        #expect(status.toolRunning == false)
        #expect(status.tools == 1)
        #expect(status.errors == 1)
    }

    @Test func testRunningFollowsLastCall() {
        var status = SubagentStatus()
        status.apply(line: toolUse("t1", "Grep", #"{"pattern":"A"}"#))
        status.apply(line: toolUse("t2", "Read", #"{"file_path":"/b"}"#))
        status.apply(line: result("t1"))
        #expect(status.tool == "Read(/b)")
        #expect(status.toolRunning == true)
        status.apply(line: result("t2"))
        #expect(status.toolRunning == false)
        #expect(status.tools == 2)
    }

    @Test func testTokensAreLastContextPlusOutput() {
        var status = SubagentStatus()
        status.apply(line: usage(input: 2, creation: 10, read: 20, output: 5))
        status.apply(line: usage(input: 1, creation: 0, read: 40, output: 9))
        #expect(status.tokens == 50)
    }

    @Test func testTimestamps() {
        var status = SubagentStatus()
        status.apply(line: prompt("Go"))
        status.apply(line: prompt("Later", at: "2026-11-25T14:45:00.000Z"))
        #expect(status.startedAt == date("2026-11-25T14:44:10.811Z"))
        #expect(status.finishedAt == nil)
        status.apply(meta: ["finished": true])
        #expect(status.finishedAt == date("2026-11-25T14:45:00.000Z"))
    }

    @Test func testWorkWord() {
        var status = SubagentStatus()
        status.apply(meta: ["description": "audit installed apps"])
        #expect(status.work == "Audit")
        status.apply(meta: ["description": "", "agentType": "Explore"])
        #expect(status.work == "Explore")
        status.apply(meta: ["description": "\"Fix: bug"])
        #expect(status.work == "Fix")
    }

    @Test func testSanitizesAndKeepsLastPrompt() {
        var status = SubagentStatus()
        status.apply(line: prompt("a\u{1B}]2;x\u{07}b"))
        #expect(!status.prompt.unicodeScalars.contains { $0.value < 0x20 && $0 != "\n" && $0 != "\t" })
        #expect(status.prompt == "a]2;xb")
        status.apply(line: prompt("Next"))
        #expect(status.prompt == "Next")
    }

    @Test func testCapsHugePrompt() {
        var status = SubagentStatus()
        status.apply(line: prompt(String(repeating: "word ", count: 5000)))
        #expect(status.prompt.count <= SubagentStatus.promptLimit + 1)
        #expect(status.prompt.hasSuffix("…"))
    }

    @Test func testIgnoresUnknownLines() {
        var status = SubagentStatus()
        status.apply(line: "not json")
        status.apply(line: #"{"type":"attachment"}"#)
        #expect(status == SubagentStatus())
    }

    @Test func testOSCRoundTrip() {
        var status = SubagentStatus()
        status.apply(line: prompt("a;b\n\"c\""))
        status.apply(line: toolUse("t1", "Bash", #"{"command":"ls"}"#))
        #expect(SubagentStatus.parse(oscPayload: status.oscPayload()) == status)
        #expect(SubagentStatus.parse(oscPayload: "%%%") == nil)
    }
}

extension SubagentStatusTests {
    @Test func testPromptDropsSystemReminders() {
        var status = SubagentStatus()
        let text = "<system-reminder>\\nnoise\\n</system-reminder>\\n\\nFind X"
        status.apply(line: #"{"type":"user","message":{"content":"\#(text)"}}"#)
        #expect(status.prompt == "Find X")
    }
}

extension SubagentStatusTests {
    @Test func testModelAndEffort() {
        var status = SubagentStatus()
        status.apply(line: #"{"type":"assistant","effort":"medium","message":{"model":"claude-haiku-5-5","content":[]}}"#)
        #expect(status.model == "claude-haiku-5-5" && status.effort == "medium")
        #expect(SubagentStatus.modelName("claude-haiku-5-5") == "Haiku 5.5")
        #expect(SubagentStatus.modelName("claude-sonnet-4-5-20250929") == "Sonnet 4.5")
        #expect(SubagentStatus.modelName("claude-opus-5-5") == "Opus 5.5")
    }
}
