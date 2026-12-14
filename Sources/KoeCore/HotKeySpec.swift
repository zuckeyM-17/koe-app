import Foundation

/// グローバルホットキーの組み合わせ。修飾キーは Carbon の値で持つ。
public struct HotKeySpec: Codable, Equatable {
    public static let command = 0x0100
    public static let shift = 0x0200
    public static let option = 0x0800
    public static let control = 0x1000

    public var keyCode: Int
    public var modifiers: Int
    /// 表示用のキー名（"Space" や "K"）。
    public var keyLabel: String

    public init(keyCode: Int, modifiers: Int, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public static let defaultPlain = HotKeySpec(keyCode: 49, modifiers: control | option, keyLabel: "Space")
    public static let defaultMarkdown = HotKeySpec(keyCode: 49, modifiers: control | option | shift, keyLabel: "Space")

    /// ⌃ ⌥ ⌘ のどれかを含むこと。含まないと普通の文字入力を横取りしてしまう。
    /// F キーは文字を打たないので、単独でもよい。
    public var isValid: Bool {
        Self.functionKeys[keyCode] != nil || modifiers & (Self.control | Self.option | Self.command) != 0
    }

    public var displayString: String {
        var symbols = ""
        if modifiers & Self.control != 0 { symbols += "⌃" }
        if modifiers & Self.option != 0 { symbols += "⌥" }
        if modifiers & Self.shift != 0 { symbols += "⇧" }
        if modifiers & Self.command != 0 { symbols += "⌘" }
        return symbols + keyLabel
    }

    private static let functionKeys: [Int: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    private static let specialKeys: [Int: String] = functionKeys.merging([
        49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 117: "Forward Delete",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]) { first, _ in first }

    /// 設定画面で一覧から選べるキー。押しても取り込めない組み合わせを、手で指定するために使う。
    public static let selectableKeys: [(label: String, keyCode: Int)] = {
        let letters: [(String, Int)] = [
            ("A", 0), ("B", 11), ("C", 8), ("D", 2), ("E", 14), ("F", 3), ("G", 5), ("H", 4), ("I", 34),
            ("J", 38), ("K", 40), ("L", 37), ("M", 46), ("N", 45), ("O", 31), ("P", 35), ("Q", 12), ("R", 15),
            ("S", 1), ("T", 17), ("U", 32), ("V", 9), ("W", 13), ("X", 7), ("Y", 16), ("Z", 6),
        ]
        let functions = functionKeys.map { ($0.value, $0.key) }
            .sorted { Int($0.0.dropFirst())! < Int($1.0.dropFirst())! }
        return [("Space", 49), ("Return", 36), ("Tab", 48)] + letters + functions
    }()

    /// キーコードから表示名を作る。特殊キー以外は、押されたキーの文字を使う。
    public static func keyLabel(keyCode: Int, characters: String?) -> String {
        if let special = specialKeys[keyCode] { return special }
        let trimmed = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trimmed.isEmpty ? "Key \(keyCode)" : trimmed
    }
}
