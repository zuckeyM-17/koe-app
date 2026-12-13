import AppKit

/// 画面下部に出す小さな状態表示。フォーカスを奪わず、クリックも受けない。
@MainActor
final class HUD {
    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")
    private var hideTask: DispatchWorkItem?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        panel.contentView = background

        label.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: background.leadingAnchor, constant: 16),
        ])
    }

    /// 消すまで出し続ける。
    func show(_ text: String) {
        hideTask?.cancel()
        label.stringValue = text

        let size = label.intrinsicContentSize
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(max(size.width + 40, 180), screen.width - 80)
        let frame = NSRect(x: screen.midX - width / 2, y: screen.minY + 80, width: width, height: 40)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    /// 少し出してから自動で消す。
    func flash(_ text: String, seconds: TimeInterval = 1.6) {
        show(text)
        let task = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: task)
    }

    func hide() {
        hideTask?.cancel()
        panel.orderOut(nil)
    }
}
