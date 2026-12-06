import Testing
@testable import AudioSlicer

@Suite("Time formatting")
struct FormattingTests {
    @Test func formatsMinutesSecondsAndMilliseconds() {
        #expect(formatTime(0) == "0:00.000")
        #expect(formatTime(61.5) == "1:01.500")
        #expect(formatTime(3725.25) == "1:02:05.250")
    }

    @Test func respectsDecimals() {
        #expect(formatTime(61.5, decimals: 0) == "1:01")
        #expect(formatTime(61.55, decimals: 1) == "1:01.5")
    }

    @Test func truncatesRatherThanRoundsAndClampsNegatives() {
        #expect(formatTime(1.9999) == "0:01.999")
        #expect(formatTime(-3) == "0:00.000")
    }
}
