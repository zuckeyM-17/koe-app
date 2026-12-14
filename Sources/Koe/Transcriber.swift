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
    private var errorMessage: String?
    private var warmUpTask: SFSpeechRecognitionTask?
    private var terms: [String] = []
    private var feed: AudioFeed?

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

    /// 無音を短く流して、認識モデルを先に読み込ませる。
    /// 最初の認識だけ準備に数秒かかり、最終結果の待ち時間に間に合わないことがあるため。
    func warmUp() {
        guard unavailableReason == nil, let recognizer, task == nil, warmUpTask == nil,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000)
        else { return }
        silence.frameLength = silence.frameCapacity // 中身は 0 で初期化されている

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.append(silence)
        request.endAudio()
        warmUpTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard result?.isFinal == true || error != nil else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.warmUpTask = nil }
            }
        }
    }

    /// 認識を開始し、音声バッファの渡し先を返す。途中結果は `onPartial` に届く。
    func start(terms: [String], onPartial: @escaping (String) -> Void) throws -> AudioFeed {
        guard recognizer != nil else { throw KoeError("日本語の音声認識を利用できません") }
        cancel()
        warmUpTask?.cancel()
        warmUpTask = nil

        self.terms = terms
        self.onPartial = onPartial
        let feed = AudioFeed(request: beginTask())
        self.feed = feed
        return feed
    }

    private func beginTask() -> SFSpeechAudioBufferRecognitionRequest {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = terms // 辞書の語を優先させるヒント

        task?.cancel()
        session += 1
        let current = session
        accumulator = TranscriptAccumulator()
        isFinished = false
        errorMessage = nil
        self.request = request
        task = recognizer?.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            let endsSegment = isFinal || result?.speechRecognitionMetadata != nil
            let isDone = isFinal || error != nil
            if let error = error as NSError? {
                NSLog("Koe: 認識エラー %@ %ld %@", error.domain, error.code, error.localizedDescription)
            }
            let message = error.flatMap { Self.isNoSpeech($0) ? nil : $0.localizedDescription }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.handle(session: current, text: text, endsSegment: endsSegment, isDone: isDone, error: message)
                }
            }
        }
        return request
    }

    /// 音声の終わりを伝え、認識の結末を返す。
    func finish() async -> RecognitionOutcome {
        request?.endAudio()
        var outcome = await waitForOutcome()

        // 起動直後などに、音声は録れているのに 1 文字も返らないことがある。控えた音声で 1 度だけやり直す
        let backlog = feed?.takeBacklog() ?? []
        if outcome.shouldRetry(hasBacklog: !backlog.isEmpty) {
            NSLog("Koe: 文字が得られなかったため、控えた音声で認識をやり直します")
            let retry = beginTask()
            backlog.forEach(retry.append)
            retry.endAudio()
            outcome = await waitForOutcome()
        }
        cancel()
        return outcome
    }

    private func waitForOutcome() async -> RecognitionOutcome {
        var timedOut = false
        if !isFinished {
            let current = session
            await withCheckedContinuation { continuation in
                finishContinuation = continuation
                // 最終結果が届かない場合に備え、途中結果で打ち切る
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.session == current, !self.isFinished else { return }
                        timedOut = true
                        self.complete()
                    }
                }
            }
        }
        return RecognitionOutcome.resolve(text: accumulator.text, error: errorMessage, timedOut: timedOut)
    }

    /// 話し声が含まれていなかったことを示すエラーか。
    private nonisolated static func isNoSpeech(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == "kAFAssistantErrorDomain" && error.code == 1110
    }

    private func handle(session: Int, text: String?, endsSegment: Bool, isDone: Bool, error: String?) {
        guard session == self.session else { return }
        if let error { errorMessage = error }
        if let text {
            accumulator.update(text: text, endsSegment: endsSegment)
            if !accumulator.text.isEmpty { feed?.discardBacklog() }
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
        feed = nil
        onPartial = nil
        complete()
    }
}
