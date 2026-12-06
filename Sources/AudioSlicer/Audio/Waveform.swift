import AVFoundation
import Accelerate

struct WaveformLevel {
    let samplesPerBin: Int
    let mins: [Float]
    let maxs: [Float]
}

/// Min/max peak data at a fine and a coarse resolution (all channels combined).
struct Waveform {
    let sampleRate: Double
    let frameCount: Int64
    let levels: [WaveformLevel]
    /// Largest absolute sample value across all channels.
    let peak: Float

    var duration: TimeInterval { Double(frameCount) / sampleRate }

    static let fineSamplesPerBin = 64
    static let coarseFactor = 64

    /// Picks the coarsest level that still has at least one bin per pixel.
    func level(forSecondsPerPixel secondsPerPixel: Double) -> WaveformLevel {
        let samplesPerPixel = secondsPerPixel * sampleRate
        return levels.last { Double($0.samplesPerBin) <= samplesPerPixel } ?? levels[0]
    }

    static func build(url: URL) throws -> Waveform {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let channels = Int(format.channelCount)
        let spb = fineSamplesPerBin
        let chunk = AVAudioFrameCount(spb * 4096)
        guard channels > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw AppError("Unsupported audio format.")
        }

        var mins: [Float] = []
        var maxs: [Float] = []
        mins.reserveCapacity(Int(file.length) / spb + 1)
        maxs.reserveCapacity(Int(file.length) / spb + 1)
        var totalFrames: Int64 = 0

        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: chunk)
            let n = Int(buffer.frameLength)
            if n == 0 { break }
            guard let data = buffer.floatChannelData else { throw AppError("Unsupported audio format.") }
            totalFrames += Int64(n)
            var start = 0
            while start < n {
                let len = min(spb, n - start)
                var lo = Float.greatestFiniteMagnitude
                var hi = -Float.greatestFiniteMagnitude
                for c in 0..<channels {
                    var cmin: Float = 0, cmax: Float = 0
                    vDSP_minv(data[c] + start, 1, &cmin, vDSP_Length(len))
                    vDSP_maxv(data[c] + start, 1, &cmax, vDSP_Length(len))
                    lo = min(lo, cmin)
                    hi = max(hi, cmax)
                }
                mins.append(lo)
                maxs.append(hi)
                start += len
            }
        }

        guard totalFrames > 0 else { throw AppError("The file contains no audio.") }

        var coarseMins: [Float] = []
        var coarseMaxs: [Float] = []
        var i = 0
        while i < mins.count {
            let end = min(i + coarseFactor, mins.count)
            coarseMins.append(mins[i..<end].min()!)
            coarseMaxs.append(maxs[i..<end].max()!)
            i = end
        }

        return Waveform(
            sampleRate: format.sampleRate,
            frameCount: totalFrames,
            levels: [
                WaveformLevel(samplesPerBin: spb, mins: mins, maxs: maxs),
                WaveformLevel(samplesPerBin: spb * coarseFactor, mins: coarseMins, maxs: coarseMaxs),
            ],
            peak: max(coarseMaxs.max() ?? 0, -(coarseMins.min() ?? 0))
        )
    }
}
