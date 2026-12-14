import Foundation

/// 固有名詞などの個人辞書。1 行 1 語、`#` 以降はコメント。
public struct TermDictionary: Equatable {
    public let terms: [String]

    public init(terms: [String]) {
        self.terms = terms
    }

    public init(text: String) {
        var seen = Set<String>()
        var result: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let body = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let term = body.trimmingCharacters(in: .whitespaces)
            if !term.isEmpty, seen.insert(term).inserted {
                result.append(term)
            }
        }
        terms = result
    }

    /// 語を末尾に足す。空・重複は足さない。`#` 以降はコメント扱いになるので取り除く。
    public func adding(_ term: String) -> TermDictionary {
        let body = term.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let cleaned = body.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, !terms.contains(cleaned) else { return self }
        return TermDictionary(terms: terms + [cleaned])
    }

    public func removing(_ term: String) -> TermDictionary {
        TermDictionary(terms: terms.filter { $0 != term })
    }

    /// 辞書ファイルに書き出す内容。
    public var fileText: String {
        Self.template + terms.map { $0 + "\n" }.joined()
    }

    public static let template = """
    # Koe の辞書: 認識させたい固有名詞や専門用語を 1 行に 1 語ずつ書きます。
    # `#` から行末まではコメントです。設定画面から編集すると、このファイルは書き直されます。

    """
}
