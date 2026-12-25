import AppKit

/// 入力先のアプリからキー入力を奪わないよう、決してキーウインドウにならないパネル。
private final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 画面下部に出す状態表示。録音中は、認識できた全文を下に並べて見せる。
/// フォーカスは奪わない。ボタンを出している間だけクリックを受ける。
@MainActor
final class HUD {
    struct Action {
        let title: String
        let handler: () -> Void
    }

    private static let actionRowHeight: CGFloat = 30
    private static let statusHeight: CGFloat = 40
    private static let bodyWidth: CGFloat = 560
    private static let maxBodyHeight: CGFloat = 220
    private static let padding: CGFloat = 16

    private let panel: NSPanel
    private let statusLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let textView = NSTextView()
    private var hideTask: DispatchWorkItem?
    private var buttons: [NSButton] = []
    private var actions: [Action] = []

    init() {
        panel = HUDPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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

        statusLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        statusLabel.textColor = .labelColor
        statusLabel.alignment = .center
        statusLabel.lineBreakMode = .byTruncatingTail
        background.addSubview(statusLabel)

        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 15)
        textView.textColor = .labelColor
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        background.addSubview(scrollView)
    }

    /// 消すまで出し続ける。`body` があれば状態の下に全文を、`actions` があれば最下段にボタンを表示する。
    /// `highlightedLine` を渡すと、本文を選択肢の一覧として扱い、その行だけを目立たせて見える位置へ送る。
    func show(_ status: String, body: String = "", actions: [Action] = [], highlightedLine: Int? = nil) {
        hideTask?.cancel()
        setActions(actions)
        statusLabel.stringValue = status
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let width: CGFloat
        var bodyHeight: CGFloat = 0
        if body.isEmpty, actions.isEmpty {
            width = min(max(statusLabel.intrinsicContentSize.width + 40, 180), screen.width - 80)
        } else {
            width = min(Self.bodyWidth, screen.width - 80)
        }
        highlightRange = nil
        if !body.isEmpty {
            let textWidth = width - Self.padding * 2
            textView.frame.size.width = textWidth
            textView.string = body
            let highlight = highlightedLine.flatMap { Self.lineRange($0, in: body) }
            styleBody(highlight: highlight, dimsOthers: highlightedLine != nil)
            highlightRange = highlight
            if let container = textView.textContainer, let layout = textView.layoutManager {
                layout.ensureLayout(for: container)
                bodyHeight = min(ceil(layout.usedRect(for: container).height), Self.maxBodyHeight)
            }
        }

        let footer = actions.isEmpty ? 0 : Self.actionRowHeight
        let height = Self.statusHeight + (body.isEmpty ? 0 : bodyHeight + Self.padding) + footer
        // 下端を固定し、文が増えたら上へ伸ばす
        panel.setFrame(NSRect(x: screen.midX - width / 2, y: screen.minY + 80, width: width, height: height), display: true)

        let labelHeight = statusLabel.intrinsicContentSize.height
        statusLabel.frame = NSRect(
            x: Self.padding, y: height - Self.statusHeight + (Self.statusHeight - labelHeight) / 2,
            width: width - Self.padding * 2, height: labelHeight
        )
        scrollView.isHidden = body.isEmpty
        if !body.isEmpty {
            scrollView.frame = NSRect(x: Self.padding, y: Self.padding + footer, width: width - Self.padding * 2, height: bodyHeight)
            if let highlightRange {
                textView.scrollRangeToVisible(highlightRange)
            } else {
                textView.scrollToEndOfDocument(nil) // 収まらない分は末尾を見せる
            }
        }
        layoutButtons(width: width)
        panel.orderFrontRegardless()
    }

    private var highlightRange: NSRange?

    private func styleBody(highlight: NSRange?, dimsOthers: Bool) {
        guard let storage = textView.textStorage else { return }
        let font = NSFont.systemFont(ofSize: 15)
        storage.setAttributes(
            [.font: font, .foregroundColor: dimsOthers ? NSColor.secondaryLabelColor : NSColor.labelColor],
            range: NSRange(location: 0, length: storage.length)
        )
        if let highlight {
            storage.addAttributes([.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.labelColor], range: highlight)
        }
    }

    private static func lineRange(_ line: Int, in text: String) -> NSRange? {
        let lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return nil }
        let location = lines[..<line].reduce(0) { $0 + ($1 as NSString).length + 1 }
        return NSRange(location: location, length: (lines[line] as NSString).length)
    }

    /// ボタンは題名が変わったときだけ作り直す（録音中は毎秒何度も呼ばれるため）。
    private func setActions(_ new: [Action]) {
        let changed = new.map(\.title) != actions.map(\.title)
        actions = new
        panel.ignoresMouseEvents = new.isEmpty
        guard changed else { return }
        buttons.forEach { $0.removeFromSuperview() }
        buttons = new.enumerated().map { index, action in
            let button = NSButton(title: action.title, target: self, action: #selector(buttonPressed(_:)))
            button.bezelStyle = .rounded
            button.controlSize = .mini
            button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .mini))
            button.tag = index
            button.refusesFirstResponder = true
            button.sizeToFit()
            panel.contentView?.addSubview(button)
            return button
        }
    }

    private func layoutButtons(width: CGFloat) {
        let spacing: CGFloat = 6
        let total = buttons.reduce(0) { $0 + $1.frame.width } + spacing * CGFloat(max(buttons.count - 1, 0))
        var x = (width - total) / 2
        for button in buttons {
            button.setFrameOrigin(NSPoint(x: x, y: (Self.actionRowHeight - button.frame.height) / 2 + 4))
            x += button.frame.width + spacing
        }
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        guard actions.indices.contains(sender.tag) else { return }
        actions[sender.tag].handler()
    }

    /// 少し出してから自動で消す。
    func flash(_ status: String, seconds: TimeInterval = 1.6) {
        show(status)
        let task = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: task)
    }

    func hide() {
        hideTask?.cancel()
        panel.orderOut(nil)
    }
}
