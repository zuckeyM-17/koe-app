import Foundation

/// 常駐する mlx-whisper プロセスとの通信（1 行 1 JSON）。
public enum WhisperProtocol {
    public enum Reply: Equatable {
        case ready
        case text(String)
        case error(String)
    }

    /// 音声は 16kHz・モノラル・Float32 の生データファイルで渡す
    /// （mlx_whisper にパスを渡すと ffmpeg が要り、GUI アプリの PATH では見つからないため）。
    public static func request(audioPath: String, prompt: String?) throws -> Data {
        var body: [String: Any] = ["audio": audioPath]
        if let prompt, !prompt.isEmpty {
            body["prompt"] = prompt
        }
        var data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        data.append(0x0A)
        return data
    }

    public static func parse(line: String) -> Reply? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        if let message = object["error"] as? String { return .error(message) }
        if let text = object["text"] as? String { return .text(text) }
        if object["ready"] as? Bool == true { return .ready }
        return nil
    }

    public static let defaultModel = "mlx-community/whisper-large-v3-turbo"

    /// `uv tool install mlx-whisper` が作る環境の Python。
    public static func pythonPath(home: String) -> String {
        "\(home)/.local/share/uv/tools/mlx-whisper/bin/python"
    }

    /// 常駐プロセスの本体。モデルを読み込んだまま標準入力のリクエストを順に処理する。
    public static let serverScript = #"""
    import json
    import os
    import sys

    # ライブラリの出力が応答に混ざらないよう、本来の stdout を確保してから stdout を stderr に向ける
    out = os.fdopen(os.dup(1), "w", buffering=1)
    os.dup2(2, 1)

    import numpy as np
    import mlx_whisper

    MODEL = sys.argv[1]


    def reply(obj):
        out.write(json.dumps(obj, ensure_ascii=False) + "\n")
        out.flush()


    def transcribe(audio, prompt):
        result = mlx_whisper.transcribe(
            audio,
            path_or_hf_repo=MODEL,
            language="ja",
            initial_prompt=prompt or None,
            condition_on_previous_text=False,
            verbose=None,
        )
        return result["text"].strip()


    try:
        # 無音を 1 秒流してモデルを読み込んでおく（初回の待ちをここで済ませる）
        transcribe(np.zeros(16000, dtype=np.float32), None)
    except Exception as e:
        reply({"error": f"モデルを読み込めません: {e}"})
        sys.exit(1)

    reply({"ready": True})

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
            audio = np.fromfile(req["audio"], dtype=np.float32)
            reply({"text": transcribe(audio, req.get("prompt"))})
        except Exception as e:
            reply({"error": str(e)})
    """#
}
