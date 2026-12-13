import AVFoundation
import KoeCore

/// マイク入力を取り込み、バッファを順に渡す。
final class Recorder {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var latestLevel: Float = 0

    /// 直近バッファの入力レベル（0...1）。
    var level: Float {
        lock.lock()
        defer { lock.unlock() }
        return latestLevel
    }

    static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// `onBuffer` は音声スレッドから呼ばれる。
    func start(onBuffer: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw KoeError("マイクを開けません（入力デバイスを確認してください）")
        }
        setLevel(0)

        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            onBuffer(buffer)
            guard let self, let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let chunk = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            let rms = (chunk.reduce(Float(0)) { $0 + $1 * $1 } / Float(chunk.count)).squareRoot()
            self.setLevel(AudioLevel.normalized(rms: rms))
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw KoeError("録音を開始できません: \(error.localizedDescription)")
        }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        setLevel(0)
    }

    private func setLevel(_ value: Float) {
        lock.lock()
        latestLevel = value
        lock.unlock()
    }
}

struct KoeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
