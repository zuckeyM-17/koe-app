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

    /// Whisper に事前文脈（initial_prompt）として渡すヒント。辞書が空なら nil。
    public var whisperPrompt: String? {
        terms.isEmpty ? nil : terms.joined(separator: "、")
    }

    public static let template = """
    # Koe の辞書: 認識させたい固有名詞や専門用語を 1 行に 1 語ずつ書きます。
    # `#` から行末まではコメントです。保存すると次の録音から反映されます。

    """
}
