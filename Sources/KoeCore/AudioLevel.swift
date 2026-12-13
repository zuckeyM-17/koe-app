import Foundation

/// 録音中の入力レベル表示。
public enum AudioLevel {
    /// RMS（0...1）を -50dB〜-10dB の範囲で 0...1 に正規化する。
    public static func normalized(rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return min(1, max(0, (db + 50) / 40))
    }

    public static func meter(level: Float, width: Int = 8) -> String {
        let filled = Int((min(1, max(0, level)) * Float(width)).rounded())
        return String(repeating: "▮", count: filled) + String(repeating: "▯", count: width - filled)
    }
}
