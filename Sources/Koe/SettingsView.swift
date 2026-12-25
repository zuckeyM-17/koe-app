import AppKit
import KoeCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        TabView(selection: $state.selectedTab) {
            DictionaryTab()
                .tabItem { Label("辞書", systemImage: "character.book.closed") }
                .tag(SettingsTab.dictionary)
            PromptsTab()
                .tabItem { Label("プロンプト", systemImage: "text.badge.star") }
                .tag(SettingsTab.prompts)
            ShortcutsTab()
                .tabItem { Label("ショートカット", systemImage: "keyboard") }
                .tag(SettingsTab.shortcuts)
            HistoryTab()
                .tabItem { Label("履歴", systemImage: "clock") }
                .tag(SettingsTab.history)
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 420)
    }
}

// MARK: - 辞書

private struct DictionaryTab: View {
    @EnvironmentObject private var state: AppState
    @State private var newTerm = ""
    @State private var newReading = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("固有名詞や専門用語を登録すると、認識のヒントと Markdown まとめの表記に使われます。読み方が表記から分かりにくい語には読みを添えられます。読みは Markdown まとめでだけ使われます。")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack {
                TextField("登録する単語", text: $newTerm)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                TextField("読み（任意）", text: $newReading)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .onSubmit(add)
                Button("追加", action: add)
                    .disabled(newTerm.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if state.dictionary.entries.isEmpty {
                Spacer()
                Text("まだ単語が登録されていません")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                List(state.dictionary.entries, id: \.text) { term in
                    HStack {
                        Text(term.text)
                        if let reading = term.reading {
                            Text(reading).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            state.removeTerm(term.text)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("「\(term.text)」を削除")
                    }
                }
            }
        }
    }

    private func add() {
        state.addTerm(newTerm, reading: newReading)
        newTerm = ""
        newReading = ""
    }
}

// MARK: - プロンプト

private struct PromptsTab: View {
    @EnvironmentObject private var state: AppState
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Markdown にまとめるときの指示を登録できます。登録があると、録音中に Tab を押したあと ↑↓ で選び、Enter で確定します。一覧の先頭には、いつも「標準」が出ます。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    List(selection: $selection) {
                        ForEach(state.presets) { preset in
                            Text(preset.displayName).tag(preset.id)
                        }
                        .onMove { state.movePresets(from: $0, to: $1) }
                    }
                    HStack(spacing: 4) {
                        Button {
                            selection = state.addPreset().id
                        } label: {
                            Image(systemName: "plus")
                        }
                        .help("プロンプトを追加")
                        Button {
                            if let selection { remove(selection) }
                        } label: {
                            Image(systemName: "minus")
                        }
                        .disabled(selected == nil)
                        .help("選んだプロンプトを削除")
                    }
                }
                .frame(width: 170)

                if let preset = selected {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("名前", text: binding(preset.id, \.name))
                            .textFieldStyle(.roundedBorder)
                        TextEditor(text: binding(preset.id, \.instructions))
                            .font(.body)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                        Text("ここに書いた指示を、標準の整え方の代わりに使います（例: 「議事録の形にまとめる。決定事項と宿題を分ける」）。空のままなら標準と同じです。辞書の語は、どの指示でも使われます。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(state.presets.isEmpty ? "＋ を押してプロンプトを追加します" : "左の一覧から選ぶと編集できます")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear {
            if selected == nil { selection = state.presets.first?.id }
        }
    }

    private var selected: MarkdownPreset? {
        state.presets.first { $0.id == selection }
    }

    private func remove(_ id: UUID) {
        let index = state.presets.firstIndex { $0.id == id }
        state.removePreset(id: id)
        // 消した位置の隣を選び直す
        selection = index.flatMap { state.presets.indices.contains($0) ? state.presets[$0].id : state.presets.last?.id }
    }

    private func binding(_ id: UUID, _ keyPath: WritableKeyPath<MarkdownPreset, String>) -> Binding<String> {
        Binding(
            get: { state.presets.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { value in state.updatePreset(id: id) { $0[keyPath: keyPath] = value } }
        )
    }
}

// MARK: - ショートカット

private struct ShortcutsTab: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Form {
            Section {
                LabeledContent("音声入力の開始と確定") {
                    VStack(alignment: .trailing, spacing: 4) {
                        ShortcutRecorder()
                        if state.hotKeyFailed {
                            Text("登録できません。他のショートカットと重複しています")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
                DisclosureGroup("キーを押しても取り込めない場合は、一覧から指定する") {
                    ManualShortcutPicker()
                }
            } header: {
                Text("ショートカットキー")
            } footer: {
                Text("押すと録音を始め、もう一度押すと確定します。録音中は Tab で Markdown にまとめて確定、esc で取りやめます。プロンプトを登録してあるときは、Tab のあと ↑↓ で選んで Enter で確定します（esc で録音に戻ります）。")
                    .foregroundStyle(.secondary)
            }

            Section {
                LaunchAtLoginToggle()
            } header: {
                Text("起動")
            } footer: {
                Text("アプリの置き場所を変えたり作り直したりすると、登録が外れることがあります。アプリケーションフォルダに置いてから有効にしてください。")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("「改行」と話すと改行する", isOn: $state.voiceCommandsEnabled)
            } header: {
                Text("音声での指示")
            } footer: {
                Text("「新しい段落」で空行も入ります。「改行コード」「改行を入れる」のように文の一部として話した場合は置き換えません。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// ログイン時に自動で起動するかどうか。登録は macOS が持つので、アプリ側には保存しない。
private struct LaunchAtLoginToggle: View {
    @State private var isEnabled = SMAppService.mainApp.status == .enabled
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("ログイン時に Koe を起動する", isOn: Binding(get: { isEnabled }, set: set))
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }
        }
        .onAppear { isEnabled = SMAppService.mainApp.status == .enabled }
    }

    private func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = "切り替えられませんでした: \(error.localizedDescription)"
        }
        // 実際に登録された状態を表示する（システム設定側で止められている場合などは有効にならない）
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}

/// クリックすると次に押したキーの組み合わせを取り込むボタン。
private struct ShortcutRecorder: View {
    @EnvironmentObject private var state: AppState
    @State private var isCapturing = false
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button(isCapturing ? "キーを押してください（esc で中止）" : state.hotKey.displayString) {
                isCapturing ? stop() : start()
            }
            .frame(minWidth: 160)
            if let hint {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        isCapturing = true
        // macOS が先に受け取る組み合わせ（入力ソースの切り替えなど）は、このアプリまで届かず検知もできない
        hint = "反応しない組み合わせは、下の一覧から指定してください"
        state.onHotKeyCaptureChanged?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // esc
                stop()
                return nil
            }
            let spec = HotKeySpec(
                keyCode: Int(event.keyCode),
                modifiers: Self.carbonModifiers(event.modifierFlags),
                keyLabel: HotKeySpec.keyLabel(keyCode: Int(event.keyCode), characters: event.charactersIgnoringModifiers)
            )
            guard spec.isValid else {
                hint = "⌃ ⌥ ⌘ のいずれかを組み合わせてください（F キーは単独で登録できます）"
                return nil
            }
            stop()
            state.setHotKey(spec)
            return nil
        }
    }

    private func stop() {
        guard isCapturing else { return }
        isCapturing = false
        hint = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        state.onHotKeyCaptureChanged?(false)
    }

    private static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> Int {
        var result = 0
        if flags.contains(.control) { result |= HotKeySpec.control }
        if flags.contains(.option) { result |= HotKeySpec.option }
        if flags.contains(.shift) { result |= HotKeySpec.shift }
        if flags.contains(.command) { result |= HotKeySpec.command }
        return result
    }
}

/// 修飾キーとキーを一覧から選んで登録する。
/// ⌃⇧Space のように、押しても設定画面まで届かない組み合わせのためにある。
private struct ManualShortcutPicker: View {
    @EnvironmentObject private var state: AppState
    @State private var modifiers = 0
    @State private var keyCode = 49

    private static let modifierChoices: [(symbol: String, value: Int)] = [
        ("⌃", HotKeySpec.control), ("⌥", HotKeySpec.option), ("⇧", HotKeySpec.shift), ("⌘", HotKeySpec.command),
    ]

    private var spec: HotKeySpec {
        HotKeySpec(keyCode: keyCode, modifiers: modifiers, keyLabel: HotKeySpec.keyLabel(keyCode: keyCode, characters: nil))
    }

    var body: some View {
        HStack {
            ForEach(Self.modifierChoices, id: \.value) { choice in
                Toggle(choice.symbol, isOn: Binding(
                    get: { modifiers & choice.value != 0 },
                    set: { modifiers = $0 ? modifiers | choice.value : modifiers & ~choice.value }
                ))
                .toggleStyle(.button)
            }
            Picker("キー", selection: $keyCode) {
                ForEach(HotKeySpec.selectableKeys, id: \.keyCode) { key in
                    Text(key.label).tag(key.keyCode)
                }
            }
            .labelsHidden()
            .frame(width: 110)
            Spacer()
            Button("登録") { state.setHotKey(spec) }
                .disabled(!spec.isValid || spec == state.hotKey)
        }
        .onAppear {
            modifiers = state.hotKey.modifiers
            keyCode = state.hotKey.keyCode
        }
    }
}

// MARK: - 履歴

private struct HistoryTab: View {
    @EnvironmentObject private var state: AppState
    @State private var confirmsClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("直近 \(state.history.limit) 件までを、この Mac の中に保存します。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("すべて削除", role: .destructive) { confirmsClear = true }
                    .disabled(state.history.entries.isEmpty)
            }

            if state.history.entries.isEmpty {
                Spacer()
                Text("まだ履歴がありません")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                List(state.history.entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("コピー") { Paster.copy(entry.text) }
                                .buttonStyle(.borderless)
                            Button {
                                state.removeHistory(id: entry.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("この履歴を削除")
                        }
                        Text(entry.text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .confirmationDialog("履歴をすべて削除しますか？", isPresented: $confirmsClear) {
            Button("すべて削除", role: .destructive) { state.clearHistory() }
        } message: {
            Text("この操作は取り消せません。")
        }
    }
}

// MARK: - ウインドウ

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let state: AppState

    init(state: AppState) {
        self.state = state
    }

    func show(tab: SettingsTab) {
        state.selectedTab = tab
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView().environmentObject(state)))
            window.title = "Koe の設定"
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 460))
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        // メニューバーだけのアプリなので、明示的に前面へ出す
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
