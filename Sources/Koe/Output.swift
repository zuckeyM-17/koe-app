import AppKit
import ApplicationServices
import Carbon.HIToolbox
import KoeCore

/// 認識結果をクリップボードに入れ、可能ならカーソル位置に貼り付ける。
@MainActor
enum Paster {
    static var canPaste: Bool { AXIsProcessTrusted() }

    /// アクセシビリティ権限がなければ、システムの許可ダイアログを出す。
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// ⌘V を送る。権限がなければ何もせず false。
    @discardableResult
    static func paste() -> Bool {
        guard canPaste else { return false }
        let source = CGEventSource(stateID: .combinedSessionState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: keyDown)
            event?.flags = .maskCommand // ホットキーの修飾キーが押されたままでも ⌘V として送る
            event?.post(tap: .cghidEventTap)
        }
        return true
    }
}

/// 書き起こしを claude CLI に渡して Markdown に整理する。
enum MarkdownFormatter {
    static func format(transcript: String, terms: [String], instructions: String? = nil) async throws -> String {
        let home = NSHomeDirectory()
        guard let executable = ClaudeCLI.candidatePaths(home: home).first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw KoeError("claude コマンドが見つかりません")
        }
        let arguments = ClaudeCLI.arguments(systemPrompt: MarkdownPrompt.system(terms: terms, instructions: instructions))
        let input = Data(MarkdownPrompt.user(transcript: transcript).utf8)

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: executable)
                    process.arguments = arguments
                    // プロジェクトの CLAUDE.md などを拾わないよう、空の作業場所で動かす
                    process.currentDirectoryURL = FileManager.default.temporaryDirectory
                    let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
                    process.standardInput = stdin
                    process.standardOutput = stdout
                    process.standardError = stderr
                    try process.run()

                    let timeout = DispatchWorkItem { process.terminate() }
                    DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: timeout)

                    stdin.fileHandleForWriting.write(input)
                    try? stdin.fileHandleForWriting.close()
                    let output = stdout.fileHandleForReading.readDataToEndOfFile()
                    let errors = stderr.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    timeout.cancel()

                    let text = MarkdownPrompt.clean(String(decoding: output, as: UTF8.self))
                    guard process.terminationStatus == 0, !text.isEmpty else {
                        let detail = String(decoding: errors.isEmpty ? output : errors, as: UTF8.self)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        throw KoeError(detail.isEmpty ? "claude が結果を返しませんでした" : String(detail.prefix(120)))
                    }
                    continuation.resume(returning: text)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
