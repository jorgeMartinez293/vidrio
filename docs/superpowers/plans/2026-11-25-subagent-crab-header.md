# Subagent Crab Header Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give every subagent pane a fixed, native header box with an animated pixel-art crab, its name and work word, the running tool, counters, time, tokens and the last prompt, adapting to any pane size.

**Architecture:** The `--agent-view` process reduces transcript lines into a `SubagentStatus` and sends it to the app as `OSC 7772;<base64 JSON>`. Subagent panes (marked with a crab number by `SubagentPanes`) host a `SubagentHeaderView` above the terminal; the terminal's top is pinned to the header's bottom, so scrollback and find stay intact.

**Tech Stack:** Swift 6.1, AppKit, vendored SwiftTerm, Swift Testing (`swift test`).

**Spec:** `docs/superpowers/specs/2026-11-25-subagent-crab-header-design.md`

## Global Constraints

- No emoji in header or log. `●` and `⎿` stay.
- No AI call or token use for any header field.
- Crab names by number: 1 Alfred, 2 Igor, 3 Jarvis, 4 Layton, 5 Watson, 6 Little John, 7 Passepartout, 8 Patrick, 9 Passepartout, 10 Smithers, 11 Dobby, 12 Baymax.
- Sprites: 16x10 px, `.` transparent, data copied verbatim from the spec appendix.
- OSC code 7772, payload base64 of UTF-8 JSON. Only panes with a crab number react to it.
- All code, comments and commits in English. Tests with Swift Testing, file style of `Tests/VidrioTests/SubagentTests.swift`.

## Review Focus

- Prompt that is huge, multi-line or holds escape/control characters: header shows at most 3 wrapped lines, sanitized. Test in Task 1 (`testSanitizesAndKeepsLastPrompt`).
- Pane narrower than sprite + 16 chars, or very short: no crash, no negative frames, sprite hidden / lines dropped in spec order. Tests in Task 5 (`HeaderLayout` cases with width 0 and height 0).
- Malformed or unknown transcript lines: ignored, status unchanged. Test in Task 1 (`testIgnoresUnknownLines`).
- Parallel tool calls (several `tool_use` before their results): `toolRunning` reflects only the last call. Test in Task 1 (`testRunningFollowsLastCall`).
- Font zoom (Cmd +/-) and settings changes: header font and colors follow the terminal. Checked manually in Task 6 step list.

---

### Task 1: SubagentStatus reducer and OSC payload

**Files:**
- Create: `Sources/Vidrio/Panes/SubagentStatus.swift`
- Modify: `Sources/Vidrio/Panes/TranscriptRenderer.swift` (extract tool-call formatting)
- Test: `Tests/VidrioTests/SubagentStatusTests.swift`

**Interfaces:**
- Produces:
  - `struct SubagentStatus: Codable, Equatable { var prompt: String; var tool: String; var toolRunning: Bool; var tools: Int; var errors: Int; var tokens: Int; var startedAt: Date?; var finishedAt: Date?; var work: String }` (all defaulted to empty/0/false/nil).
  - `mutating func apply(line: String)` — reduces one transcript JSONL line.
  - `mutating func apply(meta: [String: Any])` — sets `work` (first word of `description`, letters only, capitalized; else `agentType`; else ""), and `finishedAt` = last seen line timestamp when `finished == true`.
  - `func oscPayload() -> String` (base64 JSON) and `static func parse(oscPayload: String) -> SubagentStatus?`.
  - `TranscriptRenderer.toolCall(name: String, input: [String: Any]) -> String` — plain `Name(argument)`, same argument keys and 100-char truncation as today; `render` uses it (adding ANSI around it).

- [ ] **Step 1: Write failing tests** in `SubagentStatusTests`:
  - `testTracksPromptToolAndCounters`: lines user prompt `"Find X"`, assistant `tool_use` id `t1` name `Grep` input `{"pattern":"Auth"}`, user `tool_result` `t1` with `is_error: true` ⇒ `prompt == "Find X"`, `tool == "Grep(Auth)"`, `toolRunning == false`, `tools == 1`, `errors == 1`.
  - `testRunningFollowsLastCall`: `tool_use` t1, `tool_use` t2, result t1 ⇒ `tool` is t2's call, `toolRunning == true`; then result t2 ⇒ `false`.
  - `testTokensAreLastContext`: two assistant lines with usage `{input 2, cache_creation 10, cache_read 20, output 5}` then `{input 1, cache_creation 0, cache_read 40, output 9}` ⇒ `tokens == 41`.
  - `testTimestamps`: first line `timestamp "2026-11-25T14:44:10.811Z"` ⇒ `startedAt` equals that date; `apply(meta: ["finished": true])` after a line at `…:45:00.000Z` ⇒ `finishedAt` equals that.
  - `testWorkWord`: `["description": "audit installed apps"]` ⇒ `"Audit"`; `["description": "", "agentType": "Explore"]` ⇒ `"Explore"`; `["description": "\"Fix: bug"]` ⇒ `"Fix"`.
  - `testSanitizesAndKeepsLastPrompt`: prompt containing `"\u{1B}]2;x\u{07}"`, then a second string prompt `"Next"` ⇒ `prompt == "Next"`; first prompt alone has no control characters.
  - `testIgnoresUnknownLines`: `"not json"`, `{"type":"attachment"}` ⇒ status `== SubagentStatus()`.
  - `testOSCRoundTrip`: status with prompt `"a;b\n\"c\""` ⇒ `parse(oscPayload: s.oscPayload()) == s`; `parse(oscPayload: "%%%") == nil`.

- [ ] **Step 2: Run** `swift test --filter SubagentStatusTests` — expect compile failure (type missing).
- [ ] **Step 3: Implement** `SubagentStatus` and `TranscriptRenderer.toolCall`. Dates: `ISO8601DateFormatter` with `.withFractionalSeconds`. Text through `TranscriptRenderer.sanitized`. JSON via `JSONEncoder` with `.secondsSince1970` dates.
- [ ] **Step 4: Run** `swift test` — all pass (existing renderer tests too).
- [ ] **Step 5: Commit** `Add SubagentStatus reducer for the subagent header`.

### Task 2: Viewer sends status, log tweaks

**Files:**
- Modify: `Sources/Vidrio/Panes/SubagentViewer.swift`, `Sources/Vidrio/Panes/TranscriptRenderer.swift`
- Test: `Tests/VidrioTests/SubagentTests.swift` (renderer cases)

**Interfaces:**
- Consumes: `SubagentStatus.apply(line:)`, `apply(meta:)`, `oscPayload()`.
- Produces: viewer writes `"\u{1B}]7772;\(payload)\u{07}"` whenever the status differs from the last one sent.

- [ ] **Step 1: Failing tests:** `TranscriptRenderer.render` of a string user prompt returns `[]`; an error `tool_result` line contains `"error"` and not `"✗"`.
- [ ] **Step 2: Run** `swift test --filter TranscriptRenderer` — fail.
- [ ] **Step 3: Implement:** renderer drops string prompts and replaces `✗ ` with `error: `; viewer keeps a `SubagentStatus`, applies every raw line before rendering, applies meta each loop, emits OSC 7772 on change; the finished line becomes dim `finished` (no `✓`), still followed by `OSC 7771;done`.
- [ ] **Step 4: Run** `swift test` — pass.
- [ ] **Step 5: Commit** `Send subagent status to the pane over OSC 7772`.

### Task 3: Crab sprites

**Files:**
- Create: `Sources/Vidrio/Panes/CrabSprites.swift`
- Test: `Tests/VidrioTests/CrabSpriteTests.swift`

**Interfaces:**
- Produces:
  - `struct CrabSprite { let number: Int; let name: String; let palette: [Character: UInt32] /* 0xRRGGBB */; let frames: [[String]]; let sequence: [Int] }`
  - `enum CrabSprites { static let all: [CrabSprite]; static func crab(_ number: Int) -> CrabSprite /* 1...12, wraps */ }`
  - `extension CrabSprite { func image(frame: Int) -> CGImage }` — 16x10 px, transparent `.`, cached per (number, frame).

- [ ] **Step 1: Failing tests:** `all.count == 12`; names in Global Constraints order; every frame 10 rows of 16 chars; every non-`.` char is in the palette; every `sequence` index is a valid frame; `image(frame: 0).width == 16 && height == 10`; `crab(13).number == 1`.
- [ ] **Step 2: Run** `swift test --filter CrabSpriteTests` — fail.
- [ ] **Step 3: Implement** with appendix data (frame A and B per crab). Builder's call: add a blink frame and 4–8 step sequences where it helps (e.g. `[0,1,0,1,0,1,0,0]`); frame 0 is the resting frame.
- [ ] **Step 4: Run** `swift test` — pass.
- [ ] **Step 5: Commit** `Add the twelve crab sprites`.

### Task 4: Round-robin crab assignment

**Files:**
- Modify: `Sources/Vidrio/Panes/SubagentEvent.swift` (`SubagentTracker`), `Sources/Vidrio/Panes/SubagentPanes.swift`
- Test: `Tests/VidrioTests/SubagentTests.swift`

**Interfaces:**
- Produces: `SubagentTracker.start(agentID:parentPaneID:) -> Int?` — nil for an already seen agent, else crab number `(n mod 12) + 1` where n counts this parent's previous starts (finished ones included, `forget` does not reset).

- [ ] **Step 1: Failing test** `testCrabRoundRobin`: 13 starts on parent `p` give `1…12, 1`; first start on parent `q` gives `1`; a repeated agent id gives `nil`. Update `testTracker` for the `Int?` return.
- [ ] **Step 2: Run** `swift test --filter SubagentEventTests` — fail.
- [ ] **Step 3: Implement**; `SubagentPanes.start` binds the number and passes it to the pane (Task 6 property `subagentCrab`; until Task 6 lands, just bind it).
- [ ] **Step 4: Run** `swift test` — pass.
- [ ] **Step 5: Commit** `Assign crabs round-robin per parent pane`.

### Task 5: Header layout and view

**Files:**
- Create: `Sources/Vidrio/Panes/SubagentHeaderView.swift`
- Test: `Tests/VidrioTests/SubagentHeaderLayoutTests.swift`

**Interfaces:**
- Consumes: `SubagentStatus`, `CrabSprite`.
- Produces:
  - `struct HeaderLayout: Equatable { var showSprite: Bool; var spriteScale: Int; var rightLines: Int /* 2...4 text lines: name, tool, counters, time (divider not counted) */; var promptLines: Int /* 0...3 */ }`
  - `static func HeaderLayout.compute(paneWidth: CGFloat, paneHeight: CGFloat, charWidth: CGFloat, lineHeight: CGFloat, promptWrappedLines: Int) -> HeaderLayout`
  - `final class SubagentHeaderView: NSView` with `init(crab: CrabSprite)`, `var status: SubagentStatus`, `var fallbackWork: String`, `func apply(font: NSFont, text: NSColor, secondary: NSColor)`, intrinsic height from layout; animation timer active only while `window?.occlusionState.contains(.visible) == true` and `status.finishedAt == nil`; elapsed time ticks every 1 s.

- [ ] **Step 1: Failing tests** (`charWidth 8`, `lineHeight 16`):
  - wide/tall pane (800x600, prompt 2 lines) ⇒ `showSprite`, `rightLines 4`, `promptLines 2`, `spriteScale == 8` (5 lines × 16 pt / 10 px).
  - width below sprite + 16 chars (e.g. 200) ⇒ `showSprite == false`.
  - prompt 7 wrapped lines ⇒ `promptLines 3`.
  - short pane (height 160) ⇒ `promptLines 1`; height 100 ⇒ `rightLines` reduced to 2 and header height ≤ half the pane.
  - width 0 and height 0 ⇒ no crash, `spriteScale >= 1`.
- [ ] **Step 2: Run** `swift test --filter SubagentHeaderLayoutTests` — fail.
- [ ] **Step 3: Implement** `HeaderLayout.compute` per spec "Adapting to size", then the view: rounded box stroked in secondary color; sprite drawn with `interpolationQuality = .none`; right column labels truncating tail (`name · work` bold, divider, tool dimmed when `!toolRunning`, `finished` when finished, `n tools · m errors` with errors red when > 0, `m:ss · 24.1k tokens`); full-width divider; `> prompt` wrapping. Tokens format: `< 1000` plain, else one decimal + `k`.
- [ ] **Step 4: Run** `swift test` — pass.
- [ ] **Step 5: Commit** `Add the subagent header view`.

### Task 6: Wire the header into subagent panes

**Files:**
- Modify: `Sources/Vidrio/TerminalViewController.swift` (OSC registration ~line 362, constraints ~line 831, font zoom ~line 690, `updateChrome`), `Sources/Vidrio/Panes/SubagentPanes.swift`

**Interfaces:**
- Consumes: Tasks 1, 3, 4, 5.
- Produces: `TerminalViewController.subagentCrab: Int?` — setting it (before or after the view loads) installs a `SubagentHeaderView` and moves the terminal's top below it.

- [ ] **Step 1: Implement:** header added at the current terminal top (respecting `topInset`/`sideInset`); `terminalTopConstraint` re-pinned to header bottom; OSC 7772 handler via existing `onText`, ignored when `subagentCrab == nil`; header `apply(font:…)` wherever the terminal font or colors change (zoom, settings), with `secondaryTextColor ?? textColor`; `fallbackWork` from the pane title passed at launch (`event.agentType`).
- [ ] **Step 2: Run** `make build && swift test` — pass.
- [ ] **Step 3: Manual check** (launch app, run a Claude session with 2+ subagents): each pane shows its box with a different crab; tool line, counters, time and tokens update; resize the window and rebalance the grid — box follows width, sprite hides when narrow, prompt shrinks when short; Cmd +/- changes header font; scroll back through a long log works; finished pane stops animating and shows `finished`; a normal pane printing `\e]7772;…\a` gets no header.
- [ ] **Step 4: Commit** `Show the crab header in subagent panes`.
