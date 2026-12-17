import Cocoa

/// How much of a subagent header fits a pane. Recomputed on every layout, never cached by
/// size: panes resize with the grid, the window and font zoom.
struct HeaderLayout: Equatable {
    var showSprite: Bool
    var spriteScale: Int
    /// Text lines in the right column: name, status, counters, time.
    var rightLines: Int

    func rightBlock(lineHeight: CGFloat) -> CGFloat { CGFloat(rightLines) * lineHeight }

    /// Box padding above the content.
    static func padding(lineHeight: CGFloat) -> CGFloat { lineHeight / 4 }

    /// Two blank rows between the sprite and the bottom line.
    static func bottomGap(lineHeight: CGFloat) -> CGFloat { 2 * lineHeight }

    func height(lineHeight: CGFloat) -> CGFloat {
        Self.padding(lineHeight: lineHeight) + rightBlock(lineHeight: lineHeight) + Self.bottomGap(lineHeight: lineHeight)
    }

    /// Right column x offset from the box's leading edge.
    func textX(charWidth: CGFloat) -> CGFloat {
        charWidth + (showSprite ? CGFloat(16 * spriteScale) + charWidth : 0)
    }

    static func compute(paneWidth: CGFloat, paneHeight: CGFloat, charWidth: CGFloat, lineHeight: CGFloat) -> HeaderLayout {
        var layout = HeaderLayout(showSprite: true, spriteScale: 1, rightLines: 4)
        // Over half the pane: drop time, then counters.
        let limit = paneHeight / 2
        while layout.height(lineHeight: lineHeight) > limit, layout.rightLines > 2 { layout.rightLines -= 1 }

        // 4 pt margin, so sprites that fill their top row stay clear of the text block's edge.
        layout.spriteScale = max(1, Int((layout.rightBlock(lineHeight: lineHeight) - 4) / 10))
        let textWidth = paneWidth - layout.textX(charWidth: charWidth) - charWidth
        layout.showSprite = charWidth > 0 && textWidth >= 16 * charWidth
        return layout
    }
}

/// The fixed box on top of a subagent pane: the crab, who it is, whether it works, counters,
/// time and tokens. Fed by `OSC 7772` (`SubagentStatus`).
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
    /// Everything but the name.
    private let grayColor = NSColor(srgbRed: 0.6, green: 0.6, blue: 0.6, alpha: 1)
    private var layoutCache = HeaderLayout(showSprite: false, spriteScale: 1, rightLines: 4)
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

    private func computeLayout() -> HeaderLayout {
        let width = bounds.width
        return HeaderLayout.compute(
            paneWidth: width, paneHeight: superview?.bounds.height ?? 0, charWidth: charWidth, lineHeight: lineHeight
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

    /// Uses the layout from the last measure: a tick redraws.
    override func draw(_ dirtyRect: NSRect) {
        let layout = layoutCache
        let lh = lineHeight, cw = charWidth, pad = HeaderLayout.padding(lineHeight: lh)
        let right = layout.rightBlock(lineHeight: lh)

        // Bottom line: separates the header from the tool calls below.
        rule(y: bounds.height - 1, from: cw, to: bounds.width - cw)

        if layout.showSprite, let context = NSGraphicsContext.current {
            let size = CGFloat(layout.spriteScale)
            let height = 10 * size
            let rect = NSRect(x: cw, y: pad + right - height, width: 16 * size, height: height)
            context.imageInterpolation = .none
            NSImage(cgImage: crab.frames[currentFrame], size: rect.size).draw(in: rect)
        }

        let x = layout.textX(charWidth: cw)
        let width = max(0, bounds.width - x - cw)
        var y = pad
        let work = status.model.isEmpty ? (status.work.isEmpty ? fallbackWork : status.work) : SubagentStatus.modelName(status.model)
        let title = NSMutableAttributedString(string: crab.name, attributes: [
            .font: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask), .foregroundColor: textColor,
        ])
        if !work.isEmpty {
            title.append(NSAttributedString(string: " \(work)", attributes: [.font: font, .foregroundColor: grayColor]))
        }
        line(title, at: y, x: x, width: width)
        y += lh
        for row in rightRows().prefix(layout.rightLines - 1) {
            line(row, at: y, x: x, width: width)
            y += lh
        }
    }

    /// Status, counters, time and tokens; empty until the first status arrives.
    private func rightRows() -> [NSAttributedString] {
        guard received else { return [] }
        let dim: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: grayColor]
        let state = status.finishedAt != nil ? "finished" : "working"
        let tool = NSAttributedString(string: status.effort.isEmpty ? state : "\(state) with \(status.effort) effort", attributes: dim)
        let counters = NSMutableAttributedString(string: "\(status.tools) tools · ", attributes: dim)
        counters.append(NSAttributedString(string: "\(status.errors) errors", attributes: dim))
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
        [crab.name, status.work.isEmpty ? fallbackWork : status.work, status.finishedAt != nil ? "finished" : "working"].filter { !$0.isEmpty }.joined(separator: ", ")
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
