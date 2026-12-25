import Foundation

/// Markdown まとめで、標準の整え方の代わりに使う指示。設定画面で登録する。
public struct MarkdownPreset: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var instructions: String

    public init(id: UUID = UUID(), name: String, instructions: String) {
        self.id = id
        self.name = name
        self.instructions = instructions
    }

    /// 一覧に出す名前。空なら代わりの表示にする。
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "（名前なし）" : trimmed
    }
}

/// 上下キーで 1 つを選ぶ一覧の、選択位置。端まで行くと反対側へ回る。
public struct ChoiceCursor: Equatable {
    public let count: Int
    public private(set) var index: Int

    public init(count: Int, index: Int = 0) {
        self.count = max(1, count)
        self.index = min(max(0, index), self.count - 1)
    }

    public mutating func moveUp() {
        index = (index - 1 + count) % count
    }

    public mutating func moveDown() {
        index = (index + 1) % count
    }

    /// 一覧の本文。選んでいる行に印を付ける。
    public static func listText(_ titles: [String], selected: Int) -> String {
        titles.enumerated()
            .map { ($0.offset == selected ? "▸ " : "   ") + $0.element }
            .joined(separator: "\n")
    }
}
