import Foundation

/// 話した言葉のうち、編集の指示として扱うものを置き換える。
public enum VoiceCommands {
    /// 「改行」→ 改行、「新しい段落」→ 空行。
    ///
    /// 「改行コード」「改行を入れる」のように文の一部として話した「改行」は残す。
    /// 後ろに続く言葉で判定するだけなので、完全には見分けられない。
    public static func apply(to text: String) -> String {
        var result = text
        for (pattern, replacement) in rules {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return result
    }

    // 指示の前の読点と空白、後ろの句読点と空白は一緒に取り除く。前の「。」は文の終わりなので残す
    private static let leading = "[、，,\\s]*"
    private static let trailing = "[、。，,．.\\s]*"
    private static let partOfSentence = "(?!コード|する|し|さ|を|が|は|の|に|位置|文字|幅)"

    private static let rules: [(String, String)] = [
        ("\(leading)新しい段落\(trailing)", "\n\n"),
        ("\(leading)改行\(partOfSentence)\(trailing)", "\n"),
    ]
}
