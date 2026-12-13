import Foundation

/// 直近の認識結果。新しいものが先頭。メモリ上にだけ保持する。
public struct History: Equatable {
    public private(set) var entries: [String] = []
    public let limit: Int

    public init(limit: Int = 10) {
        self.limit = max(1, limit)
    }

    public mutating func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        entries.insert(trimmed, at: 0)
        if entries.count > limit {
            entries.removeLast(entries.count - limit)
        }
    }

    /// メニューに出す 1 行の見出し。
    public static func menuTitle(for text: String, maxLength: Int = 40) -> String {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard oneLine.count > maxLength else { return oneLine }
        return oneLine.prefix(maxLength) + "…"
    }
}
