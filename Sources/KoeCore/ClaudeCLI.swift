import Foundation

/// `claude` CLI をヘッドレスで呼ぶときの引数と、実行ファイルの探索先。
public enum ClaudeCLI {
    public static func arguments(systemPrompt: String, model: String = "haiku") -> [String] {
        [
            "-p",
            "--model", model,
            "--system-prompt", systemPrompt,
            "--tools", "",              // ツールを使わせない（整形だけ）
            "--strict-mcp-config",      // MCP サーバーを起動しない
            "--disable-slash-commands",
            "--no-session-persistence", // セッション履歴に残さない
        ]
    }

    /// GUI アプリはシェルの PATH を引き継がないので、よくある置き場所を直接見る。
    public static func candidatePaths(home: String) -> [String] {
        [
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
    }
}
