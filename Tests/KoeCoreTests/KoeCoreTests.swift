import XCTest
@testable import KoeCore

final class TermDictionaryTests: XCTestCase {
    func testParsesTermsSkippingCommentsBlanksAndDuplicates() {
        let dict = TermDictionary(text: """
        # コメント
        Teachme Biz
          Datadog   # 行末コメント

        Teachme Biz
        """)
        XCTAssertEqual(dict.terms, ["Teachme Biz", "Datadog"])
    }

    func testCommentOnlyTextAndTemplateHaveNoTerms() {
        XCTAssertEqual(TermDictionary(text: "# だけ\n\n").terms, [])
        XCTAssertEqual(TermDictionary(text: TermDictionary.template).terms, [])
    }

    func testAddingCleansAndIgnoresEmptyOrDuplicateTerms() {
        let dict = TermDictionary(terms: ["Koe"])
        XCTAssertEqual(dict.adding("  Slack ").terms, ["Koe", "Slack"])
        XCTAssertEqual(dict.adding("Koe").terms, ["Koe"])
        XCTAssertEqual(dict.adding("   ").terms, ["Koe"])
        XCTAssertEqual(dict.adding("C# 入門").terms, ["Koe", "C"])
        XCTAssertEqual(dict.adding("二行\nの語").terms, ["Koe", "二行 の語"])
    }

    func testRemovingAndFileTextRoundTrip() {
        let dict = TermDictionary(terms: ["Koe", "Teachme Biz"]).removing("Koe").adding("Datadog")
        XCTAssertEqual(dict.terms, ["Teachme Biz", "Datadog"])
        XCTAssertEqual(TermDictionary(text: dict.fileText), dict)
    }

    func testParsesOptionalReadingAfterSeparator() {
        let dict = TermDictionary(text: """
        duvel | デュベル  # 社内の呼び名
        karasu｜カラス
        Slack
        空の読み |
        | 表記なし
        """)
        XCTAssertEqual(dict.entries, [
            Term(text: "duvel", reading: "デュベル"),
            Term(text: "karasu", reading: "カラス"),
            Term(text: "Slack"),
            Term(text: "空の読み"),
        ])
        XCTAssertEqual(dict.terms, ["duvel", "karasu", "Slack", "空の読み"])
    }

    func testAddingWithReadingAndUpdatingExistingReading() {
        let dict = TermDictionary(terms: ["Koe"]).adding(" duvel ", reading: " デュベル ")
        XCTAssertEqual(dict.entries, [Term(text: "Koe"), Term(text: "duvel", reading: "デュベル")])
        // 単語の欄に「表記 | 読み」と書いても同じ
        XCTAssertEqual(TermDictionary(terms: ["Koe"]).adding("duvel | デュベル"), dict)
        // すでにある語は、読みが指定されたときだけ読みを改める。位置は変えない
        XCTAssertEqual(dict.adding("Koe", reading: "コエ").entries, [Term(text: "Koe", reading: "コエ"), Term(text: "duvel", reading: "デュベル")])
        XCTAssertEqual(dict.adding("duvel"), dict)
        XCTAssertEqual(dict.adding("duvel", reading: "デュベル"), dict)
    }

    func testFileTextRoundTripKeepsReadings() {
        let dict = TermDictionary(entries: [Term(text: "duvel", reading: "デュベル"), Term(text: "Slack")])
        XCTAssertTrue(dict.fileText.hasSuffix("duvel | デュベル\nSlack\n"))
        XCTAssertEqual(TermDictionary(text: dict.fileText), dict)
        XCTAssertEqual(dict.removing("duvel").entries, [Term(text: "Slack")])
    }
}

final class MarkdownPromptTests: XCTestCase {
    func testSystemPromptIncludesTermsOnlyWhenPresent() {
        XCTAssertFalse(MarkdownPrompt.system(terms: []).contains("正しい表記"))
        let prompt = MarkdownPrompt.system(terms: [Term(text: "Koe"), Term(text: "Slack")])
        XCTAssertTrue(prompt.contains("この表記に直す: Koe、Slack"))
        XCTAssertFalse(prompt.contains("読み"))
    }

    func testSystemPromptPassesReadingsOfTerms() {
        let terms = [Term(text: "Koe"), Term(text: "duvel", reading: "デュベル")]
        let standard = MarkdownPrompt.system(terms: terms)
        XCTAssertTrue(standard.contains("その読みに近い書き起こしもこの表記に直す: Koe、duvel（読み: デュベル）"))
        // 登録したプロンプトで整えるときも、読みを渡す
        XCTAssertTrue(MarkdownPrompt.system(terms: terms, instructions: "議事録にまとめる").contains("duvel（読み: デュベル）"))
    }

    func testUserPromptWrapsTranscript() {
        XCTAssertEqual(MarkdownPrompt.user(transcript: "こんにちは"), "<transcript>\nこんにちは\n</transcript>")
    }

    func testCleanStripsWrappingCodeFence() {
        XCTAssertEqual(MarkdownPrompt.clean("```markdown\n# 題\n- a\n```\n"), "# 題\n- a")
    }

    func testCleanKeepsTextThatIsNotWhollyFenced() {
        let trailing = "手順:\n```\nls\n```\n以上"
        XCTAssertEqual(MarkdownPrompt.clean(trailing), trailing)
        // 先頭と末尾がたまたまフェンスでも、別々のコードブロックなら外さない
        let twoBlocks = "```\na\n```\n説明\n```\nb\n```"
        XCTAssertEqual(MarkdownPrompt.clean(twoBlocks), twoBlocks)
        XCTAssertEqual(MarkdownPrompt.clean("  - a\n"), "- a")
        XCTAssertEqual(MarkdownPrompt.clean("```"), "```")
    }
}

final class HistoryTests: XCTestCase {
    func testKeepsNewestFirstWithinLimit() {
        var history = History(limit: 2)
        history.add("一")
        history.add("  ")
        history.add("二\n")
        history.add("三")
        XCTAssertEqual(history.entries.map(\.text), ["三", "二"])
    }

    func testRecordsDateAndRemovesEntries() {
        var history = History()
        history.add("古い", date: Date(timeIntervalSince1970: 100))
        history.add("新しい", date: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(history.entries.map(\.date.timeIntervalSince1970), [200, 100])

        history.remove(id: history.entries[0].id)
        XCTAssertEqual(history.entries.map(\.text), ["古い"])
        history.removeAll()
        XCTAssertEqual(history.entries, [])
    }

    func testRestoresSavedEntriesWithinLimit() throws {
        var history = History(limit: 5)
        history.add("a")
        history.add("b")
        let data = try JSONEncoder().encode(history.entries)
        let restored = History(limit: 1, entries: try JSONDecoder().decode([HistoryEntry].self, from: data))
        XCTAssertEqual(restored.entries, [history.entries[0]])
    }

    func testMenuTitleFlattensAndTruncates() {
        XCTAssertEqual(History.menuTitle(for: "a\nb"), "a b")
        XCTAssertEqual(History.menuTitle(for: "あいうえお", maxLength: 3), "あいう…")
    }
}

final class HotKeySpecTests: XCTestCase {
    func testDisplayStringOrdersModifiers() {
        XCTAssertEqual(HotKeySpec.defaultPlain.displayString, "⌃⌥Space")
        XCTAssertEqual(HotKeySpec.defaultMarkdown.displayString, "⌃⌥⇧Space")
        let all = HotKeySpec(keyCode: 40, modifiers: HotKeySpec.command | HotKeySpec.shift | HotKeySpec.control | HotKeySpec.option, keyLabel: "K")
        XCTAssertEqual(all.displayString, "⌃⌥⇧⌘K")
    }

    func testRequiresControlOptionOrCommand() {
        XCTAssertTrue(HotKeySpec(keyCode: 40, modifiers: HotKeySpec.command, keyLabel: "K").isValid)
        XCTAssertFalse(HotKeySpec(keyCode: 40, modifiers: HotKeySpec.shift, keyLabel: "K").isValid)
        XCTAssertFalse(HotKeySpec(keyCode: 40, modifiers: 0, keyLabel: "K").isValid)
    }

    func testKeyLabelPrefersSpecialKeyNames() {
        XCTAssertEqual(HotKeySpec.keyLabel(keyCode: 49, characters: " "), "Space")
        XCTAssertEqual(HotKeySpec.keyLabel(keyCode: 122, characters: nil), "F1")
        XCTAssertEqual(HotKeySpec.keyLabel(keyCode: 40, characters: "k"), "K")
        XCTAssertEqual(HotKeySpec.keyLabel(keyCode: 200, characters: ""), "Key 200")
    }

    func testCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(HotKeySpec.defaultMarkdown)
        XCTAssertEqual(try JSONDecoder().decode(HotKeySpec.self, from: data), .defaultMarkdown)
    }
}

final class VoiceCommandsTests: XCTestCase {
    func testReplacesSpokenNewlineAndAdjacentPunctuation() {
        XCTAssertEqual(VoiceCommands.apply(to: "こんにちは。改行、元気ですか。"), "こんにちは。\n元気ですか。")
        XCTAssertEqual(VoiceCommands.apply(to: "一行目改行二行目"), "一行目\n二行目")
        XCTAssertEqual(VoiceCommands.apply(to: "一行目、改行。二行目"), "一行目\n二行目")
        XCTAssertEqual(VoiceCommands.apply(to: "A 改行 B 改行 C"), "A\nB\nC")
    }

    func testKeepsNewlineWordUsedInASentence() {
        for text in ["改行コードを直す", "ここで改行を入れる", "改行します", "改行の位置", "改行されない"] {
            XCTAssertEqual(VoiceCommands.apply(to: text), text)
        }
    }

    func testNewParagraphBecomesBlankLine() {
        XCTAssertEqual(VoiceCommands.apply(to: "前半です。新しい段落。後半です。"), "前半です。\n\n後半です。")
    }

    func testLeavesOtherTextAlone() {
        XCTAssertEqual(VoiceCommands.apply(to: "特に指示はありません。"), "特に指示はありません。")
    }
}

final class RecordToggleTests: XCTestCase {
    func testEachPressTogglesRecording() {
        var toggle = RecordToggle()
        XCTAssertEqual(toggle.keyDown(), .start)
        toggle.keyUp()
        XCTAssertTrue(toggle.isRecording)
        XCTAssertEqual(toggle.keyDown(), .stop)
        toggle.keyUp()
        XCTAssertFalse(toggle.isRecording)
    }

    func testHoldingTheKeyDoesNotStopRecording() {
        var toggle = RecordToggle()
        XCTAssertEqual(toggle.keyDown(), .start)
        XCTAssertEqual(toggle.keyDown(), .none) // 押しっぱなしで届く繰り返し
        toggle.keyUp() // 長く押してから離しても録音は続く
        XCTAssertTrue(toggle.isRecording)
    }

    func testResetAllowsStartingAgain() {
        var toggle = RecordToggle()
        _ = toggle.keyDown()
        toggle.keyUp()
        toggle.reset() // esc での取りやめ・開始の失敗
        XCTAssertFalse(toggle.isRecording)
        XCTAssertEqual(toggle.keyDown(), .start)
    }
}

final class ClaudeCLITests: XCTestCase {
    func testArgumentsRunHeadlessWithoutTools() {
        let args = ClaudeCLI.arguments(systemPrompt: "SYS")
        XCTAssertEqual(args.first, "-p")
        XCTAssertEqual(args[args.firstIndex(of: "--system-prompt")! + 1], "SYS")
        XCTAssertEqual(args[args.firstIndex(of: "--tools")! + 1], "")
        XCTAssertEqual(args[args.firstIndex(of: "--model")! + 1], "haiku")
    }

    func testCandidatePathsStartWithUserInstall() {
        XCTAssertEqual(ClaudeCLI.candidatePaths(home: "/Users/x").first, "/Users/x/.local/bin/claude")
    }
}

final class TranscriptAccumulatorTests: XCTestCase {
    func testPartialResultsReplaceEachOther() {
        var acc = TranscriptAccumulator()
        acc.update(text: "こん", endsSegment: false)
        acc.update(text: "こんにちは", endsSegment: false)
        XCTAssertEqual(acc.text, "こんにちは")
    }

    func testSegmentsThatRestartFromEmptyAreJoined() {
        var acc = TranscriptAccumulator()
        acc.update(text: "一つ目です。", endsSegment: false)
        acc.update(text: "一つ目です。", endsSegment: true)
        acc.update(text: "二つ", endsSegment: false)
        XCTAssertEqual(acc.text, "一つ目です。二つ")
        acc.update(text: "二つ目です。", endsSegment: true)
        XCTAssertEqual(acc.text, "一つ目です。二つ目です。")
    }

    func testCumulativeResultsAreNotDuplicated() {
        var acc = TranscriptAccumulator()
        acc.update(text: "一つ目です。", endsSegment: true)
        acc.update(text: "一つ目です。二つ", endsSegment: false)
        XCTAssertEqual(acc.text, "一つ目です。二つ")
        acc.update(text: "一つ目です。二つ目です。", endsSegment: true)
        XCTAssertEqual(acc.text, "一つ目です。二つ目です。")
    }

    func testRepeatedFinalResultIsIgnored() {
        var acc = TranscriptAccumulator()
        acc.update(text: "以上です。", endsSegment: true)
        acc.update(text: "以上です。", endsSegment: true)
        XCTAssertEqual(acc.text, "以上です。")
    }

    func testSameSentenceSpokenTwiceIsKept() {
        var acc = TranscriptAccumulator()
        acc.update(text: "はい。", endsSegment: true)
        acc.update(text: "はい", endsSegment: false)
        acc.update(text: "はい。", endsSegment: true)
        XCTAssertEqual(acc.text, "はい。はい。")
    }

    func testEmptyResultsLeaveTextEmpty() {
        var acc = TranscriptAccumulator()
        XCTAssertEqual(acc.text, "")
        acc.update(text: "", endsSegment: true)
        XCTAssertEqual(acc.text, "")
    }
}

final class RecognitionOutcomeTests: XCTestCase {
    func testTextWinsOverErrorAndTimeout() {
        XCTAssertEqual(RecognitionOutcome.resolve(text: "はい", error: nil, timedOut: false), .text("はい"))
        XCTAssertEqual(RecognitionOutcome.resolve(text: "はい", error: "E", timedOut: true), .text("はい"))
    }

    func testEmptyTextReportsErrorThenTimeout() {
        XCTAssertEqual(RecognitionOutcome.resolve(text: "", error: "E", timedOut: true), .failed("認識に失敗しました: E"))
        XCTAssertEqual(
            RecognitionOutcome.resolve(text: "", error: nil, timedOut: true),
            .failed("認識が時間内に終わりませんでした。もう一度試してください")
        )
    }

    func testEmptyTextWithoutErrorMeansNothingHeard() {
        XCTAssertEqual(RecognitionOutcome.resolve(text: "", error: nil, timedOut: false), .nothingHeard)
    }
}

final class AudioLevelTests: XCTestCase {
    func testNormalizesRMSBetweenMinus50AndMinus10dB() {
        XCTAssertEqual(AudioLevel.normalized(rms: 0), 0)
        XCTAssertEqual(AudioLevel.normalized(rms: 0.001), 0) // -60dB
        XCTAssertEqual(AudioLevel.normalized(rms: 0.01), 0.25, accuracy: 0.001) // -40dB
        XCTAssertEqual(AudioLevel.normalized(rms: 1), 1)
    }

    func testMeterFillsProportionally() {
        XCTAssertEqual(AudioLevel.meter(level: 0, width: 4), "▯▯▯▯")
        XCTAssertEqual(AudioLevel.meter(level: 0.5, width: 4), "▮▮▯▯")
        XCTAssertEqual(AudioLevel.meter(level: 2, width: 4), "▮▮▮▮")
    }
}

final class RecognitionRetryTests: XCTestCase {
    func testRetriesWhenNoTextAndAudioIsKept() {
        XCTAssertTrue(RecognitionOutcome.nothingHeard.shouldRetry(hasBacklog: true))
        XCTAssertTrue(RecognitionOutcome.failed("x").shouldRetry(hasBacklog: true))
    }

    func testDoesNotRetryWithoutKeptAudio() {
        XCTAssertFalse(RecognitionOutcome.nothingHeard.shouldRetry(hasBacklog: false))
    }

    func testDoesNotRetryWhenTextWasRecognized() {
        XCTAssertFalse(RecognitionOutcome.text("こんにちは").shouldRetry(hasBacklog: true))
    }
}

final class TranscriptTrailingNewlineTests: XCTestCase {
    func testKeepsTrailingNewlineSoThatTheNextLineIsVisible() {
        var accumulator = TranscriptAccumulator()
        accumulator.update(text: " こんにちは\n ", endsSegment: false)
        XCTAssertEqual(accumulator.text, "こんにちは\n")
    }

    func testDropsSurroundingSpacesAndLeadingNewlines() {
        var accumulator = TranscriptAccumulator()
        accumulator.update(text: "\n こんにちは  ", endsSegment: false)
        XCTAssertEqual(accumulator.text, "こんにちは")
    }

    func testWhitespaceOnlyIsEmpty() {
        var accumulator = TranscriptAccumulator()
        accumulator.update(text: "  ", endsSegment: false)
        XCTAssertEqual(accumulator.text, "")
    }
}

final class FunctionKeyHotKeyTests: XCTestCase {
    func testFunctionKeyIsValidWithoutModifiers() {
        XCTAssertTrue(HotKeySpec(keyCode: 99, modifiers: 0, keyLabel: "F3").isValid)
        XCTAssertEqual(HotKeySpec(keyCode: 99, modifiers: 0, keyLabel: "F3").displayString, "F3")
        XCTAssertEqual(HotKeySpec.keyLabel(keyCode: 105, characters: nil), "F13")
    }

    func testOtherKeysStillNeedAModifier() {
        XCTAssertFalse(HotKeySpec(keyCode: 49, modifiers: 0, keyLabel: "Space").isValid)
        XCTAssertFalse(HotKeySpec(keyCode: 49, modifiers: HotKeySpec.shift, keyLabel: "Space").isValid)
    }
}

final class SelectableKeysTests: XCTestCase {
    func testListsKeysWithUniqueCodesAndLabels() {
        let keys = HotKeySpec.selectableKeys
        XCTAssertEqual(keys.first?.label, "Space")
        XCTAssertEqual(keys.first?.keyCode, 49)
        XCTAssertEqual(Set(keys.map(\.keyCode)).count, keys.count)
        XCTAssertEqual(Set(keys.map(\.label)).count, keys.count)
    }

    func testLabelsMatchTheNamesShownForTheKeyCode() {
        // 一覧から選んだキーは、文字の情報なしで表示名を作る
        for key in HotKeySpec.selectableKeys where ["Space", "Return", "Tab", "F1", "F12", "F20"].contains(key.label) {
            XCTAssertEqual(HotKeySpec.keyLabel(keyCode: key.keyCode, characters: nil), key.label)
        }
    }
}

final class MarkdownStructuringPromptTests: XCTestCase {
    func testAsksToTurnEnumerationsIntoLists() {
        let prompt = MarkdownPrompt.system(terms: [])
        XCTAssertTrue(prompt.contains("箇条書きにする"))
        XCTAssertTrue(prompt.contains("番号付きリスト"))
        XCTAssertFalse(prompt.contains("無理に構造化しない"))
    }
}

final class TranscriptRestartTests: XCTestCase {
    func testKeepsEarlierTextWhenRecognizerRestartsWithoutEndingTheSegment() {
        var accumulator = TranscriptAccumulator()
        accumulator.update(text: "りんご、バナナ、みかんを買う。", endsSegment: false)
        accumulator.update(text: "後", endsSegment: false) // 間が空いて、空から始まった
        accumulator.update(text: "後で朝会に出ないといけない。", endsSegment: false)
        XCTAssertEqual(accumulator.text, "りんご、バナナ、みかんを買う。後で朝会に出ないといけない。")
    }

    func testFinalResultOfTheLastSegmentDoesNotDropEarlierText() {
        var accumulator = TranscriptAccumulator()
        accumulator.update(text: "りんご、バナナ、みかんを買う。", endsSegment: false)
        accumulator.update(text: "後で", endsSegment: false)
        accumulator.update(text: "後で朝会に出る。", endsSegment: true)
        XCTAssertEqual(accumulator.text, "りんご、バナナ、みかんを買う。後で朝会に出る。")
    }

    func testOrdinaryRevisionIsNotARestart() {
        var accumulator = TranscriptAccumulator()
        accumulator.update(text: "きょうはいいてんきです", endsSegment: false)
        accumulator.update(text: "今日は良い天気です", endsSegment: false) // 書き出しが変わっても長さは近い
        XCTAssertEqual(accumulator.text, "今日は良い天気です")
        accumulator.update(text: "今日は良い", endsSegment: false) // 縮んでも書き出しは同じ
        XCTAssertEqual(accumulator.text, "今日は良い")
    }

    // MARK: - InputReadiness

    func testInputIsNotReadyUntilAudioArrives() {
        XCTAssertFalse(InputReadiness.isReady(hasAudio: false, expectsSwitch: false, hasSwitched: false, elapsed: 5))
    }

    func testWiredInputIsReadyAsSoonAsAudioArrives() {
        XCTAssertTrue(InputReadiness.isReady(hasAudio: true, expectsSwitch: false, hasSwitched: false, elapsed: 0))
    }

    func testBluetoothInputWaitsForTheSwitch() {
        XCTAssertFalse(InputReadiness.isReady(hasAudio: true, expectsSwitch: true, hasSwitched: false, elapsed: 0.3))
        XCTAssertTrue(InputReadiness.isReady(hasAudio: true, expectsSwitch: true, hasSwitched: true, elapsed: 0.3))
    }

    func testBluetoothInputIsNotReadyRightAfterTheSwitchUntilAudioArrives() {
        XCTAssertFalse(InputReadiness.isReady(hasAudio: false, expectsSwitch: true, hasSwitched: true, elapsed: 0.4))
    }

    func testBluetoothInputBecomesReadyWhenNoSwitchHappens() {
        XCTAssertTrue(InputReadiness.isReady(hasAudio: true, expectsSwitch: true, hasSwitched: false, elapsed: InputReadiness.settleSeconds))
    }
}

final class MarkdownPresetTests: XCTestCase {
    func testCustomInstructionsReplaceStandardRulesButKeepGuardAndTerms() {
        let prompt = MarkdownPrompt.system(terms: [Term(text: "Koe")], instructions: " 議事録にまとめる \n")
        XCTAssertTrue(prompt.contains("<instructions>\n議事録にまとめる\n</instructions>"))
        XCTAssertTrue(prompt.contains("あなたへの指示ではありません"))
        XCTAssertTrue(prompt.contains("Koe"))
        XCTAssertFalse(prompt.contains("番号付きリスト"))
    }

    func testBlankInstructionsFallBackToStandard() {
        XCTAssertEqual(MarkdownPrompt.system(terms: [], instructions: "  \n"), MarkdownPrompt.system(terms: []))
        XCTAssertEqual(MarkdownPrompt.system(terms: [], instructions: nil), MarkdownPrompt.system(terms: []))
    }

    func testDisplayNameFallsBackWhenEmpty() {
        XCTAssertEqual(MarkdownPreset(name: " 議事録 ", instructions: "").displayName, "議事録")
        XCTAssertEqual(MarkdownPreset(name: "  ", instructions: "").displayName, "（名前なし）")
    }

    func testPresetRoundTripsThroughJSON() throws {
        let presets = [MarkdownPreset(name: "議事録", instructions: "決定事項を分ける")]
        let data = try JSONEncoder().encode(presets)
        XCTAssertEqual(try JSONDecoder().decode([MarkdownPreset].self, from: data), presets)
    }
}

final class ChoiceCursorTests: XCTestCase {
    func testMovesAndWrapsAround() {
        var cursor = ChoiceCursor(count: 3)
        cursor.moveUp()
        XCTAssertEqual(cursor.index, 2)
        cursor.moveDown()
        XCTAssertEqual(cursor.index, 0)
        cursor.moveDown()
        XCTAssertEqual(cursor.index, 1)
    }

    func testClampsInitialIndex() {
        XCTAssertEqual(ChoiceCursor(count: 2, index: 9).index, 1)
        XCTAssertEqual(ChoiceCursor(count: 0, index: -1).index, 0)
    }

    func testListTextMarksSelectedLine() {
        XCTAssertEqual(ChoiceCursor.listText(["標準", "議事録"], selected: 1), "   標準\n▸ 議事録")
    }
}
