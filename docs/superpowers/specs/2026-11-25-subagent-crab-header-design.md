# Subagent pane header ("crabs") — design

## Intent

Subagent panes (see `2026-11-25-subagent-panes-design.md`) work, but they are plain: the
subagent's prompt, its tool calls and their results scroll by as text. The user wants them
to be more visual and easier to read at a glance: each subagent gets its own animated
pixel-art crab character and a fixed header that says who it is, roughly what it is doing,
and how far along it is, while the log keeps scrolling below.

## Goals

- A fixed header at the top of every subagent pane, above the transcript log. Layout,
  top to bottom, inside one rounded box:
  - Left: the crab sprite. Right column, next to it:
    - `{name} · {work}`
    - a horizontal divider (right column only)
    - the tool call running now, as the log writes it (`Grep(AuthMiddleware)`)
    - `{n} tools · {m} errors`
    - `{m:ss} · {24.1k} tokens`
  - A full-width horizontal divider.
  - The last prompt the subagent received, in the normal text color, prefixed with `> `
    like Claude Code's own prompt.
  - The box closes. The terminal (log) starts right below it.
- 12 crab characters, numbered so names can be reassigned by number later:
  1 Alfred, 2 Igor, 3 Jarvis, 4 Layton, 5 Watson, 6 Little John, 7 Passepartout, 8 Patrick,
  9 Passepartout, 10 Smithers, 11 Dobby, 12 Baymax. Sprite data is in the appendix.
- Each crab has a small idle animation (breathing, claws up and down, blinking). It does
  not change with the tool being used (user decision: no per-tool animations).
- The box adapts to the pane at all times: the pane's size is unknown upfront and changes
  (grid rebalancing, window resize, font zoom). The box always spans the pane's width.
- Everything the header shows is derived from the transcript and its `.meta.json`. No AI
  call, no extra tokens (user decision: if a field needed AI, drop the field).

## Non-goals

- Per-tool animations or state-specific sprites (working, error, done). The crab keeps its idle
  animation after the subagent finishes (user decision).
- Emoji anywhere in the header or the log (user decision). `●` and `⎿`, which are
  Claude Code's own text glyphs, stay.
- Choosing or renaming crabs from Settings. Names live in code, by number.
- Light-theme-specific sprite palettes.

## Anti-goals

- Losing the log's scrollback or find. This rules out drawing the header inside the
  terminal with a scroll region (see Approaches).
- Header updates that slow the pane or the app: no work per animation frame beyond
  drawing a cached image.
- A header on panes that are not subagent panes, even if a program prints the header's
  escape sequence.

## Constraints and facts

- SwiftTerm (vendored) only moves lines into scrollback when the scroll region starts at
  row 0 (`Vendor/SwiftTerm/Sources/SwiftTerm/Terminal.swift`, `scrollTop == 0` branch).
- The viewer (`Vidrio --agent-view`, `SubagentViewer`) already tails the transcript and
  reads `.meta.json` (`description`, `agentType`, `finished`). It already talks to the
  app through OSC 7771 (pane state) and OSC 2 (title).
- `.meta.json` `description` is the short title the parent wrote for the `Agent` call
  (e.g. "Audit installed applications usage"). Its first word is usually a verb.
- Assistant transcript lines carry `message.usage` (`input_tokens`,
  `cache_creation_input_tokens`, `cache_read_input_tokens`, `output_tokens`). Every line
  carries an ISO-8601 `timestamp`.
- The first transcript line is the user prompt (`type: "user"`, `message.content` as a
  string). Tool results are also `type: "user"` but with block arrays.
- `TerminalViewController` lays the terminal view out with four constraints
  (`terminalTopConstraint` etc.); the top one can be moved down to make room.

## Approaches considered

1. **Native header view above the terminal** (chosen by the user). An AppKit view in the
   subagent pane draws the box; the terminal below only shows the log. The viewer sends
   the header's data to the app over a private OSC. Scrollback and find stay intact, the
   sprite is drawn pixel-exact at any font size, animation is a timer that never touches
   the terminal, and the box follows the pane width through Auto Layout. Cost: more app
   code (a view, a protocol, layout in the pane).
2. In-terminal header with a DECSTBM scroll region. All the change would stay in the
   viewer, but the log would lose its scrollback and find (fact above), and the box would
   need repainting on every animation frame and resize. Rejected.
3. Header printed once at the top of the log. Cheapest, but neither fixed nor animated.
   Rejected: does not meet the request.

## Design

### Data: viewer to app

- The viewer keeps a `SubagentStatus` value, updated from every transcript line it reads
  (a pure reducer, unit-tested):
  - `prompt`: text of the last `type: "user"` line whose content is a string.
  - `tool`: the last `tool_use`, formatted exactly as the log line (`Name(argument)`,
    same argument rules and truncation as `TranscriptRenderer`); `toolRunning` is true
    until a `tool_result` with the same `tool_use_id` arrives.
  - `tools`: number of `tool_use` blocks. `errors`: number of `tool_result` with
    `is_error: true`.
  - `tokens`: context size of the last assistant message: `input_tokens +
    cache_creation_input_tokens + cache_read_input_tokens`. (Summing across turns would
    count the same context many times.)
  - `startedAt`: `timestamp` of the first line. `finishedAt`: the newest line's
    `timestamp` once `.meta.json` says `finished`.
  - `work`: first word of `description`, letters only, capitalized; falls back to
    `agentType`, then to empty.
- Whenever the status changes, the viewer writes `ESC ] 7772 ; <base64 JSON> BEL`. Base64
  keeps quotes, semicolons and control characters out of the OSC. Text fields are run
  through `TranscriptRenderer.sanitized` before encoding.
- The log no longer prints the prompt (it is in the header). `✓ finished` becomes a dim
  `finished` line, and `✗` in error results becomes the word `error` in red.

### App: the header view

- `SubagentPanes.start` assigns the crab before the pane launches. Assignment is
  round-robin per parent pane: the n-th subagent of a parent gets crab `(n mod 12) + 1`,
  so siblings never repeat until there are more than 12. The counter lives in
  `SubagentTracker`.
- The pane (`TerminalViewController`) gets an optional crab number. Only panes with one
  create a `SubagentHeaderView` and handle OSC 7772; other panes ignore it.
- `SubagentHeaderView` is added above the terminal; the terminal's top constraint is tied
  to the header's bottom. The header's height is intrinsic (from its content), so when it
  changes the terminal shrinks or grows and SwiftTerm resizes the PTY as it already does.
- Fonts: the terminal's font (name, size, and the pane's zoom offset), so the header reads
  as part of the terminal. Name line in bold. Colors: the terminal's text color for the
  name, tool and prompt; secondary text color for dividers, box stroke and counters;
  `errors` in red when above 0. A dimmed tool line while `toolRunning` is false. When
  finished, the tool line reads `finished`.
- Before the first OSC 7772 arrives the header shows the crab, its name and the pane's
  fallback title as work; the other lines stay empty.

### Adapting to size

- Width: the box spans the pane's width minus the usual side insets. Every single-line
  text truncates at the tail with `…`. The prompt wraps up to 3 lines, then truncates.
- The sprite is drawn with nearest-neighbor scaling at an integer scale chosen so its
  height is as close as possible to the right column's 5 text lines without exceeding it.
- Narrow pane: when the right column would get fewer than ~16 characters, the sprite is
  hidden and the right column takes the full width.
- Short pane: when the header would take more than about half the pane's height, the
  prompt shrinks to 1 line; if it is still too tall, the right column drops the
  time/tokens line, then the counters line. The terminal always keeps at least a few rows.
- All of this is recomputed on layout (resize, grid rebalancing, font zoom), never cached
  by size.

### Sprites and animation

- User sprite sheet (user decision, added after the first build): Settings > Agents takes a
  PNG path. One row per crab (12 rows, crab 1 on top), one 16x10 cell per frame left to
  right; a transparent cell ends the frames, a transparent row keeps the built-in crab. The
  sheet is read when each subagent pane opens; "Export Default…" writes the built-in sheet.
- Sprite data in Swift: per crab, a palette (`Character` to sRGB) and a list of frames
  (rows of characters, `.` transparent), copied from the appendix. Each frame is rendered
  to a `CGImage` once and cached.
- A frame sequence per crab, ticking every ~0.5 s. Builder's call: sequences of 3 to 4
  steps where they help, so it does not read as a pendulum (e.g. `A B A B A B A A`), and
  extra frames (a blink) are allowed where they help.
- The animation timer runs only while the pane is visible (window visible, not occluded)
  and keeps running after `finished` (user decision). Elapsed time ticks once a second
  while working and freezes at `finishedAt`.

### Tests

- `SubagentStatus` reducer over sample transcript lines: prompt, tool and running state,
  counters, tokens, timestamps, `work` derivation and fallback.
- OSC 7772 payload encode/decode round trip, including control characters in text.
- Round-robin crab assignment per parent in `SubagentTracker`.
- Sprite data sanity: 12 crabs, every frame the same size, every character in the
  palette.

## Decided by the user

- Approach 1 (native header).
- Header layout and content as listed in Goals, prompt inside the box under a divider.
- 12 crabs with the names above, numbered; idle animation only; no emoji; no AI.

## Calls made by Claude (open to correction)

- `work` = first word of `description`, falling back to `agentType`.
- Tokens = current context size, not a sum.
- Round-robin crab assignment per parent pane.
- The prompt is removed from the log.
- Narrow/short pane degradation order.

## Left to the builder

- Exact frame sequences and timing per crab; small sprite touch-ups.
- Exact spacing, stroke width and corner radius of the box.

## Appendix: sprites (16x10 px, `.` = transparent)

### 1. Alfred

Palette: `o` #D97757, `d` #A05037, `k` #18181C, `w` #F0F0F0

```
frame A            frame B
................   .o.o........o.o.
.o.o........o.o.   .ooo........ooo.
.ooo........ooo.   ..o..........o..
..o...w..w...o..   ..o...w..w...o..
..o...o..o...o..   ...o..o..o..o...
...oooooooooo...   ...oooooooooo...
..oooookkooooo..   ..oooookkooooo..
..oooooooooooo..   ..oooooooooooo..
..d.d.d..d.d.d..   ..d.d.d..d.d.d..
.d.d.d....d.d.d.   .d.d.d....d.d.d.
```

### 2. Igor

Palette: `c` #F0E8D7, `e` #D2C3AA, `p` #EB96A5, `o` #E1CDB9, `d` #C3B49B, `w` #F0F0F0, `k` #18181C

```
frame A            frame B
.....cccccc.....   .o.oecccccceo.o.
....ecccccce....   .oooecccccceooo.
.o.oewkcckweo.o.   ..o..wkcckw..o..
.ooo.cckkcc.ooo.   ..o..cckkcc..o..
..o.pcpccpcp.o..   ...opcpccpcpo...
...cpcpccpcpc...   ...cpcpccpcpc...
..cpcpcppcpcpc..   ..cpcpcppcpcpc..
..cccccccccccc..   ..cccccccccccc..
..d.d.d..d.d.d..   ..d.d.d..d.d.d..
.d.d.d....d.d.d.   .d.d.d....d.d.d.
```

### 3. Jarvis

Palette: `o` #4FB3D9, `d` #2A6F8F, `a` #AAF0FF, `r` #F05050, `g` #5AE678, `k` #18181C

```
frame A            frame B
.......rr.......   .......gg.......
.......dd.......   .......dd.......
................   .o.o........o.o.
.o.o.oooooo.o.o.   .ooo.oooooo.ooo.
.ooo.oaaaao.ooo.   ..o..oaaaao..o..
..o.oooooooo.o..   ...oooooooooo...
...oooooooooo...   ....oooooooo....
....oooooooo....   ....oooooooo....
....d..dd..d....   ....d..dd..d....
...dd..dd..dd...   ...dd..dd..dd...
```

### 4. Layton

Palette: `o` #A5AAB2, `l` #787D87, `g` #78DCFF, `d` #50555F

```
frame A            frame B
....oo....ll....   ......lloo......
....oollooll....   o.o.oollooll.o.o
o.o.oollooll.o.o   ooo.ooggggll.ooo
ooo.ooggggll.ooo   .o..oollooll..o.
.o..oollooll..o.   ...ooolloollo...
...ooolloollo...   ....oollooll....
....oollooll....   ....oollooll....
....oollooll....   ....oollooll....
....oollooll....   ....oollooll....
......lloo......   ....oo....ll....
```

### 5. Watson

Palette: `o` #AA734B, `d` #6E462D, `k` #18181C, `w` #F0F0F0

```
frame A            frame B
................   ................
......kkkk......   ......kkkk......
.o.o.kkkkkk.o.o.   .o.o.kkkkkk.o.o.
.ooo.kkkkkk.ooo.   .ooo.kkkkkk.ooo.
..o.kkkkkkkk.o..   ..o.kkkkkkkk.o..
...oowoooowoo...   ...oodoooodoo...
..ooookkkkoooo..   ..ooo.kkkk.ooo..
..oooddddddooo..   ..oooddddddooo..
..d.d.d..d.d.d..   ..d.d.d..d.d.d..
.d.d.d....d.d.d.   .d.d.d....d.d.d.
```

### 6. Little John

Palette: `o` #E8B84A, `d` #AA7D28, `k` #18181C, `w` #F0F0F0

```
frame A            frame B
................   ................
................   ................
................   ................
o.o.oooooooo.o.o   ....oooooooo....
oooooooooooooooo   o.oooooooooooo.o
.oowkooooookwoo.   ooodkooooookdooo
.oooooooooooooo.   .oooooooooooooo.
.oooooooooooooo.   .oooooooooooooo.
..oooooooooooo..   ..oooooooooooo..
...d.d.dd.d.d...   ...d.d.dd.d.d...
```

### 7. Passepartout

Palette: `o` #8C9B69, `d` #5A6441, `k` #18181C, `w` #F0F0F0

```
frame A            frame B
................   ................
................   ....ooo.........
....ooo.........   ..oooooo........
..oooooo..wkw...   .ooooooooowkw...
.ooooooooo.w..w.   ..ooooooooow..w.
..oooooooooo.o..   ..oooooooooo.o.o
.o.ooooooooooo.o   ...ooooooooooooo
.oooooooooooooo.   .ooooooooooooo..
..d.d.d..d.d.d..   o.d.d.d..d.d.d..
.d.d.d....d.d.d.   .d.d.d....d.d.d.
```

### 8. Patrick

Palette: `o` #DC6E50, `s` #CDAA7D, `d` #8C6946, `k` #18181C, `w` #F0F0F0

```
frame A            frame B
......ssssss....   ......ssssss....
.....ssddddss...   .....ssddddss...
....ssdssssdss..   ....ssdssssdss..
....sdsddddsds..   .k..sdsddddsds..
.k..sdsdssdsds..   .o..sdsdssdsds..
.o..sdsdddsdss..   o.o.sdsdddsdss..
oo.ossdsssssss..   ooooossdsssssss.
ooooossddddss...   .oooossddddss...
.d.d.dssssss....   .d.d.dssssss....
d.d.d...........   d.d.d...........
```

### 9. Passepartout

Palette: `o` #D9534F, `d` #963232, `k` #18181C, `w` #F0F0F0

```
frame A            frame B
................   ................
................   o.o..........o.o
o.o..........o.o   ooo..........ooo
ooo..w....w..ooo   .o...w....w...o.
.o...o....o...o.   ..o..o....o..o..
..oooooooooooo..   ..oooooooooooo..
.oooooooooooooo.   .oooooooooooooo.
d.dooooooooood.d   d.dooooooooood.d
d..d.d....d.d..d   d..d.d....d.d..d
d...d..dd..d...d   d...d..dd..d...d
```

### 10. Smithers

Palette: `o` #E68FAC, `d` #AA5A78, `k` #18181C, `w` #F0F0F0

```
frame A            frame B
................   .o.o........o.o.
.....kkkkkk.....   .ooo.kkkkkk.ooo.
.o.o.kwkkwk.o.o.   ..o..kwkkwk..o..
.ooo.kkkkkk.ooo.   ..o..kkkkkk..o..
..o...o..o...o..   ...o..o..o..o...
...oooooooooo...   ...oooooooooo...
...oooooooooo...   ...oooooooooo...
...oooooooooo...   ...oooooooooo...
...d.d.dd.d.d...   ...d.d.dd.d.d...
..d.d..dd..d.d..   ..d.d..dd..d.d..
```

### 11. Dobby

Palette: `s` #BEC3A5, `e` #A0A887, `g` #6EC85A, `k` #18181C, `c` #E1D7BE, `o` #BEC3A5, `d` #969B7D

```
frame A            frame B
......ssss......   ......ssss......
ee...ssssss...ee   .....ssssss.....
.eeeesgssgseeee.   .eeeesgssgseeee.
....ssksskss....   ee..ssksskss..ee
.....ssssss.....   .o.o.ssssss.o.o.
...occcccccco...   .oooccccccccooo.
o.o.cccccccc.o.o   ....cccccccc....
ooo.cccccccc.ooo   ....cccccccc....
.....d....d.....   .....d....d.....
....dd....dd....   ....dd....dd....
```

### 12. Baymax

Palette: `o` #ECECF0, `k` #282830, `d` #A0A0AC

```
frame A            frame B
................   ......oooo......
......oooo......   ....oooooooo....
....oooooooo....   ...oooooooooo...
...oooooooooo...   ..oooooooooooo..
...okkooookko...   ..ookkooookkoo..
...okkkkkkkko...   o.ookkkkkkkkoo.o
o.oooooooooooo.o   oooooooooooooooo
oooooooooooooooo   ..oooooooooooo..
...oooooooooo...   ...oooooooooo...
....d..dd..d....   ....d..dd..d....
```

