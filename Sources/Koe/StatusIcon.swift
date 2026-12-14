import AppKit

/// メニューバーに出すアイコン。アプリアイコンと同じく、k と e の間に波形を置く。
enum StatusIcon {
    enum State {
        case idle, recording, processing
    }

    /// メニューバーの明暗に合わせて色が変わるよう、テンプレート画像にする。
    static let image: NSImage = {
        let size = NSSize(width: 27, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let font = NSFont.systemFont(ofSize: 15, weight: .semibold)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
            let baseline: CGFloat = 4
            ("k" as NSString).draw(at: NSPoint(x: 0, y: baseline + font.descender), withAttributes: attributes)
            let e = "e" as NSString
            e.draw(at: NSPoint(x: size.width - e.size(withAttributes: attributes).width, y: baseline + font.descender), withAttributes: attributes)

            // 波形（x, 高さ）。文字の x ハイトの中央にそろえる
            NSColor.black.setFill()
            let middle = baseline + font.xHeight / 2
            for (x, height) in [(9.5, 4.0), (12.0, 9.0), (14.5, 13.0), (17.0, 7.0)] {
                NSBezierPath(roundedRect: NSRect(x: x, y: Double(middle) - height / 2, width: 1.6, height: height), xRadius: 0.8, yRadius: 0.8).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Koe"
        return image
    }()

    /// 録音中は赤、処理中は薄く表示して、状態を見分けられるようにする。
    static func apply(_ state: State, to button: NSStatusBarButton?) {
        guard let button else { return }
        button.image = image
        button.contentTintColor = state == .recording ? .systemRed : nil
        button.appearsDisabled = state == .processing
    }
}
