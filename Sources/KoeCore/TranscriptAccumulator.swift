import Foundation

/// 音声認識の途中結果をつないで、録音全体の書き起こしにする。
///
/// Apple の認識は、間が空くとそこまでを 1 区間として確定し、次の結果を空から始めることがある。
/// 一方で全体を毎回返してくることもあるので、どちらでも重複や欠落が出ないようにする。
public struct TranscriptAccumulator: Equatable {
    private var committed: [String] = []
    private var current = ""

    public init() {}

    /// 前後の空白は落とすが、末尾の改行は残す。
    /// 認識器は「改行」という発話を改行文字にして返すことがあり、削ると改行した直後にそれが見えなくなる。
    public var text: String {
        let joined = committed.joined() + current
        let start = joined.firstIndex { !$0.isWhitespace } ?? joined.endIndex
        let end = joined.lastIndex { !$0.isWhitespace || $0.isNewline }.map { joined.index(after: $0) } ?? start
        return start < end ? String(joined[start..<end]) : ""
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

        // 間が空くと、区間の確定を知らせないまま、次の結果を空から始めることがある。
        // そのまま置き換えるとそれまでの文が消えるので、仕切り直しと判断したら確定に回す
        if Self.looksLikeRestart(from: current, to: text) {
            committed.append(current)
            current = ""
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

    /// 認識の言い直しは、書き出しを保ったまま伸び縮みする。
    /// ある程度の長さがあった文が、書き出しの違う半分以下の文に変わったら、新しい区間の始まりと見なす。
    static func looksLikeRestart(from previous: String, to next: String) -> Bool {
        guard previous.count >= 8, !next.isEmpty, next.count * 2 <= previous.count else { return false }
        return previous.first != next.first
    }
}
