import AVFoundation
import Foundation
@testable import AudioSlicer

enum Fixtures {
    /// A fresh, uniquely named temporary folder.
    static func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioSlicerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Writes a 32-bit float WAV whose samples come from `sample(frame, channel)`.
    @discardableResult
    static func makeWAV(at url: URL, seconds: Double, sampleRate: Double = 44100, channels: AVAudioChannelCount = 2,
                        sample: (Int, Int) -> Float) throws -> URL {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let totalFrames = Int((seconds * sampleRate).rounded())
        let chunk = 8192
        var written = 0
        while written < totalFrames {
            let count = min(chunk, totalFrames - written)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            for c in 0..<Int(channels) {
                let data = buffer.floatChannelData![c]
                for i in 0..<count { data[i] = sample(written + i, c) }
            }
            try file.write(from: buffer)
            written += count
        }
        return url
    }

    static func sine(at url: URL, seconds: Double, sampleRate: Double = 44100, channels: AVAudioChannelCount = 2,
                     amplitude: Float = 0.5, frequency: Double = 440) throws -> URL {
        try makeWAV(at: url, seconds: seconds, sampleRate: sampleRate, channels: channels) { frame, _ in
            amplitude * Float(sin(2 * .pi * frequency * Double(frame) / sampleRate))
        }
    }

    /// Each sample encodes its own frame index, so cut positions can be checked exactly.
    static func ramp(at url: URL, seconds: Double, sampleRate: Double = 44100) throws -> URL {
        let total = Float(seconds * sampleRate)
        return try makeWAV(at: url, seconds: seconds, sampleRate: sampleRate, channels: 1) { frame, _ in
            Float(frame) / total
        }
    }

    static func section(_ index: Int, _ start: TimeInterval, _ end: TimeInterval, name: String = "") -> Section {
        Section(index: index, name: name, start: start, end: end, inID: UUID(), outID: UUID())
    }

    /// Reads all of channel 0. A single `read(into:)` can return fewer frames than requested, so loop to EOF.
    static func readSamples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)!
        var samples: [Float] = []
        while file.framePosition < file.length {
            try file.read(into: buffer)
            if buffer.frameLength == 0 { break }
            samples += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        }
        return samples
    }

    static var ffmpeg: String? { FFmpeg.locate() }
    static let ffmpegEncoders: Set<String> = FFmpeg.locate().map(FFmpeg.encoders) ?? []

    /// ffmpeg-backed formats the local ffmpeg build can actually encode.
    static let encodableFFmpegFormats: [ExportFormat] = ExportFormat.allCases.filter {
        guard let encoder = $0.ffmpegEncoder else { return false }
        return ffmpegEncoders.contains(encoder)
    }

    /// CI machines may have no audio device, in which case playback can't start.
    static let hasAudioOutput: Bool = {
        let engine = AVAudioEngine()
        return withExtendedLifetime(engine) { engine.outputNode.outputFormat(forBus: 0).channelCount > 0 }
    }()
}

/// Polls on the main actor until `condition` holds, letting main-queue work (e.g. audio loading callbacks) run.
@MainActor
func waitUntil(timeout: TimeInterval = 15, _ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline { throw AppError("Timed out waiting for condition") }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
}
