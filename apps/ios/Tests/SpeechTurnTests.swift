import XCTest
@testable import MuralCore

final class SpeechTurnTests: XCTestCase {
    func testDetectorWaitsForOnsetAndALearnersPauseAndDropsClicks() {
        var detector = SpeechDetector()
        func feed(_ level: Double, _ frames: Int) -> SpeechDetector.Event {
            var last = SpeechDetector.Event.none
            for _ in 0..<frames { last = detector.feed(level) }
            return last
        }
        let pause = SpeechDetector.endSilenceMS / 20
        _ = feed(0.002, 50)
        XCTAssertEqual(feed(0.08, 3), .start)
        _ = feed(0.08, 30)
        XCTAssertEqual(feed(0.002, pause - 1), .none, "a pause just under the limit is still the same turn")
        XCTAssertTrue(detector.active)
        _ = feed(0.08, 10)
        XCTAssertEqual(feed(0.002, pause), .end)
        XCTAssertFalse(detector.active)
        XCTAssertEqual(detector.silenceMS, SpeechDetector.endSilenceMS)
        _ = feed(0.08, 3)
        XCTAssertEqual(feed(0.002, pause), .discard, "a click is not a turn")

        _ = feed(0.08, 3)
        _ = feed(0.08, 10)
        XCTAssertEqual(feed(0.002, pause), .end, "a 260 ms \"sí\" counts its onset and isn't discarded")

        var limited = SpeechDetector()
        var last = SpeechDetector.Event.none
        for _ in 0..<1_500 { last = limited.feed(0.08) }
        XCTAssertEqual(last, .end, "a turn at the length limit still ends")
        XCTAssertEqual(limited.silenceMS, 0, "there is no silence to trim when speech hits the limit")
    }

    func testGuidanceQueuesOneReplyAndSurvivesAFailedReply() {
        var guidance = TurnGuidance(limit: 3)
        let greet = guidance.add("greet", respond: true)
        let checkIn = guidance.add("check in", respond: true)
        let context = guidance.add("context", respond: false)
        XCTAssertTrue(greet)
        XCTAssertFalse(checkIn, "a second request while one is pending")
        XCTAssertFalse(context)
        let used = guidance.begin()
        XCTAssertFalse(guidance.replyPending)
        XCTAssertEqual(used, ["greet", "check in", "context"])
        XCTAssertTrue(TurnGuidance.prompt(used).hasSuffix("greet\ncheck in\ncontext"))
        let retry = guidance.begin()
        XCTAssertEqual(retry, used, "a failed reply consumes nothing")
        _ = guidance.add("newer", respond: false)
        guidance.consumed(used)
        let next = guidance.begin()
        XCTAssertEqual(next, ["newer"])
        XCTAssertEqual(TurnGuidance.prompt([]), "")

        var repeated = TurnGuidance()
        _ = repeated.add("check in", respond: true)
        let sent = repeated.begin()
        _ = repeated.add("check in", respond: true)
        repeated.consumed(sent)
        let remaining = repeated.begin()
        XCTAssertEqual(remaining, ["check in"], "an identical note added during the reply survives")
    }

    func testWavHeaderDescribesSixteenKilohertzMonoPCM() {
        let wav = Wav.encode([0, 1, -1, 32_767], sampleRate: 16_000)
        XCTAssertEqual(wav.count, 52)
        XCTAssertEqual(String(decoding: wav[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: wav[36..<40], as: UTF8.self), "data")
        XCTAssertEqual(wav[24], 0x80); XCTAssertEqual(wav[25], 0x3E) // 16 000 Hz, little-endian
        XCTAssertEqual(Array(wav[44..<48]), [0, 0, 1, 0])
        XCTAssertEqual(Wav.level([]), 0)
        XCTAssertEqual(Wav.level([16_384, -16_384]), 0.5, accuracy: 0.0001)
    }

    func testEndpointURLMustBeCredentialFreeHTTPS() {
        XCTAssertEqual(CustomEndpointURL.parse(" https://example.com/v1 ")?.absoluteString, "https://example.com/v1/")
        XCTAssertEqual(CustomEndpointURL.parse("https://example.com")?.absoluteString, "https://example.com/")
        for bad in ["http://example.com/v1", "https://user:pass@example.com/v1", "https://example.com/v1?x=1", "https://example.com/#x", "example.com", ""] {
            XCTAssertNil(CustomEndpointURL.parse(bad), bad)
        }
    }

    func testSpokenChunksSplitSentencesAndRejoinToTheReply() {
        let reply = "¡Claro! ¿Lo quieres con leche? El Sr. García pidió 3.5 euros… «Vale.» Gracias"
        let chunks = SpokenChunks.split(reply)
        XCTAssertEqual(chunks, ["¡Claro!", " ¿Lo quieres con leche?", " El Sr. García pidió 3.5 euros…", " «Vale.»", " Gracias"])
        XCTAssertEqual(chunks.joined(), reply, "the transcript reads as the original reply")
        XCTAssertEqual(SpokenChunks.split("你好！我想要一杯拿铁。"), ["你好！", "我想要一杯拿铁。"])
        XCTAssertEqual(SpokenChunks.split("Muy bien, gracias. Sí."), ["Muy bien, gracias. Sí."], "a short final piece stays with the sentence before it")
        XCTAssertEqual(SpokenChunks.split("Hola"), ["Hola"])
        XCTAssertTrue(SpokenChunks.split("  ").isEmpty)
    }
}
