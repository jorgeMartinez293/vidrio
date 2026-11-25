# Subagent panes — design

## Intent

When Claude Code, running in a vidrio pane, launches subagents (the `Agent` tool), the user
wants to *watch them work*: each subagent gets its own pane next to the parent, showing its
activity live. Subagents run inside the parent `claude` process, so there is no terminal to
attach to; the pane renders the subagent's transcript as it is written.

The user also wants attention signals for subagents: per-subagent state, and a notification
when every subagent of a parent pane has finished.

## Goals

- One pane per subagent that does real work, opened automatically in the same window as the
  pane whose Claude launched it. No cap on how many open at once.
- "Plumbing" agent types are excluded: a list of `agent_type` values, editable in Settings,
  defaulting to `["web-fetch"]`. Excluded subagents get no pane and no notifications.
- The new pane is added the way any new pane is (normal balanced grid placement, no special
  "next to the parent" rule). It does not take focus (our call: the user may be typing).
- The pane looks exactly like any other vidrio pane: same cell, chrome, backdrop blur,
  status view and status dot. Only its content differs: a live, read-only rendering of the
  subagent transcript in Claude Code's visual style (tool calls, text, results).
- The pane stays open after the subagent finishes, showing that it finished, until the user
  closes it. No auto-close.
- Status dot of the subagent pane follows its state: `working` while it runs, `done` when it
  stops.
- Every subagent pane notifies like any agent pane does today: `done` posts "Finished",
  `error` posts "Stopped with an error" (existing `AttentionCenter.apply` behavior; user
  decision: all of them notify, no muting).
- When the last running subagent of a parent pane stops, and the parent pane's own agent
  state is not `working` at that moment, notify on the parent pane ("All subagents
  finished"). If the parent is still working (the usual case for foreground subagents), skip
  it: the parent's own "Finished" will follow.

## Non-goals

- Typing into a subagent. Claude Code offers no way to do it.
- Agent teams / a `tmux` shim (separate experiment, later).
- A tray or summary of subagents (proposal 3), sending them to another workspace or window
  (proposal 5).
- Subagents of Claude sessions not running inside a vidrio pane.

## Anti-goals

- Breaking or slowing the parent Claude session. Hooks must stay fast and never fail loudly.
- A pane that looks or behaves like a second-class citizen (different chrome, no blur, no
  find, no scrollback).
- Touching the user's `~/.claude/settings.json` beyond the existing install/uninstall flow.

## Constraints and facts (verified in Claude Code 2.1.332)

- `SubagentStart` hook input: the common fields (`session_id`, `transcript_path`, `cwd`, …)
  plus `agent_id` and `agent_type`.
- `SubagentStop` hook input: common fields plus `agent_id`, `agent_type`,
  `agent_transcript_path`, `last_assistant_message`.
- Subagent transcript: `<transcript_path without .jsonl>/subagents/agent-<agent_id>.jsonl`,
  next to `agent-<agent_id>.meta.json` (`agentType`, `description`, `finished`, …).
  The JSONL format is undocumented; the renderer must skip anything it does not understand.
- Hooks inside a subagent (PreToolUse etc.) run with the parent's environment, so
  `VIDRIO_PANE_ID` is the parent pane. The existing state hooks keep reporting on the parent;
  that is unchanged.
- Nested subagents (`spawnDepth > 1`) also fire `SubagentStart` with the same
  `VIDRIO_PANE_ID`; they get panes too, next to the same parent pane.
- A pane launched with a command (`scriptPath`, `ScriptLaunch`) closes itself when the
  process exits successfully, so the viewer process must keep running after the subagent
  finishes.

## Approaches considered

1. **Hooks `SubagentStart`/`SubagentStop` + viewer executable** (chosen). The existing
   `vidrio-agent-state` hook pipeline reports subagent start/stop for the pane; vidrio opens a
   pane running a viewer that tails the JSONL. Exact parent attribution, immediate, reuses
   the hooks install in Settings and the standard pane. Cost: users reinstall hooks once.
2. Watching `~/.claude/projects/**/subagents/` on disk. No hook dependency, but attribution
   to a pane is guesswork and it sees sessions outside vidrio. Rejected: fragile.
3. Native `NSTextView` pane type for richer rendering. Rejected: `GridViewController` only
   knows terminal panes; a second pane type is much more code and would not look like other
   panes, which the user explicitly wants.

## Design

### Hook side (`AgentHooks`)

- Add `SubagentStart` and `SubagentStop` to the installed events. Their entries call the same
  script with a new argument (`subagent-start`, `subagent-stop`).
- For these arguments, the script writes the raw hook JSON (stdin) to a per-event file,
  e.g. `~/.config/vidrio/agent-state/subagents/<pane-id>.<agent_id>.<start|stop>`, atomically
  (temp file + `mv`, as today). It never writes the parent's state file for these events. No
  JSON parsing in shell; Swift parses the file.
- `isInstalled` then reports false for old installs, so Settings offers reinstall as it
  already does.

### App side

- `AppDelegate.handleConfigChange` already receives changed paths under `~/.config`; route
  the subagent event files to a new small coordinator (or `AttentionCenter`, builder's call).
- On a start event: parse `transcript_path` and `agent_id`, derive the subagent JSONL path,
  find the parent pane by id (`AttentionCenter.pane(withID:)`), skip excluded `agent_type`s,
  and ask that pane's `GridViewController` to add a pane (normal placement, focus unchanged)
  running the viewer for that JSONL.
  Duplicate start events for the same `agent_id` are ignored.
- The subagent pane's title is the subagent `description` (from `meta.json` once it exists,
  else `agent_type`).
- Its status dot is `working` from start, `done` on the stop event.
- Each parent tracks its running subagents; when the set becomes empty after a stop and the
  parent is not `working`, post "All subagents finished" on the parent through
  `AttentionCenter.notify`.
- The state change on the stop event and the viewer's OSC 7771 `done` may both arrive;
  `AttentionCenter.apply` already ignores a repeated state, so only one notification fires.
- Event files are deleted after being applied. Stale ones are cleared at launch, like the
  state directory today.
- If the parent pane is gone, start events are dropped.

### Viewer

- Runs inside a normal pane, via the existing command launch path.
- Tails the JSONL: reads what exists, then follows appends (polling or `DispatchSource`).
- Renders, in Claude Code style with ANSI colors: the initial prompt (truncated), assistant
  text, tool calls as `● Tool(main argument)`, a short tool result summary (first lines,
  error results in red). Unknown entries are skipped.
- When the transcript is finished (the stop event, or `meta.json` `finished: true`), prints
  a final `✓ finished` line and keeps running, idle, until the pane is closed.
- Also sets the pane's status through the existing OSC 7771 (`working` / `done`), so the
  dot is right even if the viewer is the only thing that sees the end.

## Left to the builder

- Launching the viewer with arguments: today the command launch path takes only a file
  path; extend it as needed.
- A parent pane closed while subagents run, windows in a hidden workspace or the quick
  terminal: pick sensible behavior (e.g. still open the pane in that grid; drop if the
  parent is gone).
- Where the viewer lives: a subcommand of the main `Vidrio` binary (no new target, no
  Makefile change) or a separate executable target bundled by the Makefile. Proposal: the
  subcommand.
- Exact rendering details and colors, within "looks like Claude Code".
- Polling vs. file system events for tailing.
- Detecting a failed subagent (red/`error` state): `SubagentStop` carries no error flag. If
  the transcript shows an unambiguous failure, use `error`; otherwise `done`.
- Tests: hook settings merge with the new events, event file parsing, transcript path
  derivation, renderer on sample JSONL lines (including unknown ones), the "all finished"
  bookkeeping.
