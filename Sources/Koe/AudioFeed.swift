import AVFoundation
import Speech

/// マイクの音声を認識器へ流す窓口。
/// 認識が 1 文字も返さないまま終わった場合にやり直せるよう、最初の文字が出るまでの音声を控えておく。
final class AudioFeed: @unchecked Sendable {
    /// 控えておく音声の上限。これを超えて無言が続いたら、やり直しは諦めて捨てる。
    private static let maxBacklogSeconds: Double = 60

    private let request: SFSpeechAudioBufferRecognitionRequest
    private let lock = NSLock()
    private var backlog: [AVAudioPCMBuffer] = []
    private var backlogFrames: Double = 0
    private var isKeeping = true

    init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    /// 音声スレッドから呼ばれる。
    func append(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
        lock.lock()
        defer { lock.unlock() }
        // 録音側はバッファを使い回すので、控えは複製で持つ
        guard isKeeping, let copy = Self.copy(buffer) else { return }
        backlog.append(copy)
        backlogFrames += Double(buffer.frameLength)
        if backlogFrames > buffer.format.sampleRate * Self.maxBacklogSeconds {
            isKeeping = false
            backlog = []
        }
    }

    /// 文字が出はじめたら控えは不要になる。
    func discardBacklog() {
        lock.lock()
        isKeeping = false
        backlog = []
        lock.unlock()
    }

    /// 控えを取り出し、以後は控えない。
    func takeBacklog() -> [AVAudioPCMBuffer] {
        lock.lock()
        defer { lock.unlock() }
        isKeeping = false
        let result = backlog
        backlog = []
        return result
    }

    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength)
        else { return nil }
        copy.frameLength = buffer.frameLength
        let source = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffer.audioBufferList))
        let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (from, to) in zip(source, destination) {
            guard let fromData = from.mData, let toData = to.mData else { return nil }
            memcpy(toData, fromData, Int(min(from.mDataByteSize, to.mDataByteSize)))
        }
        return copy
    }
}
