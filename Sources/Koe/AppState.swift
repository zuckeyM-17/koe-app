import Foundation
import KoeCore

/// 録音を確定するときの出力のしかた。
enum Mode {
    case plain    // 書き起こしをそのまま貼り付ける
    case markdown // LLM で Markdown に整理してから貼り付ける
}

enum SettingsTab: Hashable {
    case dictionary, shortcuts, history
}

/// 設定と履歴。設定画面とアプリ本体の両方から参照し、変更はここで保存する。
@MainActor
final class AppState: ObservableObject {
    @Published private(set) var dictionary: TermDictionary
    /// 録音の開始と確定に使うホットキー。
    @Published private(set) var hotKey: HotKeySpec
    @Published private(set) var history: History
    @Published var voiceCommandsEnabled: Bool {
        didSet { defaults.set(voiceCommandsEnabled, forKey: "voiceCommandsEnabled") }
    }
    /// ホットキーを登録できなかった（他のアプリと重複など）。
    @Published var hotKeyFailed = false
    @Published var selectedTab: SettingsTab = .dictionary

    /// ホットキーの設定が変わったときに、登録し直すために呼ばれる。
    var onHotKeysChanged: (() -> Void)?
    /// ショートカットの入力中は、既存のホットキーが反応しないよう止める。
    var onHotKeyCaptureChanged: ((_ isCapturing: Bool) -> Void)?

    private let defaults = UserDefaults.standard
    private let dictionaryURL: URL
    private let historyURL: URL

    init(supportDirectory: URL) {
        dictionaryURL = supportDirectory.appendingPathComponent("dictionary.txt")
        historyURL = supportDirectory.appendingPathComponent("history.json")
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)

        dictionary = TermDictionary(text: (try? String(contentsOf: dictionaryURL, encoding: .utf8)) ?? "")

        let savedHotKey = defaults.data(forKey: Self.hotKeyDefaultsKey).flatMap { try? JSONDecoder().decode(HotKeySpec.self, from: $0) }
        hotKey = savedHotKey.flatMap { $0.isValid ? $0 : nil } ?? .defaultPlain

        let saved = (try? Data(contentsOf: historyURL)).flatMap { try? Self.decoder.decode([HistoryEntry].self, from: $0) }
        history = History(entries: saved ?? [])

        voiceCommandsEnabled = defaults.object(forKey: "voiceCommandsEnabled") as? Bool ?? true
    }

    // MARK: - 辞書

    func addTerm(_ term: String) {
        setDictionary(dictionary.adding(term))
    }

    func removeTerm(_ term: String) {
        setDictionary(dictionary.removing(term))
    }

    private func setDictionary(_ new: TermDictionary) {
        guard new != dictionary else { return }
        dictionary = new
        try? new.fileText.write(to: dictionaryURL, atomically: true, encoding: .utf8)
    }

    // MARK: - ホットキー

    private static let hotKeyDefaultsKey = "hotKey.plain"

    func setHotKey(_ spec: HotKeySpec) {
        guard spec.isValid else { return }
        hotKey = spec
        if let data = try? JSONEncoder().encode(spec) {
            defaults.set(data, forKey: Self.hotKeyDefaultsKey)
        }
        onHotKeysChanged?()
    }

    // MARK: - 履歴

    func addHistory(_ text: String) {
        history.add(text)
        saveHistory()
    }

    func removeHistory(id: UUID) {
        history.remove(id: id)
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    private func saveHistory() {
        guard let data = try? Self.encoder.encode(history.entries) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
