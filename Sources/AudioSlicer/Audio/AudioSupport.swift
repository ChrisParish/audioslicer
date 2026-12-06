import AVFoundation
import UniformTypeIdentifiers

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Formats seconds as `m:ss.fff` (or `h:mm:ss.fff` for long files).
func formatTime(_ seconds: TimeInterval, decimals: Int = 3) -> String {
    let t = max(0, seconds)
    let scale = pow(10.0, Double(decimals))
    let totalUnits = Int((t * scale).rounded(.down))
    let unitsPerSecond = Int(scale)
    let whole = totalUnits / unitsPerSecond
    let fraction = totalUnits % unitsPerSecond
    let h = whole / 3600, m = (whole % 3600) / 60, s = whole % 60
    var text = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    if decimals > 0 {
        text += "." + String(format: "%0\(decimals)d", fraction)
    }
    return text
}

enum FFmpeg {
    /// GUI apps don't inherit the shell PATH, so check the usual install locations.
    static func locate() -> String? {
        ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Encoder names the given ffmpeg build supports. Minimal builds can lack e.g. libvorbis.
    static func encoders(_ executable: String) -> Set<String> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-nostdin", "-hide_banner", "-encoders"]
        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parseEncoders(String(decoding: output, as: UTF8.self))
    }

    /// Parses `ffmpeg -encoders` output: a legend, a `------` separator, then entries like ` A....D libmp3lame  description`.
    static func parseEncoders(_ output: String) -> Set<String> {
        var names = Set<String>()
        var inList = false
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            if fields.first == "------" {
                inList = true
                continue
            }
            guard inList, fields.count >= 2 else { continue }
            names.insert(String(fields[1]))
        }
        return names
    }

    static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-nostdin", "-hide_banner", "-loglevel", "error", "-y"] + arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let detail = String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw AppError("ffmpeg failed: \(detail)")
        }
    }
}

struct LoadedAudio {
    let audioURL: URL
    let isTemporary: Bool
    let waveform: Waveform
}

enum AudioLoader {
    static var openableTypes: [UTType] {
        let extras = ["wav", "aif", "aiff", "caf", "mp3", "m4a", "m4b", "aac", "flac", "alac",
                      "ogg", "oga", "opus", "wma", "ape", "wv", "mka", "ac3", "eac3", "dts", "amr", "webm"]
        return [.audio, .audiovisualContent] + extras.compactMap { UTType(filenameExtension: $0) }
    }

    static var tempDirectory: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AudioSlicer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Loads natively via Core Audio; falls back to transcoding with ffmpeg for formats macOS can't decode.
    static func load(_ url: URL, ffmpeg: String?) throws -> LoadedAudio {
        if let native = try? loadDecodable(url, isTemporary: false) {
            return native
        }
        guard let ffmpeg else {
            throw AppError("This format isn't supported natively. Install ffmpeg (brew install ffmpeg) to open it.")
        }
        let temp = tempDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("wav")
        do {
            try FFmpeg.run(ffmpeg, ["-i", url.path, "-vn", "-map", "0:a:0",
                                    "-c:a", "pcm_f32le", "-rf64", "auto", temp.path])
            return try loadDecodable(temp, isTemporary: true)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    private static func loadDecodable(_ url: URL, isTemporary: Bool) throws -> LoadedAudio {
        try verifySeekable(url)
        let waveform = try Waveform.build(url: url)
        return LoadedAudio(audioURL: url, isTemporary: isTemporary, waveform: waveform)
    }

    /// Some formats (e.g. Ogg Vorbis) open natively but seek inaccurately, which would make cuts imprecise.
    private static func verifySeekable(_ url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else {
            throw AppError("Unsupported audio format.")
        }
        let tail = min(file.length, 8192)
        file.framePosition = file.length - tail
        var total: AVAudioFramePosition = 0
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: 4096)
            if buffer.frameLength == 0 { break }
            total += AVAudioFramePosition(buffer.frameLength)
        }
        guard total == tail else { throw AppError("Audio file does not support accurate seeking.") }
    }
}
