import Foundation

/// ホットキーを押すたびに、録音の開始と終了を切り替える。
public struct RecordToggle: Equatable {
    public enum Action: Equatable {
        case start
        case stop
        case none
    }

    public private(set) var isRecording = false
    private var isKeyDown = false

    public init() {}

    public mutating func keyDown() -> Action {
        // 押しっぱなしで押下が繰り返し届いても、1 回の操作として扱う
        guard !isKeyDown else { return .none }
        isKeyDown = true
        isRecording.toggle()
        return isRecording ? .start : .stop
    }

    public mutating func keyUp() {
        isKeyDown = false
    }

    /// 録音を開始できなかった・取りやめたときに呼ぶ。
    public mutating func reset() {
        isRecording = false
    }
}
