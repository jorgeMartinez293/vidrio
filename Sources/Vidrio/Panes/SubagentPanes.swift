import Cocoa

/// Opens a pane for each Claude Code subagent, next to its parent in the same grid, and
/// reports when they finish. Fed by the files the agent hook drops in
/// `AgentHooks.subagentDirectory`.
@MainActor
final class SubagentPanes {
    static let shared = SubagentPanes()

    private var tracker = SubagentTracker()
    private let panes = NSMapTable<NSString, TerminalViewController>.strongToWeakObjects()

    /// Applies every pending event file. Reads the directory rather than the changed paths:
    /// the watcher batches events and may report files that are already gone.
    func applyEventFiles() {
        let fm = FileManager.default
        let directory = AgentHooks.subagentDirectory
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        var events: [SubagentEvent] = []
        for name in names.sorted() where !name.hasPrefix(".") {
            let file = directory.appendingPathComponent(name)
            if let data = try? Data(contentsOf: file),
               let event = SubagentEvent.parse(fileName: name, contents: data) {
                events.append(event)
            }
            try? fm.removeItem(at: file)
        }
        // A subagent that starts and stops within one batch still gets its pane.
        events.filter { $0.kind == .start }.forEach(start)
        events.filter { $0.kind == .stop }.forEach(stop)
    }

    private func start(_ event: SubagentEvent) {
        guard !SettingsStore.shared.current.subagentPaneExclusions.contains(event.agentType),
              let parent = AttentionCenter.shared.pane(withID: event.parentPaneID),
              let grid = parent.view.window?.contentViewController as? GridViewController,
              let executable = Bundle.main.executablePath,
              let crab = tracker.start(agentID: event.agentID, parentPaneID: event.parentPaneID)
        else { return }
        let pane = grid.addPane(
            command: ScriptLaunch(executable: executable, args: [SubagentViewer.flag, event.transcriptPath, event.agentType]),
            takeFocus: false
        )
        pane.showSubagentHeader(crab: crab, fallbackWork: event.agentType)
        panes.setObject(pane, forKey: event.agentID as NSString)
        AttentionCenter.shared.apply(AgentStateReport(state: .working), to: pane)
    }

    /// The parent's Claude session ended: subagents still marked running will never stop.
    func parentEnded(_ parent: TerminalViewController) {
        for id in tracker.forget(parentPaneID: parent.paneID) {
            if let pane = panes.object(forKey: id as NSString) {
                AttentionCenter.shared.apply(AgentStateReport(state: .done), to: pane)
            }
            panes.removeObject(forKey: id as NSString)
        }
    }

    private func stop(_ event: SubagentEvent) {
        guard let result = tracker.stop(agentID: event.agentID) else { return }
        if let pane = panes.object(forKey: event.agentID as NSString) {
            AttentionCenter.shared.apply(AgentStateReport(state: .done), to: pane)
        }
        panes.removeObject(forKey: event.agentID as NSString)
        // While the parent is still working its own "Finished" follows, so this would be noise.
        guard result.wasLast,
              let parent = AttentionCenter.shared.pane(withID: result.parentPaneID),
              parent.agentState != .working
        else { return }
        AttentionCenter.shared.notify(
            parent, message: TerminalMessage(title: parent.displayTitle, body: "All subagents finished")
        )
    }
}
