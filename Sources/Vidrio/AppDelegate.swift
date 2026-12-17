import Cocoa
import Sparkle

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    /// Sparkle auto-updates: checks the appcast on the vidrio-releases repo's gh-pages.
    private let updaterController = SPUStandardUpdaterController(startingUpdater: true,
                                                                 updaterDelegate: nil,
                                                                 userDriverDelegate: nil)

    // Keep strong references to windows to prevent deallocation
    var windows: Set<NSWindow> = []
    // Monotonically increasing counter for window cascade offset
    private var windowCount = 0
    // Set to true when Launch Services hands us files at startup so we don't
    // also create an empty default window.
    private var didReceiveOpenFiles = false
    private lazy var settingsWindowController = SettingsWindowController()
    private lazy var greeterWindowController = GreeterWindowController()
    /// Watches ~/.config so already-open windows can react live when vaho pushes a theme —
    /// a plain file write to settings.json with no other signal. A Greeter sprite/color
    /// choice deliberately does NOT re-render already-open windows: the greeting only shows
    /// once, when a shell starts, so saving a new sprite mid-session doesn't interrupt it.
    private var configWatcher: ConfigWatcher?

    private var workspaces = WorkspaceList()
    private lazy var palette = CommandPaletteController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("Application did finish launching")

        setupMenu()
        removeLegacySerenoShellIntegration()
        AttentionCenter.shared.start()
        // Reports from panes of a previous run can't match any pane now.
        try? FileManager.default.removeItem(at: AgentHooks.stateDirectory)
        repairAgentHooks()
        if !didReceiveOpenFiles {
            createNewWindow()
        }
        startConfigWatcher()

        // async activation
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Idempotent: no-ops once the block is gone.
    private func removeLegacySerenoShellIntegration() {
        LegacySerenoCleanup.migrateConfig()
        LegacySerenoCleanup.run(
            on: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".zshrc")
        )
    }

    /// The settings toggle installs the Claude hooks and the OpenCode plugin together, but
    /// only fires on a change — and the toggle already reads as ON for users who had the
    /// Claude hooks before OpenCode support existed, so they would never get the plugin.
    /// Repair at launch instead: when either integration is present, refresh the shared
    /// hook script and any stale plugin copy (older versions predate each other), but never
    /// install an integration the user doesn't have. When neither is present, the feature
    /// was turned off — leave it alone.
    private func repairAgentHooks() {
        let claudeInstalled = (try? AgentHooks.isInstalled(
            in: AgentHooks.readSettings(at: AgentHooks.claudeSettingsFile)
        )) ?? false
        let openCodeInstalled = AgentHooks.isOpenCodeInstalled
        guard claudeInstalled || openCodeInstalled else { return }
        let scriptOnDisk = try? String(contentsOf: AgentHooks.scriptFile, encoding: .utf8)
        let pluginOnDisk = try? String(contentsOf: AgentHooks.openCodePluginFile, encoding: .utf8)
        let scriptStale = scriptOnDisk != AgentHooks.script
        do {
            if openCodeInstalled && (scriptStale || pluginOnDisk != AgentHooks.openCodePlugin) {
                try AgentHooks.installOpenCode()
            }
            if claudeInstalled && scriptStale {
                try AgentHooks.install()
            }
        } catch {
            print("Agent hooks repair failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Config

    /// Exact suffix only — NOT a directory-prefix check.
    private static let vidrioSettingsSuffix = ".config/vidrio/settings.json"

    private func startConfigWatcher() {
        let configDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config").path
        configWatcher = ConfigWatcher(path: configDir) { [weak self] changedPaths in
            MainActor.assumeIsolated { self?.handleConfigChange(changedPaths) }
        }
        configWatcher?.start()
    }

    private func handleConfigChange(_ paths: [String]) {
        AttentionCenter.shared.applyAgentStateFiles(at: paths)
        if paths.contains(where: { $0.hasPrefix(AgentHooks.subagentDirectory.path) }) {
            SubagentPanes.shared.applyEventFiles()
        }
        guard paths.contains(where: { $0.hasSuffix(Self.vidrioSettingsSuffix) }) else { return }
        SettingsStore.shared.reload()
        NotificationCenter.default.post(name: SettingsViewModel.storeDidChange, object: nil)
        setupMenu()
        let settings = SettingsStore.shared.current
        for window in windows {
            (window.contentViewController as? TerminalHosting)?.applySettings(settings)
        }
    }

    // Called by Launch Services when the app is opened with one or more files
    // (e.g. `open -a vidrio foo.sh` or double-clicking a script). Each
    // file is executed in its own window.
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        didReceiveOpenFiles = true
        for path in filenames {
            createNewWindow(scriptPath: path)
        }
        sender.reply(toOpenOrPrint: .success)
    }

    // MARK: - Menu

    /// Built from `ShortcutAction`.
    func setupMenu() {
        let menu = NSMenu()

        func item(_ action: ShortcutAction) -> NSMenuItem {
            let item = NSMenuItem(title: action.title, action: action.selector, keyEquivalent: "")
            if let combo = action.combo {
                item.keyEquivalent = combo.keyEquivalent
                item.keyEquivalentModifierMask = combo.modifierMask
            }
            if let number = action.paneNumber { item.tag = number }
            return item
        }

        /// A top-level menu from actions, with nil as a separator.
        func addMenu(_ title: String, _ actions: [ShortcutAction?]) -> NSMenu {
            let holder = NSMenuItem()
            menu.addItem(holder)
            let submenu = NSMenu(title: title)
            for action in actions {
                submenu.addItem(action.map(item) ?? .separator())
            }
            holder.submenu = submenu
            return submenu
        }

        // App Menu
        let appMenuItem = NSMenuItem()
        menu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(item(.settings))
        appMenu.addItem(NSMenuItem(title: "Greeter…", action: #selector(openGreeter(_:)), keyEquivalent: ""))
        let updateItem = NSMenuItem(title: "Check for Updates…",
                                    action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                                    keyEquivalent: "")
        updateItem.target = updaterController
        appMenu.addItem(updateItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "Quit vidrio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        // Routed through the responder chain: a grid window's GridViewController
        // closes just the focused pane; anywhere else it falls back to
        // closeFocusedTerminal(_:) below, which closes the key window.
        _ = addMenu("File", [.newWindow, .newPane, nil, .closePane])

        let editMenu = addMenu("Edit", [])
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(NSMenuItem.separator())
        for action in [ShortcutAction.find, .findNext, .findPrevious] {
            editMenu.addItem(item(action))
        }

        let viewMenu = addMenu("View", [
            .commandPalette, nil, .clearTerminal, .previousPrompt, .nextPrompt, nil,
            .increaseFont, .decreaseFont, .resetFont, nil, .toggleFullScreen,
        ])
        // ⌘+ needs Shift on layouts where + shares a key with =, so ⌘= works too.
        let alternate = NSMenuItem(
            title: ShortcutAction.increaseFont.title,
            action: ShortcutAction.increaseFont.selector, keyEquivalent: "="
        )
        alternate.isHidden = true
        alternate.allowsKeyEquivalentWhenHidden = true
        viewMenu.addItem(alternate)

        // Each action is only implemented by GridViewController, so AppKit's
        // automatic responder-chain validation disables them in a plain
        // (non-grid) window instead of doing nothing silently.
        _ = addMenu("Pane", [
            .zoomPane, .jumpToUnread, nil,
            .focusUp, .focusDown, .focusLeft, .focusRight, nil,
            .focusPane1, .focusPane2, .focusPane3, .focusPane4, .focusPane5,
            .focusPane6, .focusPane7, .focusPane8, .focusPane9,
        ])

        _ = addMenu("Workspaces", [
            .workspaceSwitcher, nil, .newWorkspace, .renameWorkspace, .moveToWorkspace, nil, .nextWorkspace, .previousWorkspace,
        ])

        let windowMenu = addMenu("Window", [.minimizeWindow])
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(withTitle: "Bring All to Front",
                           action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = menu
    }

    // MARK: - Commands

    @objc func newWindow(_ sender: Any?) {
        createNewWindow()
    }

    @objc func openSettings(_ sender: Any?) {
        settingsWindowController.showWindow(nil)
        settingsWindowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func openGreeter(_ sender: Any?) {
        greeterWindowController.showWindow(nil)
        greeterWindowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func jumpToLatestUnread(_ sender: Any?) {
        AttentionCenter.shared.jumpToLatestUnread()
    }

    @objc func showCommandPalette(_ sender: Any?) {
        let commands = ShortcutAction.allCases
            .filter { $0 != .commandPalette && $0.paneNumber == nil }
            .map { action in
                PaletteItem(
                    title: action.title.replacingOccurrences(of: "…", with: ""),
                    shortcut: action.combo?.symbol ?? ""
                ) {
                    NSApp.sendAction(action.selector, to: nil, from: nil)
                }
            }
        let panes = allPanes().map { pane in
            PaletteItem(title: "Go to \(pane.displayTitle)", subtitle: Self.location(of: pane)) { [weak self, weak pane] in
                if let pane { self?.reveal(pane) }
            }
        }
        let switches = workspaces.workspaces.filter { $0.id != workspaces.activeID }.map { workspace in
            PaletteItem(title: "Switch to \(workspace.name)", subtitle: "Workspace") { [weak self] in
                self?.activateWorkspace(workspace.id)
            }
        }
        palette.show(items: commands + panes + switches, placeholder: "Type a command or pane…", over: NSApp.keyWindow)
    }

    private static func location(of pane: TerminalViewController) -> String {
        guard let directory = pane.currentDirectory else { return "" }
        let path = (directory as NSString).abbreviatingWithTildeInPath
        return PaneInfo.gitBranch(forDirectory: directory).map { "\(path)  ⎇ \($0)" } ?? path
    }

    // MARK: - Workspaces

    private var terminalWindows: [TransparentWindow] {
        windows.compactMap { $0 as? TransparentWindow }
            .filter { $0.delegate != nil }
    }

    private func windows(in workspace: UUID) -> [TransparentWindow] {
        terminalWindows.filter { $0.workspaceID == workspace }
    }

    private func grids(in workspace: UUID) -> [GridViewController] {
        windows(in: workspace).compactMap { $0.contentViewController as? GridViewController }
    }

    private func allPanes() -> [TerminalViewController] {
        terminalWindows
            .compactMap { $0.contentViewController as? GridViewController }
            .flatMap(\.paneControllers)
    }

    @objc func showWorkspaceSwitcher(_ sender: Any?) {
        palette.show(
            items: workspaceItems(ports: [:]), placeholder: "Switch workspace…", over: NSApp.keyWindow,
            selecting: workspaces.workspaces.firstIndex { $0.id == workspaces.activeID } ?? 0
        )

        // Listening ports need `lsof`, so they fill in once it answers.
        let shells = Set(allPanes().compactMap(\.shellPID))
        Task.detached(priority: .userInitiated) {
            let ports = PaneInfo.listeningPorts(forShells: shells)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.palette.update(items: self.workspaceItems(ports: ports))
            }
        }
    }

    /// One dot per distinct state among `panes`, most urgent first: waiting for input, error,
    /// done (or any other unread activity), working.
    private static func statusDots(of panes: [TerminalViewController]) -> [NSColor] {
        let states = Set(panes.compactMap { $0.agentState ?? ($0.hasUnreadActivity ? .done : nil) })
        return [AgentState.waiting, .error, .done, .working]
            .filter(states.contains).map { PaneStatusView.color(for: $0) }
    }

    private func workspaceItems(ports: [pid_t: [Int]]) -> [PaletteItem] {
        var items = workspaces.workspaces.map { workspace -> PaletteItem in
            let panes = grids(in: workspace.id).flatMap(\.paneControllers)
            var details = ["\(panes.count) \(panes.count == 1 ? "pane" : "panes")"]
            if let first = panes.first { details.append(Self.location(of: first)) }
            let open = Set(panes.compactMap(\.shellPID).flatMap { ports[$0] ?? [] }).sorted()
            if !open.isEmpty { details.append(open.map { ":\($0)" }.joined(separator: " ")) }
            let isActive = workspace.id == workspaces.activeID
            return PaletteItem(
                title: workspace.name, subtitle: details.joined(separator: "  ·  "),
                shortcut: isActive ? "Current" : "", dots: Self.statusDots(of: panes)
            ) { [weak self] in
                self?.activateWorkspace(workspace.id)
            }
        }
        items.append(PaletteItem(title: "New Workspace") { [weak self] in
            self?.newWorkspace(nil)
        })
        return items
    }

    @objc func newWorkspace(_ sender: Any?) {
        guard let name = askForName(title: "New Workspace", initial: "Workspace \(workspaces.workspaces.count + 1)")
        else { return }
        let workspace = workspaces.add(name: name)
        activateWorkspace(workspace.id)
    }

    @objc func renameWorkspace(_ sender: Any?) {
        let active = workspaces.active
        guard let name = askForName(title: "Rename Workspace", initial: active.name) else { return }
        workspaces.rename(active.id, to: name)
    }

    @objc func moveFocusedPaneToWorkspace(_ sender: Any?) {
        guard let window = NSApp.keyWindow as? TransparentWindow, window.delegate != nil,
              let source = window.workspaceID else { return }
        let grid = window.contentViewController as? GridViewController
        guard let pane = grid?.paneControllers.first(where: { grid?.isFocused($0) == true })
            ?? window.contentViewController as? TerminalViewController else { return }
        var items = workspaces.workspaces.filter { $0.id != source }.map { workspace in
            PaletteItem(title: workspace.name, subtitle: "Workspace") { [weak self, weak pane, weak window] in
                guard let self, let pane, let window else { return }
                self.move(pane, from: window, to: workspace.id)
            }
        }
        items.append(PaletteItem(title: "New Workspace") { [weak self, weak pane, weak window] in
            guard let self, let pane, let window,
                  let name = self.askForName(title: "New Workspace", initial: "Workspace \(self.workspaces.workspaces.count + 1)")
            else { return }
            self.move(pane, from: window, to: self.workspaces.add(name: name).id)
        })
        palette.show(items: items, placeholder: "Move pane to workspace…", over: window)
    }

    /// Moves `pane` and its subagent panes into workspace `target` with their
    /// shells alive: the whole window if they are all it holds, otherwise into
    /// the target's front grid (or a new window there).
    private func move(_ pane: TerminalViewController, from window: TransparentWindow, to target: UUID) {
        guard let source = window.workspaceID, source != target, window.delegate != nil else { return }
        let grid = window.contentViewController as? GridViewController
        let subagents = grid?.paneControllers.filter { $0 !== pane && $0.subagentParentID == pane.paneID } ?? []
        guard let grid, grid.paneControllers.count > 1 + subagents.count else {
            window.workspaceID = target
            activateWorkspace(target)
            removeWorkspaceIfEmpty(source)
            reveal(pane)
            return
        }
        // Resolved before detaching, so a pane is never left without a grid.
        var destination: GridViewController?
        if let fallback = grids(in: target).first {
            activateWorkspace(target)
            let front = orderedTerminalWindows()
                .first { ($0 as? TransparentWindow)?.workspaceID == target && $0.contentViewController is GridViewController }
            destination = front?.contentViewController as? GridViewController ?? fallback
        }
        guard let detached = grid.detachPane(pane) else { return }
        let detachedSubagents = subagents.compactMap { grid.detachPane($0) }
        if let destination {
            if detachedSubagents.isEmpty {
                destination.adopt(detached, placement: .fill)
            } else {
                // Subagents keep their own column, right of the parent's.
                destination.adopt(
                    [detached] + detachedSubagents, columnCounts: [1, detachedSubagents.count],
                    focusedOffset: 0, placement: .right
                )
            }
            reveal(detached)
        } else {
            // Shown before switching, so activating doesn't open a fresh shell window.
            let newWindow = createWindow(adopting: detached, droppedAt: window.frame, workspaceID: target)
            let newGrid = newWindow.contentViewController as? GridViewController
            newGrid?.adopt(detachedSubagents, columnCounts: [detachedSubagents.count], focusedOffset: 0, placement: .right)
            activateWorkspace(target)
            // `reveal` can't be used: the grid may not have adopted `detached` yet.
            NSApp.activate(ignoringOtherApps: true)
            newWindow.makeKeyAndOrderFront(nil)
            newGrid?.focus(detached)
        }
    }

    @objc func selectNextWorkspace(_ sender: Any?) {
        activateWorkspace(workspaces.neighbor(offset: 1).id)
    }

    @objc func selectPreviousWorkspace(_ sender: Any?) {
        activateWorkspace(workspaces.neighbor(offset: -1).id)
    }

    private func askForName(title: String, initial: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = initial
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    /// Hides the current workspace's windows and shows the target's. A new workspace opens
    /// its first window where the current one was, so switching feels like staying put.
    private func activateWorkspace(_ id: UUID) {
        guard id != workspaces.activeID else {
            windows(in: id).first?.makeKeyAndOrderFront(nil)
            return
        }
        let previous = windows(in: workspaces.activeID)
        let anchor = (NSApp.keyWindow as? TransparentWindow)?.frame ?? previous.first?.frame
        for window in previous where window.isVisible {
            window.orderOut(nil)
        }
        workspaces.activate(id)
        showActiveWorkspace(anchor: anchor)
    }

    private func showActiveWorkspace(anchor: NSRect? = nil) {
        let target = windows(in: workspaces.activeID).filter { !$0.isMiniaturized }
        if target.isEmpty {
            createNewWindow(frame: anchor)
        } else {
            target.forEach { $0.orderFront(nil) }
            target.last?.makeKeyAndOrderFront(nil)
        }
    }

    /// Brings a pane forward from anywhere: another workspace, window or app.
    func reveal(_ pane: TerminalViewController) {
        guard let window = pane.view.window else { return }
        if let workspace = (window as? TransparentWindow)?.workspaceID, workspace != workspaces.activeID {
            activateWorkspace(workspace)
        }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        (window.contentViewController as? GridViewController)?.focus(pane)
    }

    // MARK: - Windows

    /// A grid window at `frame`, not yet shown.
    private func makeGridWindow(frame: NSRect, workspaceID: UUID?) -> TransparentWindow {
        let window = TransparentWindow(contentRect: frame)
        window.delegate = self // Track closing
        window.workspaceID = workspaceID
        // Every interactive window is a grid that starts with a single pane —
        // visually identical to a single terminal, but it can grow into a
        // tiled multi-session grid.
        let grid = GridViewController()
        grid.settings = SettingsStore.shared.current
        window.contentViewController = grid
        // Setting the content view controller sizes the window to its
        // placeholder view; put it back.
        window.setFrame(frame, display: false)
        enableGridDrags(on: window)
        windows.insert(window) // Add to our set to keep alive
        return window
    }

    func createNewWindow(scriptPath: String? = nil, frame: NSRect? = nil) {
        let settings = SettingsStore.shared.current
        let rect = frame ?? nextWindowFrame()

        if let scriptPath {
            // A one-off script window isn't a session to tile — it runs the
            // file and is expected to close on its own, so it keeps the
            // original plain single-terminal controller.
            let newWindow = TransparentWindow(contentRect: rect)
            newWindow.delegate = self
            newWindow.workspaceID = workspaces.activeID
            let viewController = TerminalViewController()
            viewController.settings = settings
            viewController.scriptPath = scriptPath
            newWindow.contentViewController = viewController
            newWindow.setFrame(rect, display: false)
            windows.insert(newWindow)
            newWindow.makeKeyAndOrderFront(nil)
            return
        }
        makeGridWindow(frame: rect, workspaceID: workspaces.activeID)
            .makeKeyAndOrderFront(nil)
    }

    private func nextWindowFrame() -> NSRect {
        let screenSize = NSScreen.main?.frame.size ?? CGSize(width: 800, height: 600)
        let windowSize = defaultWindowSize()

        // Offset new windows with an ever-increasing counter so windows
        // don't overlap even after previous ones have been closed
        let offset = CGFloat(windowCount * 20)
        windowCount += 1

        return NSRect(
            x: (screenSize.width - windowSize.width) / 2 + offset,
            y: (screenSize.height - windowSize.height) / 2 - offset, // Move down-right
            width: windowSize.width,
            height: windowSize.height
        )
    }

    /// Window size that fits the settings' columns × rows in the settings'
    /// font.
    private func defaultWindowSize() -> CGSize {
        let settings = SettingsStore.shared.current
        let font = NSFont(name: settings.fontName, size: CGFloat(settings.fontSize))
            ?? .monospacedSystemFont(ofSize: CGFloat(settings.fontSize), weight: .regular)
        return WindowSizeCalculator.windowSize(cols: settings.cols, rows: settings.rows, font: font)
    }

    /// Opens a default-sized grid window around a pane torn off another
    /// window, live shell included, instead of starting a new shell. The
    /// window's top-left corner goes where the pane was dropped
    /// (`droppedFrame`, screen coordinates), kept on screen. Returns the
    /// window.
    @discardableResult
    func createWindow(
        adopting pane: TerminalViewController, droppedAt droppedFrame: NSRect, workspaceID: UUID? = nil
    ) -> TransparentWindow {
        let size = defaultWindowSize()
        var frame = NSRect(
            x: droppedFrame.minX, y: droppedFrame.maxY - size.height,
            width: size.width, height: size.height
        )
        let topLeft = NSPoint(x: droppedFrame.minX, y: droppedFrame.maxY)
        let screen = NSScreen.screens.first { $0.frame.contains(topLeft) }
            ?? NSScreen.screens.first { $0.frame.intersects(droppedFrame) }
            ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            // Right and bottom edges first, so a window larger than the
            // screen still keeps its top-left corner (and titlebar) visible.
            frame.origin.x = max(min(frame.minX, visible.maxX - frame.width), visible.minX)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }

        let newWindow = makeGridWindow(frame: frame, workspaceID: workspaceID ?? workspaces.activeID)
        (newWindow.contentViewController as? GridViewController)?.initialPane = pane
        newWindow.makeKeyAndOrderFront(nil)
        return newWindow
    }

    /// ⌘-drag by the top strip onto another window merges this window's
    /// panes into it; ⌘-dragging a pane out of it moves that pane into the
    /// window it's dropped on, or into a window of its own.
    private func enableGridDrags(on window: TransparentWindow) {
        window.makeMergeSession = { [weak self] window in
            guard let self else { return nil }
            return WindowMergeSession(
                source: window,
                candidates: { [weak self] in self?.orderedTerminalWindows() ?? [] },
                dismiss: { [weak self] in self?.dismissWindow($0) }
            )
        }
        window.makePaneTearOff = { [weak self] window, grid, mouse in
            guard self != nil else { return nil }
            return PaneTearOffSession(
                sourceWindow: window,
                sourceGrid: grid,
                at: mouse,
                candidates: { [weak self] in self?.orderedTerminalWindows() ?? [] },
                openWindow: { [weak self] pane, droppedFrame in
                    self?.createWindow(adopting: pane, droppedAt: droppedFrame).frame ?? droppedFrame
                }
            )
        }
    }

    /// This app's visible terminal windows, front to back: what a drag can drop onto.
    private func orderedTerminalWindows() -> [NSWindow] {
        let candidates = Set(terminalWindows.map { $0 as NSWindow })
        return NSApp.orderedWindows.filter { candidates.contains($0) && $0.isVisible }
    }

    /// Fallback for ⌘W outside a grid window (e.g. a script-launched
    /// window). GridViewController implements the same selector to close
    /// just the focused pane instead; AppKit's responder chain always tries
    /// the key window's view controller before falling back to the app
    /// delegate, so this only fires when that implementation isn't there.
    @objc func closeFocusedTerminal(_ sender: Any?) {
        NSApp.keyWindow?.performClose(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        ((notification.object as? NSWindow)?.contentViewController as? GridViewController)?.markFocusedPaneRead()
    }

    // MARK: - Window Close Handling
    //
    // CRITICAL: We NEVER let NSWindow.close() run. Its internal CA layer
    // teardown triggers a use-after-free crash in SwiftTerm's notification
    // observers (which use [unowned self]). Instead, we intercept the close
    // request, hide the window, and release it on a delay.

    func windowShouldClose(_ window: NSWindow) -> Bool {
        let busy = (window.contentViewController as? TerminalHosting)?.busyProcessNames ?? []
        if let sheet = window.attachedSheet {
            // A question is already up. If its program has since ended there
            // is nothing left to ask about.
            if busy.isEmpty {
                window.endSheet(sheet, returnCode: .cancel)
                dismissWindow(window)
            }
        } else if busy.isEmpty {
            dismissWindow(window)
        } else {
            CloseConfirmation.present(.window, processNames: busy, on: window) { [weak self, weak window] confirmed in
                // The delegate is cleared once a window has been dismissed.
                guard confirmed, let self, let window, window.delegate != nil else { return }
                self.dismissWindow(window)
            }
        }
        return false // Prevent NSWindow.close() from running
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let busy = windows.flatMap { ($0.contentViewController as? TerminalHosting)?.busyProcessNames ?? [] }
        guard !busy.isEmpty else { return .terminateNow }
        return CloseConfirmation.confirm(.app, processNames: busy) ? .terminateNow : .terminateCancel
    }

    /// Hides and releases a window without going through NSWindow.close().
    func dismissWindow(_ window: NSWindow) {
        // Clean up terminal process(es)
        if let host = window.contentViewController as? TerminalHosting {
            host.cleanup()
        }

        // Remove delegate to prevent further callbacks
        window.delegate = nil

        // Hide the window immediately
        window.orderOut(nil)

        // Release after a delay so CA can finish any pending transactions
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.windows.remove(window)
        }

        if let workspace = (window as? TransparentWindow)?.workspaceID {
            removeWorkspaceIfEmpty(workspace)
        }
    }

    /// A workspace lives as long as it has windows, unless it's the only one left.
    private func removeWorkspaceIfEmpty(_ id: UUID) {
        guard windows(in: id).isEmpty, workspaces.workspaces.count > 1 else { return }
        let wasActive = id == workspaces.activeID
        workspaces.remove(id)
        if wasActive {
            showActiveWorkspace()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep app running like standard Terminal, or close?
        // User said "open several times", maybe implies standard app behavior.
        // Let's return false so Cmd+N works even if all windows closed (if app is running).
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showActiveWorkspace()
        }
        return true
    }
}
