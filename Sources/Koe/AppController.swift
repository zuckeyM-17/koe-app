import AppKit
import AVFoundation
import Carbon.HIToolbox
import KoeCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    enum Mode {
        case plain    // 書き起こしをそのまま貼り付ける
        case markdown // LLM で Markdown に整理してから貼り付ける

        var hotKeyLabel: String { self == .plain ? "⌃⌥Space" : "⌃⌥⇧Space" }
        var title: String { self == .plain ? "音声入力" : "Markdown まとめ" }
    }

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let hud = HUD()
    private let recorder = Recorder()
    private let whisper = WhisperServer()

    private var pushToTalk = PushToTalk()
    private var activeMode: Mode = .plain
    private var isProcessing = false
    private var history = History()
    private var levelTimer: Timer?
    private var unregisteredHotKeys: [Mode] = []

    private let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Koe", isDirectory: true)
    private var dictionaryURL: URL { supportDirectory.appendingPathComponent("dictionary.txt") }

    // MARK: - 起動と終了

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: dictionaryURL.path) {
            try? TermDictionary.template.write(to: dictionaryURL, atomically: true, encoding: .utf8)
        }

        menu.delegate = self
        statusItem.menu = menu
        setIcon("mic")

        whisper.onStateChange = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready: self.hud.flash("Koe の準備ができました（\(Mode.plain.hotKeyLabel) で音声入力）", seconds: 2.5)
            case let .failed(message): self.hud.flash(message, seconds: 6)
            case .starting: break
            }
        }
        whisper.start(supportDirectory: supportDirectory)

        registerHotKey(.plain, id: 1, modifiers: controlKey | optionKey)
        registerHotKey(.markdown, id: 2, modifiers: controlKey | optionKey | shiftKey)

        Paster.requestAccessibility()
        Task { _ = await Recorder.requestPermission() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        whisper.stop()
    }

    private func registerHotKey(_ mode: Mode, id: UInt32, modifiers: Int) {
        let registered = HotKeys.shared.register(id: id, keyCode: kVK_Space, modifiers: modifiers) { [weak self] pressed in
            self?.handleHotKey(mode, pressed: pressed)
        }
        if !registered { unregisteredHotKeys.append(mode) }
    }

    // MARK: - ホットキー

    private func handleHotKey(_ mode: Mode, pressed: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        // 録音中は、録音を始めたほうのキーだけを受け付ける
        if pushToTalk.isRecording, mode != activeMode { return }

        let action = pressed ? pushToTalk.keyDown(at: now) : pushToTalk.keyUp(at: now)
        switch action {
        case .start: beginRecording(mode)
        case .stop: finishRecording()
        case .none: break
        }
    }

    private func beginRecording(_ mode: Mode) {
        if let reason = reasonRecordingIsUnavailable() {
            pushToTalk.reset()
            hud.flash(reason, seconds: 3)
            return
        }
        do {
            try recorder.start()
        } catch {
            pushToTalk.reset()
            hud.flash(error.localizedDescription, seconds: 3)
            return
        }

        activeMode = mode
        setIcon("mic.fill")
        updateRecordingHUD()
        levelTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRecordingHUD() }
        }
    }

    private func reasonRecordingIsUnavailable() -> String? {
        if isProcessing { return "前の入力を処理中です" }
        switch whisper.state {
        case .starting: return "モデルを読み込み中です。少し待ってください"
        case let .failed(message): return message
        case .ready: break
        }
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        if microphone == .denied || microphone == .restricted {
            return "マイクが許可されていません（システム設定 > プライバシーとセキュリティ > マイク）"
        }
        return nil
    }

    private func updateRecordingHUD() {
        hud.show("● \(activeMode.title)  \(AudioLevel.meter(level: recorder.level))")
    }

    private func finishRecording() {
        levelTimer?.invalidate()
        levelTimer = nil
        let samples = recorder.stop()
        let mode = activeMode
        setIcon("mic")

        guard Double(samples.count) / Recorder.sampleRate >= 0.4 else {
            hud.flash("短すぎて認識できませんでした")
            return
        }
        // 無音を Whisper に渡すと、話していない定型文を作ることがあるので先に弾く
        guard samples.contains(where: { abs($0) > 0.01 }) else {
            hud.flash("音声を検出できませんでした（マイクを確認してください）", seconds: 3)
            return
        }

        isProcessing = true
        setIcon("ellipsis.circle")
        Task {
            await process(samples: samples, mode: mode)
            isProcessing = false
            setIcon("mic")
        }
    }

    // MARK: - 認識と出力

    private func process(samples: [Float], mode: Mode) async {
        let dictionary = TermDictionary(text: (try? String(contentsOf: dictionaryURL, encoding: .utf8)) ?? "")

        hud.show("認識中…")
        let transcript: String
        do {
            transcript = try await whisper.transcribe(samples: samples, prompt: dictionary.whisperPrompt)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            hud.flash("認識に失敗しました: \(error.localizedDescription)", seconds: 4)
            return
        }
        guard !transcript.isEmpty else {
            hud.flash("聞き取れませんでした")
            return
        }

        var text = transcript
        var notice: String?
        if mode == .markdown {
            hud.show("Markdown に整理中…")
            do {
                text = try await MarkdownFormatter.format(transcript: transcript, terms: dictionary.terms)
            } catch {
                notice = "整理に失敗したため書き起こしのまま出力しました: \(error.localizedDescription)"
            }
        }

        Paster.copy(text)
        history.add(text)
        let pasted = Paster.paste()
        if let notice {
            hud.flash(notice, seconds: 5)
        } else {
            hud.flash(pasted ? "✓ 貼り付けました" : "✓ コピーしました（⌘V で貼り付け）")
        }
    }

    // MARK: - メニュー

    private func setIcon(_ symbol: String) {
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Koe")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        switch whisper.state {
        case .starting: status = "モデルを読み込み中…"
        case .ready: status = "準備完了"
        case let .failed(message): status = "⚠︎ \(message)"
        }
        menu.addItem(disabled(status))
        menu.addItem(.separator())

        for mode in [Mode.plain, .markdown] {
            let suffix = unregisteredHotKeys.contains(mode) ? "（登録できません。他のアプリと重複）" : ""
            menu.addItem(disabled("\(mode.hotKeyLabel)  \(mode.title)\(suffix)"))
        }
        menu.addItem(disabled("長押しで話す ／ 短く押すと押し直すまで録音"))
        menu.addItem(.separator())

        let historyItem = NSMenuItem(title: "履歴からコピー", action: nil, keyEquivalent: "")
        let historyMenu = NSMenu()
        for entry in history.entries {
            let item = NSMenuItem(title: History.menuTitle(for: entry), action: #selector(copyHistoryEntry(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry
            historyMenu.addItem(item)
        }
        historyItem.submenu = historyMenu
        historyItem.isEnabled = !history.entries.isEmpty
        menu.addItem(historyItem)

        menu.addItem(action("辞書を編集…", #selector(openDictionary)))
        if !Paster.canPaste {
            menu.addItem(action("自動貼り付けを許可…（アクセシビリティ）", #selector(openAccessibilitySettings)))
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Koe を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func copyHistoryEntry(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        Paster.copy(text)
        hud.flash("✓ コピーしました")
    }

    @objc private func openDictionary() {
        NSWorkspace.shared.open(dictionaryURL)
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
