import AVFoundation
import Foundation
import Testing
@testable import AudioSlicer

@Suite("Volume and normalization")
struct LevelTests {
    private func peak(of url: URL) throws -> Float {
        try Fixtures.readSamples(url).map(abs).max() ?? 0
    }

    private func export(_ source: URL, sections: [Section], format: ExportFormat = .wav, bitDepth: Int = 32,
                        gainDB: Double = 0, normalizePeakDB: Double? = nil) throws -> [URL] {
        let job = ExportJob(sourceURL: source, sections: sections, format: format, bitDepth: bitDepth,
                            bitrateKbps: format.defaultBitrate, folder: try Fixtures.tempDirectory(), prefix: "clip",
                            ffmpegPath: Fixtures.ffmpeg, gainDB: gainDB, normalizePeakDB: normalizePeakDB)
        return try Exporter.run(job) { _ in }
    }

    /// First second at amplitude 0.25, second second at 0.8.
    private func twoLevelSource() throws -> URL {
        let dir = try Fixtures.tempDirectory()
        return try Fixtures.makeWAV(at: dir.appendingPathComponent("levels.wav"), seconds: 2) { frame, _ in
            let amplitude: Float = frame < 44100 ? 0.25 : 0.8
            return amplitude * Float(sin(2 * .pi * 441 * Double(frame) / 44100))
        }
    }

    @Test func waveformReportsFilePeak() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 1, amplitude: 0.5)

        #expect(abs(try Waveform.build(url: url).peak - 0.5) < 0.001)
    }

    @Test func appliesVolume() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 1, amplitude: 0.5)

        let url = try export(source, sections: [Fixtures.section(1, 0, 1)], gainDB: -20 * log10(2.0))[0]

        #expect(abs(try peak(of: url) - 0.25) < 0.001)
    }

    @Test func clipsBoostedAudioInFixedPointFormats() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 1, amplitude: 0.5)

        let url = try export(source, sections: [Fixtures.section(1, 0, 1)], bitDepth: 16, gainDB: 12)[0]
        let samples = try Fixtures.readSamples(url)

        #expect(samples.allSatisfy { abs($0) <= 1 })
        #expect(try peak(of: url) > 0.99)
    }

    @Test func keepsOversInFloatFormats() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 1, amplitude: 0.5)

        let url = try export(source, sections: [Fixtures.section(1, 0, 1)], bitDepth: 32, gainDB: 20 * log10(4.0))[0]

        #expect(abs(try peak(of: url) - 2) < 0.01)
    }

    @Test(arguments: [0.0, -1, -6])
    func normalizesEachClipIndependently(target: Double) throws {
        let source = try twoLevelSource()
        let expected = Float(pow(10, target / 20))

        let urls = try export(source, sections: [Fixtures.section(1, 0, 1), Fixtures.section(2, 1, 2)],
                              bitDepth: 24, normalizePeakDB: target)

        for url in urls {
            #expect(abs(try peak(of: url) - expected) < 0.002)
        }
    }

    @Test func normalizationOverridesVolume() throws {
        let source = try twoLevelSource()

        let url = try export(source, sections: [Fixtures.section(1, 0, 1)], gainDB: -12, normalizePeakDB: -1)[0]

        #expect(abs(try peak(of: url) - Float(pow(10, -1.0 / 20))) < 0.002)
    }

    @Test func normalizingSilenceLeavesItSilent() throws {
        let dir = try Fixtures.tempDirectory()
        let source = try Fixtures.makeWAV(at: dir.appendingPathComponent("silence.wav"), seconds: 1) { _, _ in 0 }

        let url = try export(source, sections: [Fixtures.section(1, 0, 1)], normalizePeakDB: 0)[0]

        #expect(try Fixtures.readSamples(url).allSatisfy { $0 == 0 })
    }

    @Test func normalizesLossyFormatsToo() throws {
        let source = try twoLevelSource()

        let url = try export(source, sections: [Fixtures.section(1, 0, 1)], format: .aac, normalizePeakDB: -3)[0]

        #expect(abs(try peak(of: url) - Float(pow(10, -3.0 / 20))) < 0.05)
    }

    @Test(.enabled(if: Fixtures.ffmpegEncoders.contains("libmp3lame"), "requires ffmpeg with libmp3lame"))
    func appliesLevelsBeforeFFmpegEncoding() throws {
        let source = try twoLevelSource()

        let url = try export(source, sections: [Fixtures.section(1, 0, 1)], format: .mp3, normalizePeakDB: -3)[0]

        #expect(abs(try peak(of: url) - Float(pow(10, -3.0 / 20))) < 0.05)
    }

    @Test func measuresPeakOfARange() throws {
        let source = try twoLevelSource()
        let file = try AVAudioFile(forReading: source)

        #expect(abs(try Exporter.peakLevel(of: file, start: 0, frameCount: 44100) - 0.25) < 0.001)
        #expect(abs(try Exporter.peakLevel(of: file, start: 44100, frameCount: 44100) - 0.8) < 0.001)
    }
}

@Suite("Playback engine")
struct PlaybackEngineTests {
    @Test func tracksPositionWhileStopped() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 3)
        let playback = try PlaybackEngine(url: url)

        #expect(abs(playback.duration - 3) < 1e-6)
        #expect(!playback.isPlaying)
        playback.currentTime = 1.25
        #expect(playback.currentTime == 1.25)
        playback.currentTime = 10
        #expect(playback.currentTime == 3)
        playback.currentTime = -1
        #expect(playback.currentTime == 0)
    }
}
