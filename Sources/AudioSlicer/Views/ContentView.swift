import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var model: SlicerModel
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            if model.hasAudio {
                VSplitView {
                    VStack(spacing: 0) {
                        OverviewView(model: model)
                            .frame(height: 36)
                        Divider()
                        WaveformView(model: model)
                    }
                    .frame(minHeight: 220, idealHeight: 380)
                    SectionListView(model: model)
                        .frame(minHeight: 110, idealHeight: 180)
                }
            } else {
                emptyState
            }
            Divider()
            TransportBar(model: model)
        }
        .frame(minWidth: 980, minHeight: 460)
        .overlay {
            if model.isLoading {
                ProgressView("Loading audio…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { model.open(url) }
            }
            return true
        }
        .toolbar {
            ToolbarItemGroup {
                Button { model.showOpenPanel() } label: {
                    Label("Open", systemImage: "folder")
                }
                .help("Open an audio file or project (⌘O)")
                Button { model.saveProject() } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                }
                .help("Save the project (⌘S)")
                .disabled(!model.hasAudio)
                Button { model.requestExport() } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export all sections as numbered files (⌘E)")
                .disabled(model.sections.isEmpty)
            }
        }
        .navigationTitle(model.windowTitle)
        .navigationSubtitle(model.projectURL != nil ? model.sourceURL?.lastPathComponent ?? "" : "")
        .background(WindowAccessor { model.attach(to: $0) })
        .alert("AudioSlicer", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(isPresented: $model.showExportSheet) {
            ExportSheet(model: model)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("Drop an audio file here")
                .font(.title2)
            Button("Open Audio File…") { model.showOpenPanel() }
                .controlSize(.large)
            Text("WAV, AIFF, CAF, MP3, AAC/M4A, ALAC, FLAC" + (model.ffmpegPath != nil ? ", Ogg, Opus, WMA and more via ffmpeg" : ""))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TransportBar: View {
    @ObservedObject var model: SlicerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 22)
                }
                .help("Play / Pause (Space)")

                Text("\(formatTime(model.currentTime)) / \(formatTime(model.duration))")
                    .font(.system(.body, design: .monospaced))
                    .frame(minWidth: 190, alignment: .leading)

                Divider().frame(height: 18)

                Button { model.addMarker(.inPoint) } label: {
                    Label("Set In", systemImage: "arrow.right.to.line")
                }
                .help("Set an in point at the playhead (I)")
                Button { model.addMarker(.outPoint) } label: {
                    Label("Set Out", systemImage: "arrow.left.to.line")
                }
                .help("Set an out point at the playhead (O)")
                Button { model.removeSelectedOrNearestMarker() } label: {
                    Label("Remove", systemImage: "delete.left")
                }
                .help("Remove the selected marker, or the marker at the playhead (X / Delete)")

                Spacer()

                VolumeControl(model: model)

                Divider().frame(height: 18)

                Toggle(isOn: $model.audibleScrub) {
                    Image(systemName: model.audibleScrub ? "speaker.wave.2" : "speaker.slash")
                }
                .toggleStyle(.button)
                .help("Audible scrubbing")

                Button { model.zoom(by: 0.5) } label: { Image(systemName: "minus.magnifyingglass") }
                    .help("Zoom out (-)")
                Slider(value: Binding(get: { model.zoomLevel }, set: { model.setZoomLevel($0) }), in: 0...1)
                    .frame(width: 120)
                    .help("Zoom")
                Button { model.zoom(by: 2) } label: { Image(systemName: "plus.magnifyingglass") }
                    .help("Zoom in (=)")
                Button { model.zoomToFit() } label: { Image(systemName: "arrow.left.and.right.square") }
                    .help("Zoom to fit (⌘0)")
            }
            Text("Space play/pause (stops at end of selected clip) · hold Space to preview, release to return · I in · O out · X/⌫ remove marker · drag markers to move · ⌥-click or right-click a marker to remove · [ ] previous/next marker · ←/→ seek (⇧ ×10) · scroll or pinch to zoom · horizontal scroll or drag the overview to pan · Esc deselect")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .disabled(!model.hasAudio)
    }
}

struct VolumeControl: View {
    @ObservedObject var model: SlicerModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.wave.3")
                .foregroundStyle(.secondary)
            Slider(value: $model.gainDB, in: SlicerModel.gainRange, step: 0.5)
                .frame(width: 110)
            Text(String(format: "%+.1f dB", model.gainDB))
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(model.isClipping ? Color.red : Color.primary)
                .frame(width: 76, alignment: .trailing)
                .onTapGesture(count: 2) { model.gainDB = 0 }
        }
        .help(model.isClipping
              ? "Volume: the loudest peaks will clip (shown in red on the waveform). Double-click the value to reset."
              : "Volume, applied to playback and exported clips. Double-click the value to reset.")
    }
}

struct SectionListView: View {
    @ObservedObject var model: SlicerModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sections (\(model.sections.count))")
                    .font(.headline)
                Spacer()
                Button("Clear Markers") { model.clearMarkers() }
                    .disabled(model.markers.isEmpty)
                Button("Export…") { model.requestExport() }
                    .disabled(model.sections.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
            if model.sections.isEmpty {
                Text("No sections yet. Move the playhead and press I to set an in point, then O to set an out point.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
            } else {
                List(model.sections, selection: Binding(
                    get: { model.selectedSectionID },
                    set: { model.selectSection($0) }
                )) { section in
                    row(section)
                }
                .listStyle(.inset)
            }
        }
    }

    private func row(_ section: Section) -> some View {
        let containsPlayhead = model.currentTime >= section.start && model.currentTime < section.end
        return HStack(spacing: 14) {
            Text(String(format: "%02d", section.index))
                .font(.system(.body, design: .monospaced).bold())
                .foregroundStyle(Color.green)
            TextField("Untitled", text: Binding(
                get: { model.clipNames[section.id] ?? "" },
                set: { model.setName($0, for: section.id) }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(width: 200)
            .onSubmit { NSApp.keyWindow?.makeFirstResponder(nil) }
            Text("\(formatTime(section.start)) → \(formatTime(section.end))")
                .font(.system(.body, design: .monospaced))
            Text(formatTime(section.duration))
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
            Spacer()
            Button { model.playSection(section) } label: { Image(systemName: "play.circle") }
                .buttonStyle(.borderless)
                .help("Play this section")
            Button { model.removeSection(section) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Remove this section's markers")
        }
        .padding(.vertical, 2)
        .listRowBackground(containsPlayhead ? Color.green.opacity(0.15) : Color.clear)
    }
}
