import Cocoa

/// Overlay on a pane's cell: a ring while it has unread activity. Lives on the cell, not the
/// terminal, because an unfocused terminal is wider than its cell and would clip anything
/// anchored to its right edge.
final class PaneStatusView: NSView {
    private let ring = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        autoresizingMask = [.width, .height]
        ring.borderWidth = 2
        ring.isHidden = true
        layer?.addSublayer(ring)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var cornerRadius: CGFloat = 16 {
        didSet { ring.cornerRadius = cornerRadius }
    }

    func update(unread: Bool, ringColor: NSColor) {
        ring.isHidden = !unread
        ring.borderColor = ringColor.withAlphaComponent(0.9).cgColor
    }

    /// Shared with the workspace palette's per-pane status dots.
    static func color(for state: AgentState?) -> NSColor {
        switch state {
        case .working: return .systemBlue
        case .waiting: return .systemOrange
        case .done: return .systemGreen
        case .error: return .systemRed
        case nil: return .clear
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        CATransaction.commit()
    }
}
