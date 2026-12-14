import Foundation

/// 録音を始めてから、話してよい状態になったかの判定。
///
/// Bluetooth のヘッドセットは、マイクを使い始めた直後に通話用の接続へ切り替わり、その間の音は録れない。
/// 切り替わりが済むまでは「準備中」と見せたいので、音が届いているだけでは準備完了としない。
public enum InputReadiness {
    /// 切り替わりを待つ上限。すでに通話用の接続になっていて切り替わりが起きない場合は、これで準備完了とする。
    public static let settleSeconds: Double = 1.0

    /// - Parameters:
    ///   - hasAudio: 今の取り込みで音声が届いたか
    ///   - expectsSwitch: 開始直後に接続が切り替わる種類の入力（Bluetooth）か
    ///   - hasSwitched: 切り替わりを受けて取り込みをやり直したか
    ///   - elapsed: 録音開始からの秒数
    public static func isReady(hasAudio: Bool, expectsSwitch: Bool, hasSwitched: Bool, elapsed: Double) -> Bool {
        guard hasAudio else { return false }
        if !expectsSwitch || hasSwitched { return true }
        return elapsed >= settleSeconds
    }
}
