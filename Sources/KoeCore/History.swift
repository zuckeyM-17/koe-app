import Foundation

public struct HistoryEntry: Codable, Equatable, Identifiable {
    public let id: UUID
    public let date: Date
    public let text: String

    public init(id: UUID = UUID(), date: Date, text: String) {
        self.id = id
        self.date = date
        self.text = text
    }
}

/// 認識結果の履歴。新しいものが先頭。
public struct History: Equatable {
    public private(set) var entries: [HistoryEntry]
    public let limit: Int

    public init(limit: Int = 100, entries: [HistoryEntry] = []) {
        self.limit = max(1, limit)
        self.entries = Array(entries.prefix(self.limit))
    }

    public mutating func add(_ text: String, date: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        entries.insert(HistoryEntry(date: date, text: trimmed), at: 0)
        if entries.count > limit {
            entries.removeLast(entries.count - limit)
        }
    }

    public mutating func remove(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    public mutating func removeAll() {
        entries = []
    }

    /// メニューに出す 1 行の見出し。
    public static func menuTitle(for text: String, maxLength: Int = 40) -> String {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard oneLine.count > maxLength else { return oneLine }
        return oneLine.prefix(maxLength) + "…"
    }
}
