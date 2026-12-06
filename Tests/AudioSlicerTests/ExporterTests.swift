import AVFoundation
import Foundation
import Testing
@testable import AudioSlicer

@Suite("Export naming and settings")
struct ExportNamingTests {
    private func job(prefix: String, sections: [Section], format: ExportFormat = .wav) -> ExportJob {
        ExportJob(sourceURL: URL(fileURLWithPath: "/tmp/in.wav"), sections: sections, format: format, bitDepth: 24,
                  bitrateKbps: 256, folder: URL(fileURLWithPath: "/out", isDirectory: true), prefix: prefix, ffmpegPath: nil)
    }

    @Test func combinesPrefixNumberAndName() {
        let sections = [Fixtures.section(1, 0, 1, name: "Intro"), Fixtures.section(2, 1, 2)]
        let names = job(prefix: "song", sections: sections).destinations.map(\.lastPathComponent)
        #expect(names == ["song_01_Intro.wav", "song_02.wav"])
    }

    @Test func omitsEmptyPrefix() {
        let names = job(prefix: "  ", sections: [Fixtures.section(1, 0, 1, name: "Outro")]).destinations.map(\.lastPathComponent)
        #expect(names == ["01_Outro.wav"])
    }

    @Test func padsNumbersToSectionCount() {
        let sections = (1...120).map { Fixtures.section($0, Double($0), Double($0) + 0.5) }
        let names = job(prefix: "x", sections: sections).destinations.map(\.lastPathComponent)
        #expect(names.first == "x_001.wav")
        #expect(names.last == "x_120.wav")
    }

    @Test func sanitizesPathCharacters() {
        let url = job(prefix: "../a/b", sections: [Fixtures.section(1, 0, 1, name: "Part 1: Intro/Verse")]).destinations[0]
        #expect(url.lastPathComponent == "..-a-b_01_Part 1- Intro-Verse.wav")
        #expect(url.deletingLastPathComponent().path == "/out")
    }

    @Test(arguments: ExportFormat.allCases)
    func usesFormatExtension(format: ExportFormat) {
        let url = job(prefix: "p", sections: [Fixtures.section(1, 0, 1)], format: format).destinations[0]
        #expect(url.pathExtension == format.fileExtension)
    }

    @Test(arguments: [(44100.0, 44100.0), (48000.0, 48000.0), (88200.0, 44100.0), (96000.0, 48000.0), (192000.0, 48000.0)])
    func capsAACSampleRate(source: Double, expected: Double) {
        let settings = ExportFormat.aac.nativeSettings(sampleRate: source, channels: 2, bitDepth: 0, bitrateKbps: 256)
        #expect(settings[AVSampleRateKey] as? Double == expected)
    }

    @Test func exposesOptionsPerFormat() {
        #expect(ExportFormat.wav.bitDepths == [16, 24, 32])
        #expect(ExportFormat.aiff.bitDepths == [16, 24])
        #expect(ExportFormat.mp3.bitDepths.isEmpty)
        #expect(ExportFormat.wav.bitrates.isEmpty)
        #expect(ExportFormat.opus.bitrates.contains(ExportFormat.opus.defaultBitrate))
        #expect(ExportFormat.allCases.filter(\.requiresFFmpeg) == [.mp3, .ogg, .opus])
    }
}

@Suite("Exporting audio")
struct ExporterTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let format: ExportFormat
        let bitDepth: Int
        var testDescription: String { "\(format.rawValue) \(bitDepth)" }
    }

    static let nativeCases: [Case] = ExportFormat.allCases.filter { !$0.requiresFFmpeg }.flatMap { format in
        (format.bitDepths.isEmpty ? [0] : format.bitDepths).map { Case(format: format, bitDepth: $0) }
    }

    private func export(_ source: URL, sections: [Section], format: ExportFormat, bitDepth: Int = 24,
                        ffmpeg: String? = nil) throws -> [URL] {
        let folder = try Fixtures.tempDirectory()
        let job = ExportJob(sourceURL: source, sections: sections, format: format, bitDepth: bitDepth,
                            bitrateKbps: format.defaultBitrate, folder: folder, prefix: "clip", ffmpegPath: ffmpeg)
        var progress: [Int] = []
        let urls = try Exporter.run(job) { progress.append($0) }
        #expect(progress == Array(1...sections.count))
        return urls
    }

    @Test(arguments: nativeCases)
    func exportsExactLengths(_ testCase: Case) throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("source.wav"), seconds: 3)
        let sections = [Fixtures.section(1, 0.5, 1.25), Fixtures.section(2, 2, 3)]

        let urls = try export(source, sections: sections, format: testCase.format, bitDepth: testCase.bitDepth)

        #expect(urls.count == 2)
        for (url, section) in zip(urls, sections) {
            let file = try AVAudioFile(forReading: url)
            #expect(file.fileFormat.sampleRate == 44100)
            #expect(file.fileFormat.channelCount == 2)
            let seconds = Double(file.length) / file.fileFormat.sampleRate
            if testCase.format == .aac {
                #expect(abs(seconds - section.duration) < 0.05)
            } else {
                #expect(file.length == AVAudioFramePosition((section.duration * 44100).rounded()))
            }
        }
    }

    @Test(arguments: [(ExportFormat.wav, 32), (.caf, 32), (.flac, 24), (.alac, 24), (.wav, 16)])
    func cutsAreSampleAccurate(format: ExportFormat, bitDepth: Int) throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.ramp(at: dir.appendingPathComponent("ramp.wav"), seconds: 2)
        let total = Float(2 * 44100)

        let url = try export(source, sections: [Fixtures.section(1, 0.5, 1.5)], format: format, bitDepth: bitDepth)[0]

        let samples = try Fixtures.readSamples(url)
        let tolerance: Float = bitDepth == 32 ? 0 : 2 / Float(1 << (bitDepth - 1))
        #expect(samples.count == 44100)
        #expect(abs(samples[0] - 22050 / total) <= tolerance)
        #expect(abs(samples[samples.count - 1] - 66149 / total) <= tolerance)
    }

    @Test func resamplesHighRateAudioForAAC() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("hires.wav"), seconds: 2, sampleRate: 96000, channels: 1)

        let url = try export(source, sections: [Fixtures.section(1, 0.5, 1.5)], format: .aac)[0]

        let file = try AVAudioFile(forReading: url)
        #expect(file.fileFormat.sampleRate == 48000)
        #expect(file.fileFormat.channelCount == 1)
        #expect(abs(Double(file.length) / 48000 - 1) < 0.05)
    }

    @Test func stopsAtEndOfFile() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("short.wav"), seconds: 1)

        let url = try export(source, sections: [Fixtures.section(1, 0.5, 5)], format: .wav)[0]

        #expect(try AVAudioFile(forReading: url).length == 22050)
    }

    @Test func overwritesExistingFiles() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("source.wav"), seconds: 1)
        let job = ExportJob(sourceURL: source, sections: [Fixtures.section(1, 0, 0.5)], format: .wav, bitDepth: 16,
                            bitrateKbps: 0, folder: dir, prefix: "clip", ffmpegPath: nil)
        try Data("old".utf8).write(to: job.destinations[0])

        _ = try Exporter.run(job) { _ in }

        #expect(try AVAudioFile(forReading: job.destinations[0]).length == 22050)
    }

    @Test func ffmpegFormatsRequireFFmpeg() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("source.wav"), seconds: 1)

        #expect(throws: AppError.self) {
            try export(source, sections: [Fixtures.section(1, 0, 0.5)], format: .mp3, ffmpeg: nil)
        }
    }

    @Test(.enabled(if: Fixtures.ffmpeg != nil, "requires ffmpeg"), arguments: Fixtures.encodableFFmpegFormats)
    func exportsWithFFmpeg(format: ExportFormat) throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("source.wav"), seconds: 2, channels: 1)

        let urls = try export(source, sections: [Fixtures.section(1, 0.25, 1.25), Fixtures.section(2, 1.5, 2)],
                              format: format, ffmpeg: Fixtures.ffmpeg)

        for url in urls {
            let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0
            #expect(size > 500, "\(url.lastPathComponent) is suspiciously small")
        }
    }
}
