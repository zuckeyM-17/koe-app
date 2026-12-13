import Foundation

/// 音声認識の途中結果をつないで、録音全体の書き起こしにする。
///
/// Apple の認識は、間が空くとそこまでを 1 区間として確定し、次の結果を空から始めることがある。
/// 一方で全体を毎回返してくることもあるので、どちらでも重複や欠落が出ないようにする。
public struct TranscriptAccumulator: Equatable {
    private var committed: [String] = []
    private var current = ""

    public init() {}

    public var text: String {
        (committed.joined() + current).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// - Parameters:
    ///   - text: 認識器が返した最新の文字列
    ///   - endsSegment: この結果で区間が確定したか
    public mutating func update(text: String, endsSegment: Bool) {
        // 確定済みの分を含んだ全体が返ってきた場合は、それを正として置き換える
        let prefix = committed.joined()
        if !prefix.isEmpty, text.count > prefix.count, text.hasPrefix(prefix) {
            committed = []
        }

        guard endsSegment else {
            current = text
            return
        }
        // 確定直後に同じ内容がもう一度届くことがある（最終結果の通知）
        let isRepeat = current.isEmpty && committed.last == text
        if !isRepeat, !text.isEmpty {
            committed.append(text)
        }
        current = ""
    }
}
