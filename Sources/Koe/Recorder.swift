import AVFoundation
import CoreAudio
import KoeCore

/// マイク入力を取り込み、バッファを順に渡す。
final class Recorder {
    /// 入力の構成が変わると、使い回したエンジンは古い形式を覚えたままになり、取り込みの開始で落ちる。
    /// そのため、取り込みを始めるたびに作り直す
    private var engine = AVAudioEngine()
    private let lock = NSLock()
    private var latestLevel: Float = 0
    private var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    private var deliveryFormat: AVAudioFormat? // 録音開始時の形式。認識器には最後までこの形式で渡す
    private var observer: NSObjectProtocol?
    private var restartCount = 0
    private static let maxRestarts = 5
    private var hasAudio = false // 今の取り込みで音声が届いたか。lock で守る
    private var isBluetooth = false
    private var startedAt: TimeInterval = 0

    /// 話してよい状態か。マイクが動き出す前や、ヘッドセットの接続が切り替わっている間は false。
    var isReady: Bool {
        lock.lock()
        let hasAudio = self.hasAudio
        lock.unlock()
        return InputReadiness.isReady(
            hasAudio: hasAudio,
            expectsSwitch: isBluetooth,
            hasSwitched: restartCount > 0,
            elapsed: ProcessInfo.processInfo.systemUptime - startedAt
        )
    }

    /// 直近バッファの入力レベル（0...1）。
    var level: Float {
        lock.lock()
        defer { lock.unlock() }
        return latestLevel
    }

    /// 取り込みに使っているマイクの名前。録音していない間は nil。
    private(set) var inputDeviceName: String?

    static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// `onBuffer` は音声スレッドから呼ばれる。
    func start(onBuffer: @escaping (AVAudioPCMBuffer) -> Void) throws {
        setLevel(0)
        self.onBuffer = onBuffer
        deliveryFormat = nil
        restartCount = 0
        startedAt = ProcessInfo.processInfo.systemUptime

        do {
            try startEngine()
        } catch {
            stop()
            throw KoeError("録音を開始できません: \(error.localizedDescription)")
        }
    }

    func stop() {
        onBuffer = nil
        deliveryFormat = nil
        inputDeviceName = nil
        tearDownEngine()
        setLevel(0)
    }

    private func tearDownEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// 今の入力の形式で取り込みを始める。形式が録音開始時と違えば、開始時の形式に変換して渡す。
    private func startEngine() throws {
        guard let onBuffer else { return }
        setHasAudio(false)
        // マイクが 1 つもないと、エンジンは実在しない形式を返し、取り込みの開始で例外を投げる。
        // Swift では受け止められず「準備中…」のまま固まるので、先に確かめる
        guard let device = Self.defaultInputDevice() else {
            throw KoeError("マイクが見つかりません。マイクをつないでください")
        }
        engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let hardwareFormat = input.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              hardwareFormat.sampleRate > 0, hardwareFormat.channelCount > 0
        else {
            throw KoeError("マイクを開けません（入力デバイスを確認してください）")
        }
        let deliveryFormat = self.deliveryFormat ?? format
        self.deliveryFormat = deliveryFormat

        // Bluetooth のヘッドセットは、録音を始めた直後に通話用の接続へ切り替わる。
        // そのとき録音が黙って止まるので、知らせを受けて取り込みをやり直す
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.restartAfterConfigurationChange()
        }
        let converter = format == deliveryFormat ? nil : AVAudioConverter(from: format, to: deliveryFormat)

        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let delivered = converter.map({ Self.convert(buffer, with: $0, to: deliveryFormat) }) ?? buffer else { return }
            onBuffer(delivered)
            self?.setHasAudio(true)
            guard let self, let channel = delivered.floatChannelData?[0], delivered.frameLength > 0 else { return }
            let chunk = UnsafeBufferPointer(start: channel, count: Int(delivered.frameLength))
            let rms = (chunk.reduce(Float(0)) { $0 + $1 * $1 } / Float(chunk.count)).squareRoot()
            self.setLevel(AudioLevel.normalized(rms: rms))
        }
        engine.prepare()
        try engine.start()
        inputDeviceName = device.name
        isBluetooth = device.isBluetooth
    }

    /// Mac の既定の入力デバイスの名前と、Bluetooth でつながっているか。
    private static func defaultInputDevice() -> (name: String?, isBluetooth: Bool)? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown
        else { return nil }

        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioObjectPropertyName
        let hasName = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr

        var transport: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyTransportType
        let hasTransport = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr
        let isBluetooth = hasTransport
            && (transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE)

        return (hasName ? name?.takeRetainedValue() as String? : nil, isBluetooth)
    }

    private func setHasAudio(_ value: Bool) {
        lock.lock()
        hasAudio = value
        lock.unlock()
    }

    private func restartAfterConfigurationChange() {
        guard onBuffer != nil else { return }
        restartCount += 1
        guard restartCount <= Self.maxRestarts else {
            NSLog("Koe: 入力の切り替わりが続くため、取り込みのやり直しを諦めます")
            return
        }
        tearDownEngine()
        do {
            try startEngine()
            NSLog("Koe: 入力が切り替わったため、取り込みをやり直しました（%ld 回目）", restartCount)
        } catch {
            NSLog("Koe: 入力が切り替わったあと、取り込みをやり直せません %@", error.localizedDescription)
        }
    }

    private static func convert(
        _ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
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
