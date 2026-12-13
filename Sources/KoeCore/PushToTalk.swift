import Foundation

/// ホットキーの押下・解放から録音の開始・終了を決める状態機械。
/// 長押しは「離したら終了」、短く押すと「もう一度押すまで録音を続ける」。
public struct PushToTalk: Equatable {
    public enum Action: Equatable {
        case start
        case stop
        case none
    }

    private enum State: Equatable {
        case idle
        case holding(since: TimeInterval)
        case locked
    }

    private var state: State = .idle
    public let tapThreshold: TimeInterval

    public init(tapThreshold: TimeInterval = 0.35) {
        self.tapThreshold = tapThreshold
    }

    public var isRecording: Bool { state != .idle }

    public mutating func keyDown(at time: TimeInterval) -> Action {
        switch state {
        case .idle:
            state = .holding(since: time)
            return .start
        case .holding:
            return .none // キーリピート
        case .locked:
            state = .idle
            return .stop
        }
    }

    public mutating func keyUp(at time: TimeInterval) -> Action {
        guard case let .holding(since) = state else { return .none }
        if time - since < tapThreshold {
            state = .locked
            return .none
        }
        state = .idle
        return .stop
    }

    /// 録音を開始できなかった・外部要因で打ち切ったときに呼ぶ。
    public mutating func reset() {
        state = .idle
    }
}
