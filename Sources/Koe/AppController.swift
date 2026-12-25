import AppKit
import AVFoundation
import KoeCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let hud = HUD()
    private let recorder = Recorder()
    private let transcriber = Transcriber()
    private let state: AppState
    private let settingsWindow: SettingsWindowController

    private var toggle = RecordToggle()
    private var activeDictionary = TermDictionary(terms: [])
    private var partialText = ""
    private var isProcessing = false
    private var levelTimer: Timer?
    /// Markdown の整え方を選んでいる間だけ値を持つ。先頭の nil は標準。
    private var presetChoices: [MarkdownPreset?] = []
    private var presetCursor: ChoiceCursor?
    private static let cursor = "▍"
    private static let mainHotKeyID: UInt32 = 1
    private static let cancelHotKeyID: UInt32 = 100
    private static let markdownHotKeyID: UInt32 = 101
    private static let escapeKeyCode = 53
    private static let tabKeyCode = 48
    private static let upHotKeyID: UInt32 = 102
    private static let downHotKeyID: UInt32 = 103
    private static let returnHotKeyID: UInt32 = 104
    private static let upKeyCode = 126
    private static let downKeyCode = 125
    private static let returnKeyCode = 36

    override init() {
        let supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Koe", isDirectory: true)
        state = AppState(supportDirectory: supportDirectory)
        settingsWindow = SettingsWindowController(state: state)
        super.init()
    }

    // MARK: - 起動

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()
        menu.delegate = self
        statusItem.menu = menu
        setIcon(.idle)

        state.onHotKeysChanged = { [weak self] in self?.registerHotKeys() }
        state.onHotKeyCaptureChanged = { [weak self] isCapturing in
            if isCapturing {
                self?.cancelRecording()
                HotKeys.shared.unregisterAll()
            } else {
                self?.registerHotKeys()
            }
        }
        registerHotKeys()

        Paster.requestAccessibility()
        Task {
            _ = await Recorder.requestPermission()
            _ = await Transcriber.requestAuthorization()
            if let reason = reasonRecordingIsUnavailable() {
                hud.flash(reason, seconds: 6)
            } else {
                transcriber.warmUp()
                hud.flash("Koe の準備ができました（\(state.hotKey.displayString) で音声入力）", seconds: 2.5)
            }
        }
    }

    /// メニューバーには出ないが、設定画面の入力欄で ⌘C / ⌘V / ⌘W などを効かせるために必要。
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(withTitle: "Koe を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "編集")
        edit.addItem(withTitle: "取り消す", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "ウインドウ")
        window.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = window
        main.addItem(windowItem)
        return main
    }

    // MARK: - ホットキー

    private func registerHotKeys() {
        let spec = state.hotKey
        let registered = HotKeys.shared.register(id: Self.mainHotKeyID, keyCode: spec.keyCode, modifiers: spec.modifiers) { [weak self] pressed in
            self?.handleHotKey(pressed: pressed)
        }
        state.hotKeyFailed = !registered
    }

    private func handleHotKey(pressed: Bool) {
        guard pressed else {
            toggle.keyUp()
            return
        }
        switch toggle.keyDown() {
        case .start: beginRecording()
        case .stop: finishRecording(.plain)
        case .none: break
        }
    }

    /// 録音中のキーやボタンから確定する。
    private func finishFromRecordingControl(_ mode: Mode) {
        guard toggle.isRecording else { return }
        toggle.reset()
        finishRecording(mode)
    }

    // MARK: - Markdown の整え方を選ぶ

    /// 録音中の Tab。登録した指示がなければそのまま標準で確定し、あれば一覧を出して選ばせる。
    private func handleMarkdownKey() {
        guard toggle.isRecording else { return }
        if presetCursor != nil {
            movePresetSelection(down: true) // 一覧を出したあとの Tab は、次の候補へ進む
            return
        }
        let presets = state.presets
        guard !presets.isEmpty else {
            finishFromRecordingControl(.markdown(nil))
            return
        }
        presetChoices = [nil] + presets
        let last = state.lastPresetID.flatMap { id in presets.firstIndex { $0.id == id } }
        presetCursor = ChoiceCursor(count: presetChoices.count, index: last.map { $0 + 1 } ?? 0)
        // 選んでいる間だけ ↑ ↓ Return を受け取る。その間、他のアプリにはこれらのキーが届かない
        HotKeys.shared.register(id: Self.upHotKeyID, keyCode: Self.upKeyCode, modifiers: 0) { [weak self] pressed in
            if pressed { self?.movePresetSelection(down: false) }
        }
        HotKeys.shared.register(id: Self.downHotKeyID, keyCode: Self.downKeyCode, modifiers: 0) { [weak self] pressed in
            if pressed { self?.movePresetSelection(down: true) }
        }
        HotKeys.shared.register(id: Self.returnHotKeyID, keyCode: Self.returnKeyCode, modifiers: 0) { [weak self] pressed in
            if pressed { self?.confirmPresetSelection() }
        }
        updateRecordingHUD()
    }

    private func movePresetSelection(down: Bool) {
        guard presetCursor != nil else { return }
        if down { presetCursor?.moveDown() } else { presetCursor?.moveUp() }
        updateRecordingHUD()
    }

    private func confirmPresetSelection() {
        guard let cursor = presetCursor, presetChoices.indices.contains(cursor.index) else { return }
        let preset = presetChoices[cursor.index]
        state.lastPresetID = preset?.id
        finishFromRecordingControl(.markdown(preset))
    }

    /// 一覧を閉じて録音に戻る。
    private func closePresetPicker() {
        guard presetCursor != nil else { return }
        presetCursor = nil
        presetChoices = []
        for id in [Self.upHotKeyID, Self.downHotKeyID, Self.returnHotKeyID] {
            HotKeys.shared.unregister(id: id)
        }
    }

    /// 録音中の esc。一覧を出していれば閉じるだけにし、そうでなければ録音を取りやめる。
    private func handleEscapeKey() {
        if presetCursor != nil {
            closePresetPicker()
            updateRecordingHUD()
        } else {
            cancelRecording()
        }
    }

    // MARK: - 録音

    private func beginRecording() {
        if let reason = reasonRecordingIsUnavailable() {
            toggle.reset()
            hud.flash(reason, seconds: 3)
            return
        }
        let dictionary = state.dictionary
        // マイクが動き出すまでに間があるので、話してよい状態になる前はそう表示する
        hud.show("準備中…")
        let startedAt = ProcessInfo.processInfo.systemUptime
        do {
            let feed = try transcriber.start(terms: dictionary.terms) { [weak self] text in
                self?.partialText = text
            }
            try recorder.start { feed.append($0) }
        } catch {
            transcriber.cancel() // 認識だけ始まっていた場合に止める
            toggle.reset()
            hud.flash(error.localizedDescription, seconds: 3)
            return
        }

        NSLog("Koe: 録音開始まで %.0f ms", (ProcessInfo.processInfo.systemUptime - startedAt) * 1000)
        activeDictionary = dictionary
        partialText = ""
        setIcon(.recording)
        // 録音中だけ esc を取りやめ、Tab を Markdown での確定に使う。その間、他のアプリにはこの 2 つのキーが届かない
        HotKeys.shared.register(id: Self.cancelHotKeyID, keyCode: Self.escapeKeyCode, modifiers: 0) { [weak self] pressed in
            if pressed { self?.handleEscapeKey() }
        }
        HotKeys.shared.register(id: Self.markdownHotKeyID, keyCode: Self.tabKeyCode, modifiers: 0) { [weak self] pressed in
            if pressed { self?.handleMarkdownKey() }
        }
        updateRecordingHUD()
        levelTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRecordingHUD() }
        }
    }

    private func reasonRecordingIsUnavailable() -> String? {
        if isProcessing { return "前の入力を処理中です" }
        if let reason = transcriber.unavailableReason { return reason }
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        if microphone == .denied || microphone == .restricted {
            return "マイクが許可されていません（システム設定 > プライバシーとセキュリティ > マイク）"
        }
        return nil
    }

    private func updateRecordingHUD() {
        if let cursor = presetCursor {
            hud.show(
                "Markdown の整え方（↑↓ で選択 ・ Enter で確定）",
                body: ChoiceCursor.listText(presetChoices.map { $0?.displayName ?? "標準" }, selected: cursor.index),
                actions: [
                    HUD.Action(title: "確定（Enter）") { [weak self] in self?.confirmPresetSelection() },
                    HUD.Action(title: "戻る（esc）") { [weak self] in self?.handleEscapeKey() },
                ],
                highlightedLine: cursor.index
            )
            return
        }
        // 末尾に入力位置の印を付ける。改行した直後でも、次の行で待っていることが見える
        // マイクが動き出す前や、ヘッドセットの接続が切り替わっている間は、まだ話せないので「準備中」と見せる
        hud.show(
            (recorder.isReady ? "● 録音中  \(AudioLevel.meter(level: recorder.level))" : "準備中…")
                + (recorder.inputDeviceName.map { "  \($0)" } ?? ""),
            body: applyingVoiceCommands(partialText) + Self.cursor,
            actions: [
                HUD.Action(title: "Markdown（Tab）") { [weak self] in self?.handleMarkdownKey() },
            ]
        )
    }

    private func applyingVoiceCommands(_ text: String) -> String {
        state.voiceCommandsEnabled ? VoiceCommands.apply(to: text) : text
    }

    /// 録音を捨てる。貼り付けも履歴への記録もしない。
    private func cancelRecording() {
        guard toggle.isRecording else { return }
        stopCapturing()
        transcriber.cancel()
        toggle.reset()
        setIcon(.idle)
        hud.flash("取りやめました")
    }

    private func stopCapturing() {
        closePresetPicker()
        HotKeys.shared.unregister(id: Self.cancelHotKeyID)
        HotKeys.shared.unregister(id: Self.markdownHotKeyID)
        levelTimer?.invalidate()
        levelTimer = nil
        recorder.stop()
    }

    private func finishRecording(_ mode: Mode) {
        stopCapturing()
        let dictionary = activeDictionary

        isProcessing = true
        setIcon(.processing)
        Task {
            await process(mode: mode, dictionary: dictionary)
            isProcessing = false
            setIcon(.idle)
        }
    }

    // MARK: - 認識と出力

    private func process(mode: Mode, dictionary: TermDictionary) async {
        hud.show("認識中…", body: applyingVoiceCommands(partialText))
        let transcript: String
        switch await transcriber.finish() {
        case let .text(text):
            transcript = applyingVoiceCommands(text)
        case .nothingHeard:
            hud.flash("聞き取れませんでした")
            return
        case let .failed(message):
            hud.flash(message, seconds: 4)
            return
        }

        var text = transcript
        var notice: String?
        if case let .markdown(preset) = mode {
            hud.show(preset.map { "「\($0.displayName)」で整理中…" } ?? "Markdown に整理中…", body: transcript)
            do {
                text = try await MarkdownFormatter.format(transcript: transcript, terms: dictionary.entries, instructions: preset?.instructions)
                // 内容は記録しない。どの段階で文が減ったかを後から切り分けるための文字数だけ残す
                NSLog("Koe: Markdown 整理 %ld 文字 → %ld 文字", transcript.count, text.count)
            } catch {
                NSLog("Koe: Markdown 整理に失敗 %@", error.localizedDescription)
                notice = "整理に失敗したため書き起こしのまま出力しました: \(error.localizedDescription)"
            }
        }

        Paster.copy(text)
        state.addHistory(text)
        let pasted = Paster.paste()
        if let notice {
            hud.flash(notice, seconds: 5)
        } else {
            hud.flash(pasted ? "✓ 貼り付けました" : "✓ コピーしました（⌘V で貼り付け）")
        }
    }

    // MARK: - メニュー

    private func setIcon(_ state: StatusIcon.State) {
        StatusIcon.apply(state, to: statusItem.button)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(disabled(reasonRecordingIsUnavailable().map { "⚠︎ \($0)" } ?? "準備完了"))
        menu.addItem(.separator())

        let suffix = state.hotKeyFailed ? "（登録できません。重複しています）" : ""
        menu.addItem(disabled("\(state.hotKey.displayString)  音声入力の開始と確定\(suffix)"))
        menu.addItem(disabled("録音中: Tab で Markdown にまとめて確定 ／ esc で取りやめ"))
        if !state.presets.isEmpty {
            menu.addItem(disabled("Tab のあと: ↑↓ で整え方を選び、Enter で確定"))
        }
        menu.addItem(.separator())

        let recent = state.history.entries.prefix(10)
        let historyItem = NSMenuItem(title: "履歴からコピー", action: nil, keyEquivalent: "")
        let historyMenu = NSMenu()
        for entry in recent {
            let item = NSMenuItem(title: History.menuTitle(for: entry.text), action: #selector(copyHistoryEntry(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.text
            historyMenu.addItem(item)
        }
        historyItem.submenu = historyMenu
        historyItem.isEnabled = !recent.isEmpty
        menu.addItem(historyItem)
        menu.addItem(action("履歴を見る…", #selector(openHistory)))
        menu.addItem(action("設定…", #selector(openSettings), key: ","))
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

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func copyHistoryEntry(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        Paster.copy(text)
        hud.flash("✓ コピーしました")
    }

    @objc private func openHistory() {
        settingsWindow.show(tab: .history)
    }

    @objc private func openSettings() {
        settingsWindow.show(tab: .dictionary)
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
