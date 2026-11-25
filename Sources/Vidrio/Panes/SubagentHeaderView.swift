import Cocoa

/// How much of a subagent header fits a pane. Recomputed on every layout, never cached by
/// size: panes resize with the grid, the window and font zoom.
struct HeaderLayout: Equatable {
    var showSprite: Bool
    var spriteScale: Int
    /// Text lines in the right column: name, tool, counters, time (the divider not counted).
    var rightLines: Int
    var promptLines: Int

    /// Right column: its lines plus a half-line divider under the name.
    func rightBlock(lineHeight: CGFloat) -> CGFloat { CGFloat(rightLines) * lineHeight + lineHeight / 2 }

    /// Box padding above and below the content.
    static func padding(lineHeight: CGFloat) -> CGFloat { lineHeight / 4 }

    func height(lineHeight: CGFloat) -> CGFloat {
        let prompt = promptLines > 0 ? lineHeight / 2 + CGFloat(promptLines) * lineHeight : 0
        return 2 * Self.padding(lineHeight: lineHeight) + rightBlock(lineHeight: lineHeight) + prompt
    }

    /// Right column x offset from the box's leading edge.
    func textX(charWidth: CGFloat) -> CGFloat {
        charWidth + (showSprite ? CGFloat(16 * spriteScale) + charWidth : 0)
    }

    static func compute(paneWidth: CGFloat, paneHeight: CGFloat, charWidth: CGFloat, lineHeight: CGFloat,
                        promptWrappedLines: Int) -> HeaderLayout {
        var layout = HeaderLayout(showSprite: true, spriteScale: 1, rightLines: 4,
                                  promptLines: min(max(promptWrappedLines, 0), 3))
        // Over half the pane: prompt to 1 line, then drop time and counters, then the prompt.
        let limit = paneHeight / 2
        if layout.height(lineHeight: lineHeight) > limit { layout.promptLines = min(layout.promptLines, 1) }
        while layout.height(lineHeight: lineHeight) > limit, layout.rightLines > 2 { layout.rightLines -= 1 }
        if layout.height(lineHeight: lineHeight) > limit { layout.promptLines = 0 }

        // Inside the box with a 2 pt margin, so sprites that fill their top row clear the stroke.
        let spriteRoom = layout.rightBlock(lineHeight: lineHeight) + 2 * padding(lineHeight: lineHeight) - 4
        layout.spriteScale = max(1, Int(spriteRoom / 10))
        let textWidth = paneWidth - layout.textX(charWidth: charWidth) - charWidth
        layout.showSprite = charWidth > 0 && textWidth >= 16 * charWidth
        return layout
    }
}

/// The fixed box on top of a subagent pane: the crab, who it is, what it runs, counters,
/// time, tokens and the last prompt. Fed by `OSC 7772` (`SubagentStatus`).
final class SubagentHeaderView: NSView {
    let crab: CrabSprite
    var status = SubagentStatus() { didSet { received = true; contentChanged() } }
    var fallbackWork = "" { didSet { needsDisplay = true } }
    /// A click on the box focuses the pane, as a click on its log does.
    var onClick: (() -> Void)?

    private var received = false
    private var font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private var lineHeight: CGFloat = 16
    private var charWidth: CGFloat = 8
    private var textColor = NSColor.textColor
    private var secondaryColor = NSColor.secondaryLabelColor
    private var layoutCache = HeaderLayout(showSprite: false, spriteScale: 1, rightLines: 4, promptLines: 0)
    private var step = 0
    private var animation: Timer?
    private var occlusionObserver: NSObjectProtocol?

    init(crab: CrabSprite) {
        self.crab = crab
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) { onClick?() }

    func apply(font: NSFont, text: NSColor, secondary: NSColor) {
        self.font = font
        lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
        charWidth = ("M" as NSString).size(withAttributes: [.font: font]).width
        textColor = text
        secondaryColor = secondary
        contentChanged()
    }

    private var promptText: String { status.prompt.isEmpty ? "" : "> " + status.prompt }

    private func wrappedPromptLines(width: CGFloat) -> Int {
        guard !promptText.isEmpty, width > 0 else { return 0 }
        let rect = (promptText as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: [.font: font]
        )
        return Int(ceil(rect.height / lineHeight))
    }

    private func computeLayout() -> HeaderLayout {
        let width = bounds.width
        return HeaderLayout.compute(
            paneWidth: width, paneHeight: superview?.bounds.height ?? 0, charWidth: charWidth,
            lineHeight: lineHeight, promptWrappedLines: wrappedPromptLines(width: width - 2 * charWidth)
        )
    }

    private func contentChanged() {
        layoutCache = computeLayout()
        invalidateIntrinsicContentSize()
        needsDisplay = true
        updateAnimation()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: layoutCache.height(lineHeight: lineHeight))
    }

    override func layout() {
        super.layout()
        refreshLayout()
    }

    func refreshLayout() {
        let fresh = computeLayout()
        if fresh != layoutCache {
            layoutCache = fresh
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    // MARK: - Drawing

    /// Uses the layout from the last measure: a tick redraws, it never re-measures the prompt.
    override func draw(_ dirtyRect: NSRect) {
        let layout = layoutCache
        let lh = lineHeight, cw = charWidth, pad = HeaderLayout.padding(lineHeight: lh)
        let right = layout.rightBlock(lineHeight: lh)

        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        box.lineWidth = 1
        secondaryColor.setStroke()
        box.stroke()

        if layout.showSprite, let context = NSGraphicsContext.current {
            let size = CGFloat(layout.spriteScale)
            let height = 10 * size
            let rect = NSRect(x: cw, y: max(0, (2 * pad + right - height) / 2), width: 16 * size, height: height)
            context.imageInterpolation = .none
            NSImage(cgImage: crab.image(frame: currentFrame), size: rect.size).draw(in: rect)
        }

        let x = layout.textX(charWidth: cw)
        let width = max(0, bounds.width - x - cw)
        var y = pad
        let work = status.work.isEmpty ? fallbackWork : status.work
        line(NSAttributedString(string: work.isEmpty ? crab.name : "\(crab.name) · \(work)", attributes: [
            .font: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask), .foregroundColor: textColor,
        ]), at: y, x: x, width: width)
        y += lh
        rule(y: y + lh / 4, from: x, to: x + width)
        y += lh / 2
        for row in rightRows().prefix(layout.rightLines - 1) {
            line(row, at: y, x: x, width: width)
            y += lh
        }

        guard layout.promptLines > 0 else { return }
        let promptTop = pad + right
        rule(y: promptTop + lh / 4, from: cw, to: bounds.width - cw)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        (promptText as NSString).draw(
            with: NSRect(x: cw, y: promptTop + lh / 2, width: bounds.width - 2 * cw, height: CGFloat(layout.promptLines) * lh),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraph]
        )
    }

    /// Tool, counters, time and tokens; empty until the first status arrives.
    private func rightRows() -> [NSAttributedString] {
        guard received else { return [] }
        let plain: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        let dim: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: secondaryColor]
        let tool = status.finishedAt != nil
            ? NSAttributedString(string: "finished", attributes: dim)
            : NSAttributedString(string: status.tool, attributes: status.toolRunning ? plain : dim)
        let counters = NSMutableAttributedString(string: "\(status.tools) tools · ", attributes: dim)
        counters.append(NSAttributedString(string: "\(status.errors) errors", attributes: status.errors > 0
            ? [.font: font, .foregroundColor: NSColor.systemRed] : dim))
        let time = NSAttributedString(string: "\(Self.elapsed(status)) · \(Self.tokens(status.tokens)) tokens", attributes: dim)
        return [tool, counters, time]
    }

    private func line(_ text: NSAttributedString, at y: CGFloat, x: CGFloat, width: CGFloat) {
        let styled = NSMutableAttributedString(attributedString: text)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        styled.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: styled.length))
        styled.draw(with: NSRect(x: x, y: y, width: width, height: lineHeight), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func rule(y: CGFloat, from x0: CGFloat, to x1: CGFloat) {
        guard x1 > x0 else { return }
        secondaryColor.withAlphaComponent(0.6).setFill()
        NSRect(x: x0, y: floor(y), width: x1 - x0, height: 1).fill()
    }

    static func elapsed(_ status: SubagentStatus, now: Date = Date()) -> String {
        guard let start = status.startedAt else { return "0:00" }
        let seconds = max(0, Int((status.finishedAt ?? now).timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func tokens(_ count: Int) -> String {
        count < 1000 ? "\(count)" : String(format: "%.1fk", Double(count) / 1000)
    }

    override func accessibilityLabel() -> String? {
        [crab.name, status.work.isEmpty ? fallbackWork : status.work, status.tool].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    // MARK: - Animation

    private var currentFrame: Int {
        crab.sequence[step % crab.sequence.count]
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = window.map {
            NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: $0, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.updateAnimation() } }
        }
        contentChanged()
    }

    /// Ticks only while the pane can be seen, finished or not (the clock itself freezes at `finishedAt`).
    private func updateAnimation() {
        let run = window?.occlusionState.contains(.visible) == true
        if run, animation == nil {
            animation = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.step += 1
                    self.needsDisplay = true
                }
            }
        } else if !run {
            animation?.invalidate()
            animation = nil
        }
    }
}
