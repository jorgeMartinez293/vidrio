# Subagent Panes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When Claude Code in a vidrio pane launches a subagent, open a normal-looking pane that renders that subagent's transcript live, with per-subagent attention and an "All subagents finished" notice on the parent.

**Architecture:** Two new Claude Code hook events (`SubagentStart`, `SubagentStop`) make the existing `vidrio-agent-state` script drop the raw hook JSON into `~/.config/vidrio/agent-state/subagents/`. The app's existing `~/.config` watcher hands those files to a new `SubagentPanes` coordinator, which opens a grid pane running `Vidrio --agent-view <transcript.jsonl>`: the main binary in a CLI mode that tails the JSONL and prints it with ANSI colors. Pane title and status dot go through existing terminal paths (OSC 2 title, OSC 7771 agent state).

**Tech Stack:** Swift 6.1, AppKit, SwiftTerm (vendored), Swift Testing (`import Testing`), SwiftPM.

**Spec:** `docs/superpowers/specs/2026-11-25-subagent-panes-design.md`

## Global Constraints

- All code, comments, commit messages in English.
- No new dependencies, no new SwiftPM targets, no Makefile changes (the viewer is a mode of the `Vidrio` binary).
- The hook script stays POSIX `sh`, no `jq`, never fails loudly (always `exit 0`), does nothing outside a vidrio pane (`VIDRIO_PANE_ID` unset or invalid).
- Subagent panes use the exact same cell/chrome/backdrop/status view as any pane (`GridViewController`'s normal add path).
- New subagent panes never take focus.
- Excluded agent types default: `["web-fetch"]`, editable in Settings.
- Every subagent pane notifies on `done` and `error` (existing `AttentionCenter.apply` rules).
- "All subagents finished" only when the parent pane's `agentState != .working` at that moment.
- Panes stay open after the subagent finishes until the user closes them.
- Run tests with `swift test` (this machine has Command Line Tools only; `Package.swift` already handles the Testing framework path).

## Review Focus

1. Start and stop events for one agent land in the same watcher batch (fast subagent): the pane must still open and end as `done`. Pinned in Task 3 (`SubagentTracker` start-then-stop) and Task 6 (starts applied before stops).
2. Transcript file not yet created when the viewer starts (hook fires before the first write): viewer waits instead of exiting. Pinned in Task 5 (`TranscriptTail` on a missing file returns no lines, no crash).
3. A JSONL line split across two reads: must not be rendered as two broken entries. Pinned in Task 5 (`TranscriptTail` partial-line test).
4. Unknown / future transcript entry types and malformed lines: skipped silently. Pinned in Task 4.
5. Duplicate `SubagentStart` for the same `agent_id` (hook retried, watcher re-reports a path): only one pane. Pinned in Task 3.

---

### Task 1: Excluded agent types setting

**Files:**
- Modify: `Sources/Vidrio/Settings/TerminalSettings.swift` (property, `defaults`, `CodingKeys`, `init(from:)`)
- Modify: `Sources/Vidrio/Settings/SettingsView.swift` ("Agents" section, ~line 88)
- Modify: `Sources/Vidrio/Settings/SettingsViewModel.swift` (binding)
- Test: `Tests/VidrioTests/TerminalSettingsTests.swift`

**Interfaces:**
- Produces: `TerminalSettings.subagentPaneExclusions: [String]`, default `["web-fetch"]`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func testSubagentExclusionsDefaultAndDecode() throws {
    #expect(TerminalSettings.defaults.subagentPaneExclusions == ["web-fetch"])
    let old = try JSONDecoder().decode(TerminalSettings.self, from: Data("{}".utf8))
    #expect(old.subagentPaneExclusions == ["web-fetch"])
    let custom = try JSONDecoder().decode(TerminalSettings.self, from: Data(#"{"subagentPaneExclusions":["Explore"]}"#.utf8))
    #expect(custom.subagentPaneExclusions == ["Explore"])
}
```

- [ ] **Step 2: Run** `swift test --filter testSubagentExclusionsDefaultAndDecode` — expect a compile failure (no member `subagentPaneExclusions`).
- [ ] **Step 3: Add the property** following the existing `decodeIfPresent(...) ?? d.x` pattern.
- [ ] **Step 4: Settings UI.** In the "Agents" section, below the hooks toggle: `TextField("Don't open panes for", text: viewModel.subagentExclusionsText)` where `subagentExclusionsText: Binding<String>` in `SettingsViewModel` joins with `", "` and splits on commas, trimming whitespace and dropping empties. Footer gains one sentence: "Subagents of these types (comma-separated) don't get their own pane."
- [ ] **Step 5: Run** `swift test` — all pass.
- [ ] **Step 6: Commit** `git commit -m "Add setting for agent types that don't get subagent panes"`

---

### Task 2: Hook events for subagents

**Files:**
- Modify: `Sources/Vidrio/Panes/AgentState.swift` (`AgentHooks.events`, `AgentHooks.script`, new `subagentDirectory`)
- Test: `Tests/VidrioTests/FeatureLogicTests.swift` (`AgentHooksTests`)

**Interfaces:**
- Produces: `AgentHooks.subagentDirectory: URL` = `stateDirectory/subagents`. Event files named `<paneID>.<anything>.start` / `<paneID>.<anything>.stop`, content = raw hook stdin JSON.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func testInstallsSubagentEvents() {
    let merged = AgentHooks.merged([:], scriptPath: "/x/vidrio-agent-state")
    let hooks = merged["hooks"] as! [String: Any]
    func command(_ event: String) -> String? {
        ((hooks[event] as? [[String: Any]])?.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String
    }
    #expect(command("SubagentStart") == "\"/x/vidrio-agent-state\" subagent-start")
    #expect(command("SubagentStop") == "\"/x/vidrio-agent-state\" subagent-stop")
    #expect(AgentHooks.isInstalled(in: merged))
    #expect(AgentHooks.script.contains("agent-state/subagents"))
}
```

Plus a script behavior test: write `AgentHooks.script` to a temp file, run it with `/bin/sh` via `Process` with env `HOME=<tmpdir>`, `VIDRIO_PANE_ID=pane-1`, arg `subagent-start`, stdin `{"agent_id":"a1"}`. Assert exactly one file in `<tmp>/.config/vidrio/agent-state/subagents/` whose name starts with `pane-1.` and ends with `.start`, containing the stdin, and that `<tmp>/.config/vidrio/agent-state/pane-1` does **not** exist. Run again with `VIDRIO_PANE_ID` unset: no new file.

- [ ] **Step 2: Run** `swift test --filter AgentHooksTests` — expect FAIL.
- [ ] **Step 3: Implement.** Append `("SubagentStart", "subagent-start")`, `("SubagentStop", "subagent-stop")` to `events`. In the script, after `input=$(cat)` and before the state write:

```sh
case "$1" in subagent-start|subagent-stop)
  sub="$HOME/.config/vidrio/agent-state/subagents"
  mkdir -p "$sub"
  name="$VIDRIO_PANE_ID.$(date +%s).$$.${1#subagent-}"
  printf '%s' "$input" > "$sub/.$name" && mv "$sub/.$name" "$sub/$name"
  exit 0 ;;
esac
```

The `$$` makes names unique per hook run. Existing installs now report `isInstalled == false`, so the Settings toggle shows off and reinstalling adds the events. No migration code needed.
- [ ] **Step 4: Run** `swift test --filter AgentHooksTests` — PASS.
- [ ] **Step 5: Commit** `git commit -m "Report subagent start and stop from the agent hook"`

---

### Task 3: Subagent event parsing and bookkeeping

**Files:**
- Create: `Sources/Vidrio/Panes/SubagentEvent.swift`
- Test: `Tests/VidrioTests/SubagentTests.swift`

**Interfaces:**
- Produces:
  - `struct SubagentEvent: Equatable { enum Kind { case start, stop }; let kind: Kind; let parentPaneID: String; let agentID: String; let agentType: String; let transcriptPath: String }`
  - `static func SubagentEvent.parse(fileName: String, contents: Data) -> SubagentEvent?`: `parentPaneID` = file name up to the first `.`; kind from the `.start`/`.stop` suffix; `agent_id` required, `agent_type` defaults to `""`. `transcriptPath` = non-empty `agent_transcript_path` if present, else `<transcript_path minus ".jsonl">/subagents/agent-<agent_id>.jsonl`; nil if neither is available.
  - `struct SubagentTracker { mutating func start(agentID: String, parentPaneID: String) -> Bool; mutating func stop(agentID: String) -> (parentPaneID: String, wasLast: Bool)? }`. `start` returns false for an already-known agent ID, even one that has stopped. `stop` returns nil for unknown or already-stopped agents. `wasLast` is true when the parent has no running agents left.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func testParsesStartDerivingTranscript() {
    let json = #"{"session_id":"s","transcript_path":"/p/s.jsonl","agent_id":"a1","agent_type":"Explore"}"#
    #expect(SubagentEvent.parse(fileName: "pane-1.17.42.start", contents: Data(json.utf8))
        == SubagentEvent(kind: .start, parentPaneID: "pane-1", agentID: "a1", agentType: "Explore",
                         transcriptPath: "/p/s/subagents/agent-a1.jsonl"))
}
@Test func testParsesStopPreferringAgentTranscript() {
    let json = #"{"transcript_path":"/p/s.jsonl","agent_id":"a1","agent_transcript_path":"/q/agent-a1.jsonl"}"#
    #expect(SubagentEvent.parse(fileName: "pane-1.1.2.stop", contents: Data(json.utf8))?.transcriptPath == "/q/agent-a1.jsonl")
}
@Test func testRejectsBadEvents() {
    #expect(SubagentEvent.parse(fileName: "pane-1.1.2.start", contents: Data("not json".utf8)) == nil)
    #expect(SubagentEvent.parse(fileName: "pane-1.1.2.start", contents: Data(#"{"transcript_path":"/p/s.jsonl"}"#.utf8)) == nil)
    #expect(SubagentEvent.parse(fileName: "pane-1.1.2.other", contents: Data(#"{"agent_id":"a"}"#.utf8)) == nil)
}
@Test func testTracker() {
    var t = SubagentTracker()
    #expect(t.start(agentID: "a", parentPaneID: "p"))
    #expect(!t.start(agentID: "a", parentPaneID: "p"))          // duplicate
    #expect(t.start(agentID: "b", parentPaneID: "p"))
    #expect(t.stop(agentID: "a")! == ("p", false))
    #expect(t.stop(agentID: "a") == nil)                         // already stopped
    #expect(t.stop(agentID: "b")! == ("p", true))
    #expect(t.stop(agentID: "zzz") == nil)
    #expect(!t.start(agentID: "a", parentPaneID: "p"))          // stopped id never reopens
}
```

(Compare tuples field by field if `==` on optional tuples does not compile.)
- [ ] **Step 2: Run** `swift test --filter SubagentTests` — FAIL (no such types).
- [ ] **Step 3: Implement** with `JSONSerialization`. Use one `[String: String]` map from agent ID to parent plus a `Set` of stopped IDs.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "Parse subagent hook events and track running subagents"`

---

### Task 4: Transcript renderer

**Files:**
- Create: `Sources/Vidrio/Panes/TranscriptRenderer.swift`
- Test: `Tests/VidrioTests/SubagentTests.swift`

**Interfaces:**
- Produces: `enum TranscriptRenderer { static func render(_ line: String) -> [String] }`. Takes one JSONL line and returns zero or more output lines with ANSI SGR codes and no trailing newline.

Rendering rules (entry `type` / `message.content`):
- `user` + string content (the task prompt): dim `› ` + first 3 lines, each truncated to 200 chars, `…` if cut.
- `assistant` block `text`: the text as is (bright/default color), prefixed `● ` on its first line.
- `assistant` block `tool_use`: green `● ` + bold `name` + `(` + main argument + `)`. Main argument = first present string among `input` keys `command`, `file_path`, `pattern`, `url`, `query`, `description`, `prompt`, else first string value, else empty. First line only, truncated to 100 chars with `…`.
- `user` block `tool_result`: dim `  ⎿ ` + first line of the result text (string content, or the first `text` block's text), truncated to 100. If `is_error == true`: red, prefixed `  ⎿ ✗ `.
- `thinking` blocks, any other `type` (`attachment`, `api-request`, `api-request-blob`, `api-request-shape`, …), malformed JSON: `[]`.

- [ ] **Step 1: Write the failing tests.** Strip ANSI in the assertions with a helper `plain(_:)` (regex `\u{1B}\[[0-9;]*m` → ""):

```swift
@Test func testRendersToolUse() {
    let l = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"ls -la\nmore"}}]}}"#
    #expect(TranscriptRenderer.render(l).map(plain) == ["● Bash(ls -la)"])
}
@Test func testRendersTextAndSkipsThinking() {
    let l = #"{"type":"assistant","message":{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"Now the lab."}]}}"#
    #expect(TranscriptRenderer.render(l).map(plain) == ["● Now the lab."])
}
@Test func testRendersErrorResult() {
    let l = #"{"type":"user","message":{"content":[{"type":"tool_result","content":"boom\nstack","is_error":true}]}}"#
    let out = TranscriptRenderer.render(l)
    #expect(out.map(plain) == ["  ⎿ ✗ boom"])
    #expect(out[0].contains("\u{1B}[31m"))
}
@Test func testSkipsUnknownAndMalformed() {
    #expect(TranscriptRenderer.render(#"{"type":"api-request","params":{}}"#).isEmpty)
    #expect(TranscriptRenderer.render(#"{"type":"future-thing"}"#).isEmpty)
    #expect(TranscriptRenderer.render("{not json").isEmpty)
    #expect(TranscriptRenderer.render("").isEmpty)
}
@Test func testTruncatesPrompt() {
    let prompt = String(repeating: "x", count: 300) + "\nb\nc\nd"
    let l = #"{"type":"user","message":{"content":"\#(prompt)"}}"#
    let out = TranscriptRenderer.render(l).map(plain)
    #expect(out.count == 3)
    #expect(out[0] == "› " + String(repeating: "x", count: 200) + "…")
}
```

- [ ] **Step 2: Run** `swift test --filter SubagentTests` — FAIL.
- [ ] **Step 3: Implement** with `JSONSerialization`.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `git commit -m "Render subagent transcript lines for the terminal"`

---

### Task 5: Viewer mode (`Vidrio --agent-view`)

**Files:**
- Create: `Sources/Vidrio/Panes/SubagentViewer.swift`
- Modify: `Sources/Vidrio/main.swift`
- Test: `Tests/VidrioTests/SubagentTests.swift`

**Interfaces:**
- Consumes: `TranscriptRenderer.render(_:)`.
- Produces:
  - `struct TranscriptTail { init(path: String); mutating func readNewLines() -> [String] }`. Returns only complete lines (ending in `\n`) appended since the last call and keeps a trailing partial line buffered. A missing file returns `[]` and is retried on the next call.
  - `enum SubagentViewer { static let flag = "--agent-view"; static func run(transcriptPath: String) -> Never }`
  - `main.swift`: if `CommandLine.arguments.count >= 3 && CommandLine.arguments[1] == SubagentViewer.flag`, call `SubagentViewer.run(transcriptPath: CommandLine.arguments[2])` before anything touches `NSApplication`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func testTailBuffersPartialLines() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
    var tail = TranscriptTail(path: url.path)
    #expect(tail.readNewLines().isEmpty)                    // missing file
    try Data("one\ntw".utf8).write(to: url)
    #expect(tail.readNewLines() == ["one"])
    let h = try FileHandle(forWritingTo: url); h.seekToEndOfFile(); h.write(Data("o\nthree\n".utf8)); try h.close()
    #expect(tail.readNewLines() == ["two", "three"])
    #expect(tail.readNewLines().isEmpty)
}
```

- [ ] **Step 2: Run** `swift test --filter testTailBuffersPartialLines` — FAIL.
- [ ] **Step 3: Implement `TranscriptTail`.** Keep a byte offset and a `Data` buffer, and split on `0x0A`.
- [ ] **Step 4: Implement `SubagentViewer.run`.** Loop every 0.25 s:
  - Print rendered new lines.
  - Read `<transcript minus .jsonl>.meta.json`. Once `description` is present and not yet sent, set the pane title with OSC 2 (`ESC]2;<description>BEL`).
  - When meta `finished == true` and all lines are drained, print a blank line, then dim `✓ finished`, then `ESC]7771;done BEL` once. Stop reading but stay alive (`while true { sleep(3600) }`) so the pane stays open.
  - At startup, emit `ESC]7771;working BEL`.
  - Use `FileHandle.standardOutput` with immediate writes, because stdout is not line-buffered to a PTY.
- [ ] **Step 5: Run** `swift test` — PASS.
- [ ] **Step 6: Manual check.** `swift run Vidrio --agent-view "$(find ~/.claude/projects -path '*subagents*' -name 'agent-*.jsonl' | head -1)"` prints a readable transcript, then `✓ finished`, and does not exit (Ctrl-C to quit). It must not open any window.
- [ ] **Step 7: Commit** `git commit -m "Add --agent-view mode that follows a subagent transcript"`

---

### Task 6: Open subagent panes and notify

**Files:**
- Create: `Sources/Vidrio/Panes/SubagentPanes.swift`
- Modify: `Sources/Vidrio/TerminalViewController.swift` (launch `command`, ~lines 119-122 and 220-240)
- Modify: `Sources/Vidrio/Grid/GridViewController.swift` (`addPane`, ~line 155)
- Modify: `Sources/Vidrio/AppDelegate.swift` (`handleConfigChange` ~line 79; launch cleanup ~line 45 already removes `stateDirectory`, which includes `subagents/`)

**Interfaces:**
- Consumes: `SubagentEvent`, `SubagentTracker`, `SubagentViewer.flag`, `AgentHooks.subagentDirectory`, `TerminalSettings.subagentPaneExclusions`, `AttentionCenter.shared.pane(withID:)`, `.apply(_:to:)`, `.notify(_:message:)`.
- Produces:
  - `TerminalViewController.command: ScriptLaunch?`. When set, `viewDidLayout` starts `command.executable` with `command.args` (environment `shellEnvironment`) instead of the shell. Unlike `scriptPath`, it gets no failure notice. Exit goes through `onProcessExit` like a shell.
  - `GridViewController.addPane(command: ScriptLaunch, takeFocus: Bool) -> TerminalViewController` (internal). Same path as the private `addPane()`, which gains the parameters with defaults `command: nil, takeFocus: true`. With `takeFocus == false`, `focusedIndex` stays as it was.
  - `@MainActor final class SubagentPanes { static let shared; func applyEventFiles() }`.

- [ ] **Step 1: `command` launch.** Add the property and the branch in `viewDidLayout` before `scriptPath`. `busyProcessName` needs no change: with `command`, the foreground process is the viewer itself (`== shellPid`), so closing an idle viewer asks no confirmation.
- [ ] **Step 2: `addPane(command:takeFocus:)`** in `GridViewController`. Set `controller.command` before `attach`. Keep focus when asked: no `focusedIndex` change and no first-responder change.
- [ ] **Step 3: `SubagentPanes.applyEventFiles()`.**
  - List `AgentHooks.subagentDirectory` and ignore names starting with `.`.
  - Parse every file with `SubagentEvent.parse` and delete it, parsed or not.
  - Apply all `.start` events before all `.stop` events (Review Focus 1).
  - Start:
    - skip if `agentType` is in `SettingsStore.shared.current.subagentPaneExclusions`;
    - skip if `tracker.start` returns false;
    - skip if the parent pane is not found or its `view.window?.contentViewController` is not a `GridViewController`;
    - otherwise call `grid.addPane(command: ScriptLaunch(executable: Bundle.main.executablePath!, args: [SubagentViewer.flag, event.transcriptPath]), takeFocus: false)`, remember `agentID → weak pane`, and `AttentionCenter.shared.apply(AgentStateReport(state: .working), to: pane)`.
  - Stop: `tracker.stop`. If the agent's pane is alive, `apply(.done)` to it; it notifies "Finished" through existing rules. If `wasLast`, the parent pane is alive and `parent.agentState != .working`, call `AttentionCenter.shared.notify(parent, message: TerminalMessage(title: parent.displayTitle, body: "All subagents finished"))`.
  - Excluded types never reach the tracker, so they don't count toward "all finished".
- [ ] **Step 4: Wire it.** In `AppDelegate.handleConfigChange`, call `SubagentPanes.shared.applyEventFiles()` when any path has `AgentHooks.subagentDirectory.path` as a prefix. Scan the directory instead of trusting the paths: FSEvents batches and may report deleted files.
- [ ] **Step 5: Build and test.** `swift build && swift test` — all pass.
- [ ] **Step 6: Manual end-to-end check** with the app built by `make` (or `swift run Vidrio`). In Settings, turn "Show Claude Code status on panes" off and on to reinstall the hooks. In a pane, run `claude` and ask: "Use two Explore subagents in parallel to list the Swift files in Sources/Vidrio/Grid and Sources/Vidrio/Panes."
  - Expect two new panes that look like the others, titled with each subagent's description, each showing tool calls live.
  - Focus stays on the Claude pane.
  - Each pane ends with `✓ finished` and a green dot, and stays open.
  - With vidrio in the background you get one "Finished" notification per subagent.
  - Ask Claude to fetch a web page: no pane opens for `web-fetch`.
  - Closing a finished subagent pane asks no confirmation.
- [ ] **Step 7: Commit** `git commit -m "Open a pane for each subagent and notify when they finish"`
