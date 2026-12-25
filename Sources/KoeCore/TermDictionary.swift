import Foundation

/// 辞書の 1 語。読みは、表記から読み方を推測しにくい語にだけ添える。
public struct Term: Equatable, Hashable {
    public let text: String
    public let reading: String?

    public init(text: String, reading: String? = nil) {
        self.text = text
        self.reading = reading?.isEmpty == true ? nil : reading
    }

    /// 辞書ファイルの 1 行を読む。`表記` または `表記 | 読み`。`#` 以降はコメント。語がなければ nil。
    public init?(line: String) {
        let body = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let flat = body.split(whereSeparator: \.isNewline).joined(separator: " ")
        let parts = flat.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: Self.isSeparator)
        let text = (parts.first ?? "").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        self.init(text: text, reading: parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : nil)
    }

    /// 辞書ファイルに書き出す 1 行。
    public var line: String {
        reading.map { "\(text) | \($0)" } ?? text
    }

    /// 日本語入力のまま打った全角の縦線も区切りとして受け付ける。
    private static func isSeparator(_ character: Character) -> Bool {
        character == "|" || character == "｜"
    }
}

/// 固有名詞などの個人辞書。1 行 1 語、`#` 以降はコメント。
public struct TermDictionary: Equatable {
    public let entries: [Term]

    /// 表記だけの一覧。音声認識のヒントには読みを渡せないので、こちらを使う。
    public var terms: [String] {
        entries.map(\.text)
    }

    public init(entries: [Term]) {
        self.entries = entries
    }

    public init(terms: [String]) {
        entries = terms.map { Term(text: $0) }
    }

    public init(text: String) {
        var seen = Set<String>()
        var result: [Term] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if let term = Term(line: String(line)), seen.insert(term.text).inserted {
                result.append(term)
            }
        }
        entries = result
    }

    /// 語を末尾に足す。空は足さない。`term` に `表記 | 読み` と書いてもよい。
    /// すでにある語は足さず、読みが指定されていればその読みに改める。
    public func adding(_ term: String, reading: String = "") -> TermDictionary {
        guard let parsed = Term(line: term) else { return self }
        let new = Term(text: parsed.text, reading: Term(line: reading)?.text ?? parsed.reading)
        guard let index = entries.firstIndex(where: { $0.text == new.text }) else {
            return TermDictionary(entries: entries + [new])
        }
        guard new.reading != nil, entries[index] != new else { return self }
        var updated = entries
        updated[index] = new
        return TermDictionary(entries: updated)
    }

    public func removing(_ term: String) -> TermDictionary {
        TermDictionary(entries: entries.filter { $0.text != term })
    }

    /// 辞書ファイルに書き出す内容。
    public var fileText: String {
        Self.template + entries.map { $0.line + "\n" }.joined()
    }

    public static let template = """
    # Koe の辞書: 認識させたい固有名詞や専門用語を 1 行に 1 語ずつ書きます。
    # 読み方が表記から分かりにくい語は「表記 | 読み」と書けます（例: duvel | デュベル）。読みは Markdown への整理で使います。
    # `#` から行末まではコメントです。設定画面から編集すると、このファイルは書き直されます。

    """
}
