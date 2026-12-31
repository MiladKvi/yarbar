import AppKit

/// One block of the panel: a small grey caption above a value.
@MainActor
final class Section {
    let view: NSStackView
    let caption = NSTextField(labelWithString: "")
    let value = NSTextField(labelWithString: "")

    init(_ title: String, width: CGFloat, beside: NSView? = nil) {
        caption.stringValue = title
        caption.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        caption.textColor = .secondaryLabelColor
        caption.lineBreakMode = .byTruncatingTail
        value.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        value.lineBreakMode = .byTruncatingTail
        if beside != nil { value.setContentCompressionResistancePriority(.required, for: .horizontal) }
        let row = NSStackView(views: [value] + (beside.map { [$0] } ?? []))
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        view = NSStackView(views: [caption, row])
        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 0
        view.widthAnchor.constraint(equalToConstant: width).isActive = true
    }
}

/// Thin vertical line between sections.
@MainActor
func divider() -> NSView {
    let image = NSImage(size: NSSize(width: 1, height: 22), flipped: false) { rect in
        NSColor(srgbRed: 0.35, green: 0.35, blue: 0.38, alpha: 1).setFill()
        rect.fill()
        return true
    }
    let v = NSImageView()
    v.image = image
    return v
}

func short(_ n: Int) -> String {
    switch n {
    case ..<1000: return "\(n)"
    case ..<100_000: return String(format: "%.1fK", Double(n) / 1000)
    case ..<1_000_000: return "\(n / 1000)K"
    default: return String(format: "%.1fM", Double(n) / 1_000_000)
    }
}
