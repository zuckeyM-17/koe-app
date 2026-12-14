import Foundation

/// 1 回の録音に対する認識の結末。
public enum RecognitionOutcome: Equatable {
    case text(String)
    case nothingHeard
    case failed(String)

    /// - Parameters:
    ///   - text: それまでに得られた書き起こし
    ///   - error: 認識器が返したエラーの説明（「音声なし」は含めない）
    ///   - timedOut: 最終結果を待ちきれずに打ち切ったか
    public static func resolve(text: String, error: String?, timedOut: Bool) -> RecognitionOutcome {
        // 途中まででも文字が取れていれば、エラーや時間切れより結果を優先する
        if !text.isEmpty { return .text(text) }
        if let error { return .failed("認識に失敗しました: \(error)") }
        if timedOut { return .failed("認識が時間内に終わりませんでした。もう一度試してください") }
        return .nothingHeard
    }

    /// 文字が得られず、控えた音声が残っているなら、認識をやり直す価値がある。
    public func shouldRetry(hasBacklog: Bool) -> Bool {
        if case .text = self { return false }
        return hasBacklog
    }
}
