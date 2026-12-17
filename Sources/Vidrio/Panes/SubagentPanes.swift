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
              let crab = tracker.start(agentID: event.agentID, parentPaneID: event.parentPaneID, agentType: event.agentType)
        else { return }
        let pane = grid.addPane(
            command: ScriptLaunch(executable: executable, args: [SubagentViewer.flag, event.transcriptPath, event.agentType]),
            takeFocus: false,
            subagentOf: parent
        )
        pane.showSubagentHeader(crab: crab, fallbackWork: event.agentType)
        panes.setObject(pane, forKey: event.agentID as NSString)
        AttentionCenter.shared.apply(AgentStateReport(state: .working), to: pane)
    }

    /// The parent's Claude session ended: subagents still marked running will never stop.
    func parentEnded(_ parent: TerminalViewController) {
        for id in tracker.forget(parentPaneID: parent.paneID) {
            close(id)
        }
    }

    /// Closes the subagent's pane without confirmation; a no-op if the user already closed it.
    private func close(_ agentID: String) {
        defer { panes.removeObject(forKey: agentID as NSString) }
        guard let pane = panes.object(forKey: agentID as NSString),
              let grid = pane.view.window?.contentViewController as? GridViewController else { return }
        grid.closePane(pane)
    }

    private func stop(_ event: SubagentEvent) {
        guard tracker.stop(agentID: event.agentID) != nil else { return }
        close(event.agentID)
    }
}
