import AVFoundation
import KoeCore

/// マイク入力を 16kHz・モノラル・Float32 で溜める。
final class Recorder {
    static let sampleRate: Double = 16000

    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var samples: [Float] = []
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

    func start() throws {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0,
              let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        else {
            throw KoeError("マイクを開けません（入力デバイスを確認してください）")
        }

        lock.lock()
        samples = []
        latestLevel = 0
        lock.unlock()

        let ratio = Self.sampleRate / inputFormat.sampleRate
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
            guard let self, let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

            var fed = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, let channel = converted.floatChannelData?[0] else { return }

            let chunk = UnsafeBufferPointer(start: channel, count: Int(converted.frameLength))
            guard !chunk.isEmpty else { return }
            let rms = (chunk.reduce(Float(0)) { $0 + $1 * $1 } / Float(chunk.count)).squareRoot()

            self.lock.lock()
            self.samples.append(contentsOf: chunk)
            self.latestLevel = AudioLevel.normalized(rms: rms)
            self.lock.unlock()
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw KoeError("録音を開始できません: \(error.localizedDescription)")
        }
    }

    /// 録音を止めて、溜めた音声を返す。
    func stop() -> [Float] {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.lock()
        defer { lock.unlock() }
        let result = samples
        samples = []
        latestLevel = 0
        return result
    }
}

struct KoeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
