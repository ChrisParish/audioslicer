import AVFoundation

/// Plays an audio file with seeking and a gain stage. Unlike AVAudioPlayer, the gain can boost above 0 dB.
final class PlaybackEngine {
    let duration: TimeInterval
    private(set) var isPlaying = false
    /// Called on the main queue when playback reaches the end of the file or the output device changes.
    var onStop: (() -> Void)?

    var gainDB: Double = 0 {
        didSet { eq.globalGain = Float(gainDB) }
    }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 0)
    private let file: AVAudioFile
    private let sampleRate: Double
    private var isConfigured = false
    private var segmentStart: TimeInterval = 0
    private var stoppedAt: TimeInterval = 0
    /// Bumped whenever playback is stopped or restarted so stale completion callbacks are ignored.
    private var generation = 0
    private var configObserver: NSObjectProtocol?

    init(url: URL) throws {
        file = try AVAudioFile(forReading: url)
        sampleRate = file.processingFormat.sampleRate
        duration = Double(file.length) / sampleRate
    }

    deinit {
        halt()
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    }

    var currentTime: TimeInterval {
        get {
            guard isPlaying, let nodeTime = node.lastRenderTime,
                  let playerTime = node.playerTime(forNodeTime: nodeTime) else { return stoppedAt }
            return min(duration, segmentStart + Double(playerTime.sampleTime) / playerTime.sampleRate)
        }
        set {
            stoppedAt = min(max(0, newValue), duration)
            if isPlaying { start(at: stoppedAt) }
        }
    }

    func play() throws {
        try configureIfNeeded()
        if !engine.isRunning { try engine.start() }
        start(at: stoppedAt)
    }

    func pause() {
        guard isPlaying else { return }
        stoppedAt = currentTime
        halt()
    }

    private func halt() {
        isPlaying = false
        generation += 1
        if isConfigured { node.stop() }
    }

    private func start(at time: TimeInterval) {
        halt()
        let startFrame = AVAudioFramePosition((time * sampleRate).rounded())
        guard startFrame < file.length else {
            stoppedAt = duration
            return
        }
        segmentStart = time
        stoppedAt = time
        let token = generation
        node.scheduleSegment(file, startingFrame: startFrame, frameCount: AVAudioFrameCount(file.length - startFrame),
                             at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == token, self.isPlaying else { return }
                self.isPlaying = false
                self.stoppedAt = self.duration
                self.onStop?()
            }
        }
        node.play()
        isPlaying = true
    }

    private func configureIfNeeded() throws {
        guard !isConfigured else { return }
        let format = file.processingFormat
        engine.attach(node)
        engine.attach(eq)
        engine.connect(node, to: eq, format: format)
        engine.connect(eq, to: engine.mainMixerNode, format: format)
        eq.globalGain = Float(gainDB)
        engine.prepare()
        isConfigured = true
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            self.pause()
            self.onStop?()
        }
    }
}
