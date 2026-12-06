import AppKit
import AVFoundation

enum MarkerKind: String, Codable {
    case inPoint = "in", outPoint = "out"
}

struct Marker: Identifiable, Equatable {
    let id = UUID()
    var kind: MarkerKind
    var time: TimeInterval
}

/// A region between an in marker and the following out marker.
struct Section: Identifiable, Equatable {
    let index: Int
    let name: String
    let start: TimeInterval
    let end: TimeInterval
    let inID: UUID
    let outID: UUID
    var id: UUID { inID }
    var duration: TimeInterval { end - start }
}

final class SlicerModel: NSObject, ObservableObject {
    static let shared = SlicerModel()
    static let minVisibleDuration: TimeInterval = 0.1
    static let gainRange: ClosedRange<Double> = -24...24

    @Published private(set) var sourceURL: URL?
    @Published private(set) var waveform: Waveform?
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var isPlaying = false
    @Published var audibleScrub = true
    /// Overall volume adjustment, applied to playback, the waveform display and exports.
    @Published var gainDB: Double = 0 {
        didSet {
            playback?.gainDB = gainDB
            markEdited()
        }
    }

    @Published private(set) var markers: [Marker] = [] {
        didSet { rebuildSections(); markEdited() }
    }
    @Published private(set) var sections: [Section] = []
    @Published private(set) var unpairedMarkerIDs: Set<UUID> = []
    @Published var selectedMarkerID: UUID?
    /// Clip names keyed by the clip's in-marker ID; kept outside undo so names survive marker undo/redo.
    @Published private(set) var clipNames: [UUID: String] = [:] {
        didSet { rebuildSections(); markEdited() }
    }
    /// While a clip is selected, playback inside it stops at its end.
    @Published private(set) var selectedSectionID: UUID?

    @Published private(set) var visibleStart: TimeInterval = 0
    @Published private(set) var visibleDuration: TimeInterval = 0

    @Published var showExportSheet = false

    @Published private(set) var projectURL: URL? {
        didSet { mainWindow?.representedURL = projectURL }
    }
    @Published private(set) var hasUnsavedChanges = false {
        didSet { mainWindow?.isDocumentEdited = hasUnsavedChanges }
    }

    private(set) var audioURL: URL?
    let ffmpegPath = FFmpeg.locate()
    private(set) lazy var ffmpegEncoders: Set<String> = ffmpegPath.map(FFmpeg.encoders) ?? []

    func canExport(_ format: ExportFormat) -> Bool {
        guard let encoder = format.ffmpegEncoder else { return true }
        return ffmpegEncoders.contains(encoder)
    }

    private var tempFiles: [URL] = []
    private var playback: PlaybackEngine?
    private var timer: Timer?
    private var scrubStop: DispatchWorkItem?
    private var keyMonitor: Any?
    private var undoStack: [[Marker]] = []
    private var redoStack: [[Marker]] = []
    private var dragSnapshot: [Marker]?
    private var lastPlayStart: TimeInterval = 0
    /// Set when a Space press started playback; holding past `spaceHoldThreshold` makes the release return to the start.
    private var spacePressStart: TimeInterval?
    static let spaceHoldThreshold: TimeInterval = 0.3
    private var tracksEdits = true
    private weak var mainWindow: NSWindow?
    private var closeGuard: WindowCloseGuard?

    var hasAudio: Bool { waveform != nil }
    var selectedSection: Section? { sections.first { $0.id == selectedSectionID } }
    var gainLinear: Double { pow(10, gainDB / 20) }
    /// True when the current volume would push the loudest peak above full scale.
    var isClipping: Bool { Double(waveform?.peak ?? 0) * gainLinear > 1.0001 }

    var windowTitle: String {
        projectURL?.deletingPathExtension().lastPathComponent ?? sourceURL?.lastPathComponent ?? "AudioSlicer"
    }

    // MARK: - Loading

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audioSlicerProject] + AudioLoader.openableTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            open(url)
        }
    }

    /// Opens an audio file or an AudioSlicer project.
    func open(_ url: URL) {
        guard confirmDiscardChanges() else { return }
        if url.pathExtension.lowercased() == ProjectFile.fileExtension {
            openProject(url)
        } else {
            loadAudio(url, project: nil)
        }
    }

    private func loadAudio(_ url: URL, project: (file: ProjectFile, url: URL, relocated: Bool)?) {
        pause()
        isLoading = true
        errorMessage = nil
        let ffmpeg = ffmpegPath
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try AudioLoader.load(url, ffmpeg: ffmpeg) }
            DispatchQueue.main.async { [weak self] in
                switch result {
                case .success(let loaded):
                    self?.finishLoading(source: url, loaded: loaded, project: project)
                case .failure(let error):
                    self?.isLoading = false
                    self?.errorMessage = "Could not open \(url.lastPathComponent): \(error.localizedDescription)"
                }
            }
        }
    }

    private func finishLoading(source: URL, loaded: LoadedAudio, project: (file: ProjectFile, url: URL, relocated: Bool)?) {
        playback?.pause()
        cleanupTempFiles()
        if loaded.isTemporary { tempFiles.append(loaded.audioURL) }
        tracksEdits = false
        defer { tracksEdits = true }

        do {
            playback = try PlaybackEngine(url: loaded.audioURL)
            playback?.onStop = { [weak self] in self?.playbackStopped() }
        } catch {
            playback = nil
            errorMessage = "Playback isn't available for this file: \(error.localizedDescription)"
        }
        gainDB = 0
        sourceURL = source
        audioURL = loaded.audioURL
        waveform = loaded.waveform
        duration = loaded.waveform.duration
        currentTime = 0
        undoStack = []
        redoStack = []
        markers = []
        clipNames = [:]
        selectedMarkerID = nil
        selectedSectionID = nil
        visibleStart = 0
        visibleDuration = duration
        if let project { apply(project.file) }
        projectURL = project?.url
        hasUnsavedChanges = project?.relocated ?? false
        isLoading = false
    }

    // MARK: - Project

    private func markEdited() {
        if tracksEdits, hasAudio { hasUnsavedChanges = true }
    }

    private func openProject(_ url: URL) {
        let file: ProjectFile
        do {
            file = try ProjectFile.read(from: url)
        } catch {
            errorMessage = "Could not open project \(url.lastPathComponent): \(error.localizedDescription)"
            return
        }
        if let audio = file.resolveAudioURL(projectURL: url) {
            loadAudio(audio, project: (file, url, false))
        } else if let audio = locateMissingAudio(for: file, projectURL: url) {
            loadAudio(audio, project: (file, url, true))
        }
    }

    private func locateMissingAudio(for file: ProjectFile, projectURL: URL) -> URL? {
        let alert = NSAlert()
        alert.messageText = "The audio file for this project can't be found."
        alert.informativeText = file.audioPath
        alert.addButton(withTitle: "Locate…")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let panel = NSOpenPanel()
        panel.message = "Locate \(URL(fileURLWithPath: file.audioPath).lastPathComponent)"
        panel.allowedContentTypes = AudioLoader.openableTypes
        panel.directoryURL = projectURL.deletingLastPathComponent()
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func apply(_ file: ProjectFile) {
        var names: [UUID: String] = [:]
        let restored = file.markers.map { stored -> Marker in
            let marker = Marker(kind: stored.kind, time: clampTime(stored.time))
            if stored.kind == .inPoint, let name = stored.name, !name.isEmpty { names[marker.id] = name }
            return marker
        }
        setMarkers(restored)
        clipNames = names
        if let span = file.visibleDuration, span > 0 {
            visibleDuration = min(max(span, Self.minVisibleDuration), duration)
        }
        setVisibleStart(file.visibleStart ?? 0)
        gainDB = min(max(file.gainDB ?? 0, Self.gainRange.lowerBound), Self.gainRange.upperBound)
        if let playhead = file.playhead {
            currentTime = clampTime(playhead)
            playback?.currentTime = currentTime
        }
    }

    @discardableResult
    func saveProject() -> Bool {
        guard hasAudio else { NSSound.beep(); return false }
        guard let projectURL else { return saveProjectAs() }
        return writeProject(to: projectURL)
    }

    @discardableResult
    func saveProjectAs() -> Bool {
        guard hasAudio, let sourceURL else { NSSound.beep(); return false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.audioSlicerProject]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = (projectURL ?? sourceURL).deletingPathExtension().lastPathComponent
            + "." + ProjectFile.fileExtension
        panel.directoryURL = (projectURL ?? sourceURL).deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return writeProject(to: url)
    }

    private func writeProject(to url: URL) -> Bool {
        guard let sourceURL else { return false }
        let file = ProjectFile(
            audioPath: sourceURL.path,
            audioRelativePath: ProjectFile.relativePath(from: url.deletingLastPathComponent(), to: sourceURL),
            markers: markers.map {
                .init(kind: $0.kind, time: $0.time, name: $0.kind == .inPoint ? clipNames[$0.id] : nil)
            },
            playhead: currentTime,
            visibleStart: visibleStart,
            visibleDuration: visibleDuration,
            gainDB: gainDB
        )
        do {
            try file.write(to: url)
            projectURL = url
            hasUnsavedChanges = false
            return true
        } catch {
            errorMessage = "Could not save the project: \(error.localizedDescription)"
            return false
        }
    }

    /// Asks to save unsaved changes. Returns false if the user cancels.
    func confirmDiscardChanges() -> Bool {
        guard hasUnsavedChanges, hasAudio else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to “\(windowTitle)”?"
        alert.informativeText = "Your markers, clip names and volume setting will be lost if you don't save them."
        alert.addButton(withTitle: "Save…")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return saveProject()
        case .alertSecondButtonReturn:
            hasUnsavedChanges = false
            return true
        default:
            return false
        }
    }

    func attach(to window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        window.isDocumentEdited = hasUnsavedChanges
        window.representedURL = projectURL
        let closeGuard = WindowCloseGuard(original: window.delegate) { [weak self] in
            self?.confirmDiscardChanges() ?? true
        }
        self.closeGuard = closeGuard
        window.delegate = closeGuard
    }

    func cleanupTempFiles() {
        for url in tempFiles { try? FileManager.default.removeItem(at: url) }
        tempFiles = []
    }

    // MARK: - Playback

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func play(from start: TimeInterval? = nil) {
        guard let playback else { return }
        scrubStop?.cancel()
        if let start {
            currentTime = clampTime(start)
        } else if let section = selectedSection,
                  currentTime < section.start || currentTime >= section.end - 0.01 {
            currentTime = section.start
        }
        if currentTime >= duration - 0.01 { currentTime = 0 }
        lastPlayStart = currentTime
        playback.currentTime = currentTime
        do {
            try playback.play()
        } catch {
            errorMessage = "Could not start playback: \(error.localizedDescription)"
            return
        }
        isPlaying = true
        reveal(currentTime)
        startTimer()
    }

    /// Restarts the selected clip, or from where playback last started.
    func restartPlayback() {
        play(from: selectedSection?.start ?? lastPlayStart)
    }

    func pause() {
        timer?.invalidate()
        timer = nil
        guard let playback else { return }
        if isPlaying { currentTime = playback.currentTime }
        playback.pause()
        isPlaying = false
    }

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let playback, isPlaying else { return }
        let t = playback.currentTime
        if let section = selectedSection,
           currentTime >= section.start - 0.001, currentTime < section.end, t >= section.end {
            pause()
            currentTime = section.end
            return
        }
        currentTime = t
        if visibleDuration < duration,
           currentTime > visibleStart + visibleDuration * 0.95 || currentTime < visibleStart {
            setVisibleStart(currentTime - visibleDuration * 0.05)
        }
    }

    private func playbackStopped() {
        guard isPlaying else { return }
        timer?.invalidate()
        timer = nil
        isPlaying = false
        currentTime = playback?.currentTime ?? duration
    }

    /// Moves the playhead. With `audition`, plays a short snippet when paused so scrubbing is audible.
    func scrub(to time: TimeInterval, audition: Bool = false) {
        currentTime = clampTime(time)
        guard let playback else { return }
        playback.currentTime = currentTime
        guard audition, audibleScrub, !isPlaying else { return }
        try? playback.play()
        scrubStop?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isPlaying else { return }
            self.playback?.pause()
        }
        scrubStop = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: work)
    }

    func seek(by delta: TimeInterval) {
        scrub(to: currentTime + delta)
        reveal(currentTime)
    }

    func goTo(_ time: TimeInterval) {
        scrub(to: time)
        reveal(currentTime)
    }

    private func clampTime(_ t: TimeInterval) -> TimeInterval {
        min(max(0, t), duration)
    }

    // MARK: - Markers

    private func setMarkers(_ new: [Marker]) {
        markers = new.sorted { a, b in
            if a.time != b.time { return a.time < b.time }
            // At equal times an out closes the previous section before an in opens the next.
            return a.kind == .outPoint && b.kind == .inPoint
        }
    }

    private func rebuildSections() {
        var result: [Section] = []
        var unpaired = Set<UUID>()
        var pendingIn: Marker?
        for marker in markers {
            switch marker.kind {
            case .inPoint:
                if let pendingIn { unpaired.insert(pendingIn.id) }
                pendingIn = marker
            case .outPoint:
                if let open = pendingIn {
                    result.append(Section(index: result.count + 1, name: clipNames[open.id] ?? "",
                                          start: open.time, end: marker.time, inID: open.id, outID: marker.id))
                    pendingIn = nil
                } else {
                    unpaired.insert(marker.id)
                }
            }
        }
        if let pendingIn { unpaired.insert(pendingIn.id) }
        sections = result
        unpairedMarkerIDs = unpaired
    }

    func addMarker(_ kind: MarkerKind, at time: TimeInterval? = nil) {
        guard hasAudio else { return }
        let t = clampTime(time ?? currentTime)
        if let existing = markers.first(where: { $0.kind == kind && abs($0.time - t) < 0.0005 }) {
            selectedMarkerID = existing.id
            return
        }
        recordUndo()
        let marker = Marker(kind: kind, time: t)
        setMarkers(markers + [marker])
        selectedMarkerID = marker.id
    }

    func removeMarker(_ id: UUID) {
        guard markers.contains(where: { $0.id == id }) else { return }
        recordUndo()
        setMarkers(markers.filter { $0.id != id })
        if selectedMarkerID == id { selectedMarkerID = nil }
    }

    /// Removes the selected marker, or the marker under the playhead.
    func removeSelectedOrNearestMarker() {
        if let id = selectedMarkerID, markers.contains(where: { $0.id == id }) {
            removeMarker(id)
            return
        }
        let tolerance = max(visibleDuration * 0.01, 0.001)
        if let nearest = markers.min(by: { abs($0.time - currentTime) < abs($1.time - currentTime) }),
           abs(nearest.time - currentTime) <= tolerance {
            removeMarker(nearest.id)
        } else {
            NSSound.beep()
        }
    }

    func removeSection(_ section: Section) {
        recordUndo()
        setMarkers(markers.filter { $0.id != section.inID && $0.id != section.outID })
        if selectedMarkerID == section.inID || selectedMarkerID == section.outID { selectedMarkerID = nil }
        if selectedSectionID == section.id { selectedSectionID = nil }
    }

    func setName(_ name: String, for sectionID: UUID) {
        clipNames[sectionID] = name.isEmpty ? nil : name
    }

    /// Selects a clip and moves the playhead to its start (keeps playing if already playing).
    func selectSection(_ id: UUID?) {
        selectedSectionID = id
        guard let section = selectedSection else { return }
        goTo(section)
    }

    func deselectSection(unlessContaining time: TimeInterval) {
        if let section = selectedSection, time >= section.start, time <= section.end { return }
        selectedSectionID = nil
    }

    func clearMarkers() {
        guard !markers.isEmpty else { return }
        recordUndo()
        setMarkers([])
        selectedMarkerID = nil
    }

    func beginMarkerDrag() {
        dragSnapshot = markers
    }

    func moveMarker(_ id: UUID, to time: TimeInterval) {
        guard let index = markers.firstIndex(where: { $0.id == id }) else { return }
        if let snapshot = dragSnapshot {
            pushUndo(snapshot)
            dragSnapshot = nil
        }
        var new = markers
        new[index].time = clampTime(time)
        setMarkers(new)
    }

    func endMarkerDrag() {
        dragSnapshot = nil
    }

    func jumpToMarker(next: Bool) {
        let eps = 0.0005
        let target = next
            ? markers.first { $0.time > currentTime + eps }
            : markers.last { $0.time < currentTime - eps }
        guard let target else { NSSound.beep(); return }
        goTo(target.time)
        selectedMarkerID = target.id
    }

    func goTo(_ section: Section) {
        scrub(to: section.start)
        selectedMarkerID = section.inID
        if section.start < visibleStart || section.end > visibleStart + visibleDuration {
            let margin = section.duration < visibleDuration ? (visibleDuration - section.duration) / 2 : visibleDuration * 0.05
            setVisibleStart(section.start - margin)
        }
    }

    func playSection(_ section: Section) {
        selectedSectionID = section.id
        goTo(section)
        play(from: section.start)
    }

    // MARK: - Undo

    private func recordUndo() {
        pushUndo(markers)
    }

    private func pushUndo(_ snapshot: [Marker]) {
        undoStack.append(snapshot)
        if undoStack.count > 500 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        guard !showExportSheet, let previous = undoStack.popLast() else { NSSound.beep(); return }
        redoStack.append(markers)
        setMarkers(previous)
    }

    func redo() {
        guard !showExportSheet, let next = redoStack.popLast() else { NSSound.beep(); return }
        undoStack.append(markers)
        setMarkers(next)
    }

    // MARK: - Viewport

    func zoom(by factor: Double, around anchor: TimeInterval? = nil) {
        guard hasAudio, factor > 0, visibleDuration > 0 else { return }
        let visibleEnd = visibleStart + visibleDuration
        let anchor = anchor ?? ((currentTime >= visibleStart && currentTime <= visibleEnd)
                                ? currentTime : visibleStart + visibleDuration / 2)
        let newDuration = min(max(visibleDuration / factor, Self.minVisibleDuration), duration)
        let relative = (anchor - visibleStart) / visibleDuration
        visibleDuration = newDuration
        setVisibleStart(anchor - relative * newDuration)
    }

    func zoomToFit() {
        visibleDuration = duration
        visibleStart = 0
    }

    func pan(by seconds: TimeInterval) {
        setVisibleStart(visibleStart + seconds)
    }

    /// 0 = whole file visible, 1 = maximum zoom (logarithmic).
    var zoomLevel: Double {
        guard duration > Self.minVisibleDuration, visibleDuration > 0 else { return 0 }
        return log(duration / visibleDuration) / log(duration / Self.minVisibleDuration)
    }

    func setZoomLevel(_ level: Double) {
        guard duration > Self.minVisibleDuration, visibleDuration > 0 else { return }
        let target = duration * pow(Self.minVisibleDuration / duration, min(max(level, 0), 1))
        zoom(by: visibleDuration / target)
    }

    func reveal(_ time: TimeInterval) {
        if time < visibleStart || time > visibleStart + visibleDuration {
            setVisibleStart(time - visibleDuration * 0.1)
        }
    }

    func setVisibleStart(_ start: TimeInterval) {
        visibleStart = min(max(0, start), max(0, duration - visibleDuration))
    }

    // MARK: - Export

    func requestExport() {
        guard hasAudio else { return }
        if sections.isEmpty {
            errorMessage = "There are no sections to export. Set an in point (I) and an out point (O) first."
        } else {
            pause()
            showExportSheet = true
        }
    }

    // MARK: - Keyboard

    func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, self.handleKey(event) else { return event }
            return nil
        }
    }

    /// Space pressed: toggles playback.
    func spaceDown(at timestamp: TimeInterval) {
        if isPlaying {
            spacePressStart = nil
            pause()
        } else {
            play()
            spacePressStart = isPlaying ? timestamp : nil
        }
    }

    /// Space released: after a hold, stops and returns the playhead to where playback started.
    func spaceUp(at timestamp: TimeInterval) {
        defer { spacePressStart = nil }
        guard let pressed = spacePressStart, timestamp - pressed >= Self.spaceHoldThreshold else { return }
        pause()
        goTo(lastPlayStart)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        // Leave keys alone in text fields, sheets, panels and menus' modal loops.
        guard hasAudio, !showExportSheet, NSApp.modalWindow == nil,
              let window = event.window, window.isKeyWindow, !(window is NSPanel), window.attachedSheet == nil,
              !(window.firstResponder is NSText) else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        guard modifiers.isEmpty else { return false }
        let shift = event.modifierFlags.contains(.shift)

        if event.type == .keyUp {
            guard event.keyCode == 49 else { return false }
            spaceUp(at: event.timestamp)
            return true
        }

        switch event.keyCode {
        case 49:                                                 // space
            if !event.isARepeat { spaceDown(at: event.timestamp) }
            return true
        case 123: seek(by: shift ? -10 : -1); return true        // left
        case 124: seek(by: shift ? 10 : 1); return true          // right
        case 51, 117: removeSelectedOrNearestMarker(); return true // delete, forward delete
        case 115: goTo(0); return true                           // home
        case 119: goTo(duration); return true                    // end
        case 53: selectedMarkerID = nil; selectedSectionID = nil; return true // escape
        default: break
        }

        switch event.charactersIgnoringModifiers?.lowercased() {
        case "i": addMarker(.inPoint); return true
        case "o": addMarker(.outPoint); return true
        case "x": removeSelectedOrNearestMarker(); return true
        case "[": jumpToMarker(next: false); return true
        case "]": jumpToMarker(next: true); return true
        case "=", "+": zoom(by: 2); return true
        case "-": zoom(by: 0.5); return true
        default: return false
        }
    }
}
