import Foundation
import Testing
@testable import AudioSlicer

@Suite("Waveform peaks")
struct WaveformTests {
    @Test func measuresDurationAndPeaks() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 1, amplitude: 0.5)

        let waveform = try Waveform.build(url: url)

        #expect(waveform.frameCount == 44100)
        #expect(abs(waveform.duration - 1) < 1e-9)
        #expect(waveform.levels.count == 2)
        let fine = waveform.levels[0]
        #expect(fine.mins.count == Int((44100.0 / Double(Waveform.fineSamplesPerBin)).rounded(.up)))
        #expect(abs(fine.maxs.max()! - 0.5) < 0.01)
        #expect(abs(fine.mins.min()! + 0.5) < 0.01)
        #expect(waveform.levels[1].maxs.max() == fine.maxs.max())
    }

    @Test func silenceHasZeroPeaks() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.makeWAV(at: dir.appendingPathComponent("silence.wav"), seconds: 0.5) { _, _ in 0 }

        let waveform = try Waveform.build(url: url)

        #expect(waveform.levels[0].maxs.allSatisfy { $0 == 0 })
        #expect(waveform.levels[0].mins.allSatisfy { $0 == 0 })
    }

    @Test func combinesChannels() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.makeWAV(at: dir.appendingPathComponent("split.wav"), seconds: 0.1) { _, channel in
            channel == 0 ? 0.25 : -0.75
        }

        let waveform = try Waveform.build(url: url)

        #expect(waveform.levels[0].maxs.allSatisfy { $0 == 0.25 })
        #expect(waveform.levels[0].mins.allSatisfy { $0 == -0.75 })
    }

    @Test func picksLevelForZoom() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 1)
        let waveform = try Waveform.build(url: url)

        #expect(waveform.level(forSecondsPerPixel: 0.0001).samplesPerBin == Waveform.fineSamplesPerBin)
        #expect(waveform.level(forSecondsPerPixel: 1).samplesPerBin == Waveform.fineSamplesPerBin * Waveform.coarseFactor)
    }

    @Test func emptyFileThrows() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.makeWAV(at: dir.appendingPathComponent("empty.wav"), seconds: 0) { _, _ in 0 }

        #expect(throws: (any Error).self) { try Waveform.build(url: url) }
    }
}

@Suite("Audio loading")
struct AudioLoaderTests {
    @Test func loadsWAVNatively() throws {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.sine(at: dir.appendingPathComponent("sine.wav"), seconds: 2)

        let loaded = try AudioLoader.load(url, ffmpeg: nil)

        #expect(!loaded.isTemporary)
        #expect(loaded.audioURL == url)
        #expect(abs(loaded.waveform.duration - 2) < 1e-6)
    }

    @Test func rejectsNonAudioWithoutFFmpeg() throws {
        let dir = try Fixtures.tempDirectory()
        let url = dir.appendingPathComponent("not-audio.wav")
        try Data("definitely not audio".utf8).write(to: url)

        #expect(throws: AppError.self) { try AudioLoader.load(url, ffmpeg: nil) }
    }

    @Test(.enabled(if: Fixtures.ffmpeg != nil, "requires ffmpeg"))
    func fallsBackToFFmpegForOggVorbis() throws {
        let dir = try Fixtures.tempDirectory()
        let url = dir.appendingPathComponent("tone.ogg")
        // ffmpeg's built-in Vorbis encoder is in every build, unlike libvorbis.
        try FFmpeg.run(Fixtures.ffmpeg!, ["-f", "lavfi", "-i", "sine=f=440:d=2", "-ac", "2",
                                          "-c:a", "vorbis", "-strict", "experimental", url.path])

        let loaded = try AudioLoader.load(url, ffmpeg: Fixtures.ffmpeg)
        defer { try? FileManager.default.removeItem(at: loaded.audioURL) }

        #expect(loaded.isTemporary)
        #expect(abs(loaded.waveform.duration - 2) < 0.05)
    }
}

@Suite("ffmpeg integration")
struct FFmpegTests {
    @Test func parsesEncoderList() {
        let output = """
        Encoders:
         V..... = Video
         A..... = Audio
         ------
         V....D libx264              libx264 H.264
         A....D aac                  AAC (Advanced Audio Coding)
         A....D libmp3lame           libmp3lame MP3 (MPEG audio layer 3)
         A..X.D vorbis               Vorbis
        """

        #expect(FFmpeg.parseEncoders(output) == ["libx264", "aac", "libmp3lame", "vorbis"])
    }

    @Test(.enabled(if: Fixtures.ffmpeg != nil, "requires ffmpeg"))
    func detectsInstalledEncoders() {
        #expect(Fixtures.ffmpegEncoders.contains("pcm_s16le"))
    }

    @Test func offersOnlyFormatsTheLocalFFmpegCanEncode() {
        let model = SlicerModel()
        for format in ExportFormat.allCases {
            #expect(model.canExport(format) == (!format.requiresFFmpeg || Fixtures.encodableFFmpegFormats.contains(format)))
        }
    }
}
