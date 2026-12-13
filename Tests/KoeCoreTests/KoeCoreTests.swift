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
}

final class MarkdownPromptTests: XCTestCase {
    func testSystemPromptIncludesTermsOnlyWhenPresent() {
        XCTAssertFalse(MarkdownPrompt.system(terms: []).contains("正しい表記"))
        XCTAssertTrue(MarkdownPrompt.system(terms: ["Koe", "Slack"]).contains("Koe、Slack"))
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
        XCTAssertEqual(history.entries, ["三", "二"])
    }

    func testMenuTitleFlattensAndTruncates() {
        XCTAssertEqual(History.menuTitle(for: "a\nb"), "a b")
        XCTAssertEqual(History.menuTitle(for: "あいうえお", maxLength: 3), "あいう…")
    }
}

final class PushToTalkTests: XCTestCase {
    func testHoldStartsOnPressAndStopsOnRelease() {
        var ptt = PushToTalk(tapThreshold: 0.35)
        XCTAssertEqual(ptt.keyDown(at: 0), .start)
        XCTAssertEqual(ptt.keyDown(at: 0.1), .none) // キーリピート
        XCTAssertEqual(ptt.keyUp(at: 2.0), .stop)
        XCTAssertFalse(ptt.isRecording)
    }

    func testShortTapLocksUntilNextPress() {
        var ptt = PushToTalk(tapThreshold: 0.35)
        XCTAssertEqual(ptt.keyDown(at: 0), .start)
        XCTAssertEqual(ptt.keyUp(at: 0.1), .none)
        XCTAssertTrue(ptt.isRecording)
        XCTAssertEqual(ptt.keyDown(at: 5), .stop)
        XCTAssertEqual(ptt.keyUp(at: 5.1), .none)
        XCTAssertFalse(ptt.isRecording)
    }

    func testResetAndStrayKeyUp() {
        var ptt = PushToTalk()
        XCTAssertEqual(ptt.keyUp(at: 1), .none)
        _ = ptt.keyDown(at: 2)
        ptt.reset()
        XCTAssertFalse(ptt.isRecording)
        XCTAssertEqual(ptt.keyUp(at: 3), .none)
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
