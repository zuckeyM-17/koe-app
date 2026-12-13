import KoeCore
import Speech

/// macOS 標準の音声認識で、録音しながら文字に起こす。
/// 音声を外に出さないよう、Mac 内で処理するオンデバイス認識に限定する。
@MainActor
final class Transcriber {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var accumulator = TranscriptAccumulator()
    private var onPartial: ((String) -> Void)?
    private var session = 0 // 古い録音のコールバックを無視するための通し番号
    private var isFinished = true
    private var finishContinuation: CheckedContinuation<Void, Never>?

    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    /// 認識を始められない場合に、その理由を返す。
    var unavailableReason: String? {
        let status = SFSpeechRecognizer.authorizationStatus()
        if status == .denied || status == .restricted {
            return "音声認識が許可されていません（システム設定 > プライバシーとセキュリティ > 音声認識）"
        }
        guard let recognizer else { return "日本語の音声認識を利用できません" }
        guard recognizer.supportsOnDeviceRecognition else {
            return "日本語を Mac 内で認識できません（システム設定 > キーボード > 音声入力 で日本語を追加してみてください）"
        }
        guard recognizer.isAvailable else { return "音声認識が一時的に利用できません" }
        return nil
    }

    /// 認識を開始し、音声バッファの渡し先を返す。途中結果は `onPartial` に届く。
    func start(terms: [String], onPartial: @escaping (String) -> Void) throws -> SFSpeechAudioBufferRecognitionRequest {
        guard let recognizer else { throw KoeError("日本語の音声認識を利用できません") }
        cancel()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = terms // 辞書の語を優先させるヒント

        let current = session
        accumulator = TranscriptAccumulator()
        isFinished = false
        self.onPartial = onPartial
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            let endsSegment = isFinal || result?.speechRecognitionMetadata != nil
            let isDone = isFinal || error != nil
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.handle(session: current, text: text, endsSegment: endsSegment, isDone: isDone)
                }
            }
        }
        return request
    }

    /// 音声の終わりを伝え、確定した書き起こしを返す。
    func finish() async -> String {
        request?.endAudio()
        if !isFinished {
            let current = session
            await withCheckedContinuation { continuation in
                finishContinuation = continuation
                // 最終結果が届かない場合に備え、途中結果で打ち切る
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    MainActor.assumeIsolated {
                        if self?.session == current { self?.complete() }
                    }
                }
            }
        }
        let text = accumulator.text
        cancel()
        return text
    }

    private func handle(session: Int, text: String?, endsSegment: Bool, isDone: Bool) {
        guard session == self.session else { return }
        if let text {
            accumulator.update(text: text, endsSegment: endsSegment)
            onPartial?(accumulator.text)
        }
        if isDone { complete() }
    }

    private func complete() {
        isFinished = true
        finishContinuation?.resume()
        finishContinuation = nil
    }

    /// 進行中の認識を捨てる。
    func cancel() {
        session += 1
        task?.cancel()
        task = nil
        request = nil
        onPartial = nil
        complete()
    }
}
