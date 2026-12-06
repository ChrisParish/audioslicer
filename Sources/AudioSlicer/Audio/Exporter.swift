import Accelerate
import AVFoundation

enum ExportFormat: String, CaseIterable, Identifiable {
    case wav, aiff, caf, flac, alac, aac, mp3, ogg, opus

    var id: String { rawValue }

    var label: String {
        switch self {
        case .wav: "WAV"
        case .aiff: "AIFF"
        case .caf: "CAF"
        case .flac: "FLAC"
        case .alac: "Apple Lossless (M4A)"
        case .aac: "AAC (M4A)"
        case .mp3: "MP3"
        case .ogg: "Ogg Vorbis"
        case .opus: "Opus"
        }
    }

    var fileExtension: String {
        switch self {
        case .wav: "wav"
        case .aiff: "aiff"
        case .caf: "caf"
        case .flac: "flac"
        case .alac, .aac: "m4a"
        case .mp3: "mp3"
        case .ogg: "ogg"
        case .opus: "opus"
        }
    }

    var requiresFFmpeg: Bool { ffmpegEncoder != nil }

    var ffmpegEncoder: String? {
        switch self {
        case .mp3: "libmp3lame"
        case .ogg: "libvorbis"
        case .opus: "libopus"
        default: nil
        }
    }

    /// Empty when the format has no bit-depth choice. 32 means 32-bit float.
    var bitDepths: [Int] {
        switch self {
        case .wav, .caf: [16, 24, 32]
        case .aiff, .flac, .alac: [16, 24]
        default: []
        }
    }

    /// Empty when the format has no bitrate choice. Values in kbps.
    var bitrates: [Int] {
        switch self {
        case .aac, .mp3, .ogg: [128, 192, 256, 320]
        case .opus: [64, 96, 128, 192, 256]
        default: []
        }
    }

    var defaultBitDepth: Int { 24 }
    var defaultBitrate: Int { self == .opus ? 128 : 256 }

    func nativeSettings(sampleRate: Double, channels: AVAudioChannelCount, bitDepth: Int, bitrateKbps: Int) -> [String: Any] {
        func pcm(bigEndian: Bool) -> [String: Any] {
            [AVFormatIDKey: kAudioFormatLinearPCM,
             AVSampleRateKey: sampleRate,
             AVNumberOfChannelsKey: channels,
             AVLinearPCMBitDepthKey: bitDepth,
             AVLinearPCMIsFloatKey: bitDepth == 32,
             AVLinearPCMIsBigEndianKey: bigEndian,
             AVLinearPCMIsNonInterleaved: false]
        }
        switch self {
        case .wav, .caf: return pcm(bigEndian: false)
        case .aiff: return pcm(bigEndian: true)
        case .flac, .alac:
            return [AVFormatIDKey: self == .flac ? kAudioFormatFLAC : kAudioFormatAppleLossless,
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: channels,
                    AVEncoderBitDepthHintKey: bitDepth]
        case .aac:
            // AAC tops out at 48 kHz.
            let rate = sampleRate <= 48000 ? sampleRate
                : (sampleRate.truncatingRemainder(dividingBy: 44100) == 0 ? 44100 : 48000)
            return [AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: rate,
                    AVNumberOfChannelsKey: channels,
                    AVEncoderBitRateKey: bitrateKbps * 1000]
        case .mp3, .ogg, .opus:
            return [:]
        }
    }

    func ffmpegCodecArguments(bitrateKbps: Int) -> [String] {
        switch self {
        case .mp3: ["-c:a", "libmp3lame", "-b:a", "\(bitrateKbps)k"]
        // Vorbis rejects many fixed bitrates (e.g. mono), so map to the roughly equivalent VBR quality.
        case .ogg: ["-c:a", "libvorbis", "-q:a", String(min(10, max(0, bitrateKbps / 32)))]
        case .opus: ["-c:a", "libopus", "-b:a", "\(bitrateKbps)k"]
        default: []
        }
    }
}

struct ExportJob {
    let sourceURL: URL
    let sections: [Section]
    let format: ExportFormat
    let bitDepth: Int
    let bitrateKbps: Int
    let folder: URL
    let prefix: String
    let ffmpegPath: String?
    var gainDB: Double = 0
    /// When set, each clip is scaled so its loudest peak hits this level (dBFS) and `gainDB` is ignored.
    var normalizePeakDB: Double? = nil

    /// Only 32-bit float PCM can store samples beyond full scale; everything else is clipped to ±1.
    var preservesOvers: Bool { [.wav, .caf].contains(format) && bitDepth == 32 }

    static func sanitize(_ prefix: String) -> String {
        prefix.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
    }

    /// `[prefix_]NN[_clip name].ext`
    func destination(for section: Section) -> URL {
        let digits = max(2, String(sections.count).count)
        let parts = [Self.sanitize(prefix), String(format: "%0\(digits)d", section.index), Self.sanitize(section.name)]
        let base = parts.filter { !$0.isEmpty }.joined(separator: "_")
        return folder.appendingPathComponent(base).appendingPathExtension(format.fileExtension)
    }

    var destinations: [URL] { sections.map(destination(for:)) }
}

enum Exporter {
    static func run(_ job: ExportJob, progress: @escaping (Int) -> Void) throws -> [URL] {
        var written: [URL] = []
        for (i, section) in job.sections.enumerated() {
            let destination = job.destination(for: section)
            try? FileManager.default.removeItem(at: destination)

            let input = try AVAudioFile(forReading: job.sourceURL)
            let format = input.processingFormat
            let startFrame = AVAudioFramePosition((section.start * format.sampleRate).rounded())
            let endFrame = AVAudioFramePosition((section.end * format.sampleRate).rounded())
            guard endFrame > startFrame else { continue }
            let frameCount = endFrame - startFrame

            var gain = Float(pow(10, job.gainDB / 20))
            if let target = job.normalizePeakDB {
                let peak = try peakLevel(of: input, start: startFrame, frameCount: frameCount)
                gain = peak > 0 ? Float(pow(10, target / 20)) / peak : 1
            }
            let processing = Processing(gain: gain, clip: !job.preservesOvers)

            if job.format.requiresFFmpeg {
                guard let ffmpeg = job.ffmpegPath else {
                    throw AppError("\(job.format.label) export requires ffmpeg (brew install ffmpeg).")
                }
                let temp = AudioLoader.tempDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("caf")
                defer { try? FileManager.default.removeItem(at: temp) }
                let settings = ExportFormat.caf.nativeSettings(sampleRate: format.sampleRate, channels: format.channelCount,
                                                               bitDepth: 32, bitrateKbps: 0)
                try writeSegment(from: input, start: startFrame, frameCount: frameCount, to: temp, settings: settings,
                                 processing: processing)
                try FFmpeg.run(ffmpeg, ["-i", temp.path] + job.format.ffmpegCodecArguments(bitrateKbps: job.bitrateKbps) + [destination.path])
            } else {
                let settings = job.format.nativeSettings(sampleRate: format.sampleRate, channels: format.channelCount,
                                                         bitDepth: job.bitDepth, bitrateKbps: job.bitrateKbps)
                try writeSegment(from: input, start: startFrame, frameCount: frameCount, to: destination, settings: settings,
                                 processing: processing)
            }
            written.append(destination)
            progress(i + 1)
        }
        return written
    }

    private struct Processing {
        let gain: Float
        let clip: Bool

        func apply(to buffer: AVAudioPCMBuffer) {
            guard let channels = buffer.floatChannelData, gain != 1 || clip else { return }
            let n = vDSP_Length(buffer.frameLength)
            var gain = gain, low: Float = -1, high: Float = 1
            for c in 0..<Int(buffer.format.channelCount) {
                if gain != 1 { vDSP_vsmul(channels[c], 1, &gain, channels[c], 1, n) }
                if clip { vDSP_vclip(channels[c], 1, &low, &high, channels[c], 1, n) }
            }
        }
    }

    /// Largest absolute sample value in a range of the file, across all channels.
    static func peakLevel(of input: AVAudioFile, start: AVAudioFramePosition, frameCount: AVAudioFramePosition) throws -> Float {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 32768) else {
            throw AppError("Out of memory.")
        }
        input.framePosition = start
        var remaining = frameCount
        var peak: Float = 0
        while remaining > 0, input.framePosition < input.length {
            try input.read(into: buffer, frameCount: AVAudioFrameCount(min(32768, remaining)))
            if buffer.frameLength == 0 { break }
            remaining -= AVAudioFramePosition(buffer.frameLength)
            for c in 0..<Int(buffer.format.channelCount) {
                var channelPeak: Float = 0
                vDSP_maxmgv(buffer.floatChannelData![c], 1, &channelPeak, vDSP_Length(buffer.frameLength))
                peak = max(peak, channelPeak)
            }
        }
        return peak
    }

    /// The output file is closed when `output` is released at the end of this function.
    private static func writeSegment(from input: AVAudioFile, start: AVAudioFramePosition, frameCount: AVAudioFramePosition,
                                     to url: URL, settings: [String: Any], processing: Processing) throws {
        let output = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let inFormat = input.processingFormat
        let outFormat = output.processingFormat
        let chunk: AVAudioFrameCount = 32768
        var remaining = frameCount
        input.framePosition = start

        func readChunk() throws -> AVAudioPCMBuffer? {
            guard remaining > 0, input.framePosition < input.length,
                  let buffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: chunk) else { return nil }
            try input.read(into: buffer, frameCount: AVAudioFrameCount(min(AVAudioFramePosition(chunk), remaining)))
            guard buffer.frameLength > 0 else { return nil }
            remaining -= AVAudioFramePosition(buffer.frameLength)
            processing.apply(to: buffer)
            return buffer
        }

        if inFormat == outFormat {
            while let buffer = try readChunk() {
                try output.write(from: buffer)
            }
            return
        }

        guard let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
            throw AppError("Cannot convert \(inFormat) to \(outFormat).")
        }
        let outCapacity = AVAudioFrameCount(Double(chunk) * outFormat.sampleRate / inFormat.sampleRate) + 1024
        var readError: Error?
        while true {
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: outCapacity) else {
                throw AppError("Out of memory.")
            }
            var conversionError: NSError?
            let status = converter.convert(to: outBuffer, error: &conversionError) { _, inputStatus in
                do {
                    if let buffer = try readChunk() {
                        inputStatus.pointee = .haveData
                        return buffer
                    }
                } catch {
                    readError = error
                }
                inputStatus.pointee = .endOfStream
                return nil
            }
            if let readError { throw readError }
            if status == .error { throw conversionError ?? AppError("Audio conversion failed.") }
            if outBuffer.frameLength > 0 { try output.write(from: outBuffer) }
            if status == .endOfStream { break }
        }
    }
}
