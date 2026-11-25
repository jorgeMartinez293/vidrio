import Cocoa

// A subagent pane runs this binary as a plain terminal program, with no app around it.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == SubagentViewer.flag {
    SubagentViewer.run(
        transcriptPath: CommandLine.arguments[2],
        fallbackTitle: CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : nil
    )
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
