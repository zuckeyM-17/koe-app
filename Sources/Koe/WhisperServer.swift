import Foundation
import KoeCore

/// mlx-whisper を載せた Python プロセスを常駐させ、音声を渡して文字起こしを受け取る。
/// 毎回起動するとモデル読み込みで数秒かかるため、起動時に 1 度だけ読み込む。
@MainActor
final class WhisperServer {
    enum State: Equatable {
        case starting
        case ready
        case failed(String)
    }

    private(set) var state: State = .starting {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    var onStateChange: ((State) -> Void)?

    private var process: Process?
    private var stdin: FileHandle?
    private var stdoutBuffer = Data()
    private var stderrTail = ""
    private var pending: CheckedContinuation<String, Error>?

    func start(supportDirectory: URL) {
        let python = WhisperProtocol.pythonPath(home: NSHomeDirectory())
        guard FileManager.default.isExecutableFile(atPath: python) else {
            state = .failed("mlx-whisper が見つかりません。ターミナルで uv tool install mlx-whisper を実行してください")
            return
        }

        let script = supportDirectory.appendingPathComponent("whisper_server.py")
        do {
            try WhisperProtocol.serverScript.write(to: script, atomically: true, encoding: .utf8)
        } catch {
            state = .failed("常駐スクリプトを書き出せません: \(error.localizedDescription)")
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-u", script.path, WhisperProtocol.defaultModel]
        var environment = ProcessInfo.processInfo.environment
        environment["HF_HUB_OFFLINE"] = "1" // モデルはキャッシュ済みの前提。起動のたびに通信しない
        process.environment = environment

        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.consume(data) } }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.stderrTail = String((self.stderrTail + text).suffix(2000))
                }
            }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.didTerminate() } }
        }

        do {
            try process.run()
        } catch {
            state = .failed("Whisper を起動できません: \(error.localizedDescription)")
            return
        }
        self.process = process
        self.stdin = input.fileHandleForWriting
        state = .starting
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
    }

    func transcribe(samples: [Float], prompt: String?) async throws -> String {
        guard state == .ready, let stdin else { throw KoeError("Whisper の準備ができていません") }
        guard pending == nil else { throw KoeError("前の認識がまだ終わっていません") }

        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("koe-\(UUID().uuidString).f32")
        try samples.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: audio)
        defer { try? FileManager.default.removeItem(at: audio) }

        let request = try WhisperProtocol.request(audioPath: audio.path, prompt: prompt)
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            do {
                try stdin.write(contentsOf: request)
            } catch {
                pending = nil
                continuation.resume(throwing: KoeError("Whisper に音声を渡せません: \(error.localizedDescription)"))
            }
        }
    }

    private func consume(_ data: Data) {
        stdoutBuffer.append(data)
        while let newline = stdoutBuffer.firstIndex(of: 0x0A) {
            let line = String(decoding: stdoutBuffer[stdoutBuffer.startIndex..<newline], as: UTF8.self)
            stdoutBuffer.removeSubrange(stdoutBuffer.startIndex...newline)
            guard let reply = WhisperProtocol.parse(line: line) else { continue }
            handle(reply)
        }
    }

    private func handle(_ reply: WhisperProtocol.Reply) {
        switch reply {
        case .ready:
            state = .ready
        case let .text(text):
            pending?.resume(returning: text)
            pending = nil
        case let .error(message):
            if let pending {
                pending.resume(throwing: KoeError(message))
                self.pending = nil
            } else {
                state = .failed(message) // 起動時（モデル読み込み）の失敗
            }
        }
    }

    private func didTerminate() {
        process = nil
        stdin = nil
        pending?.resume(throwing: KoeError("Whisper が終了しました"))
        pending = nil
        if case .failed = state { return }
        let lastLine = stderrTail.split(whereSeparator: \.isNewline).last.map(String.init) ?? "原因不明"
        state = .failed("Whisper が終了しました: \(lastLine)")
    }
}
