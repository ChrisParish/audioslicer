import AppKit
import SwiftUI

struct ExportSheet: View {
    @ObservedObject var model: SlicerModel
    @Environment(\.dismiss) private var dismiss

    @AppStorage("exportFormat") private var formatRaw = ExportFormat.wav.rawValue
    @AppStorage("exportBitDepth") private var bitDepth = 24
    @AppStorage("exportBitrate") private var bitrate = 256
    @AppStorage("exportFolder") private var folderPath = ""
    @AppStorage("exportNormalize") private var normalize = false
    @AppStorage("exportNormalizePeak") private var normalizePeak = -1.0
    @State private var prefix = ""
    @State private var isExporting = false
    @State private var completed = 0
    @State private var exportedURLs: [URL]?
    @State private var exportError: String?

    private var format: ExportFormat { ExportFormat(rawValue: formatRaw) ?? .wav }
    private var availableFormats: [ExportFormat] {
        ExportFormat.allCases.filter { model.canExport($0) }
    }

    private var ffmpegNote: String? {
        if model.ffmpegPath == nil {
            return "Install ffmpeg (brew install ffmpeg) to enable MP3, Ogg Vorbis and Opus export."
        }
        let missing = ExportFormat.allCases.filter { $0.requiresFFmpeg && !model.canExport($0) }
        guard !missing.isEmpty else { return nil }
        return "Your ffmpeg can't encode \(missing.map(\.label).joined(separator: ", ")). Install a full build (brew install ffmpeg) to enable it."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Export \(model.sections.count) Section\(model.sections.count == 1 ? "" : "s")")
                .font(.title2.bold())

            if let urls = exportedURLs {
                finished(urls)
            } else {
                form
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear(perform: prepare)
        .onChange(of: formatRaw) { _, _ in normalizeOptions() }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            Form {
                Picker("Format", selection: $formatRaw) {
                    ForEach(availableFormats) { Text($0.label).tag($0.rawValue) }
                }
                if !format.bitDepths.isEmpty {
                    Picker("Bit depth", selection: $bitDepth) {
                        ForEach(format.bitDepths, id: \.self) { Text($0 == 32 ? "32-bit float" : "\($0)-bit").tag($0) }
                    }
                }
                if !format.bitrates.isEmpty {
                    Picker("Bitrate", selection: $bitrate) {
                        ForEach(format.bitrates, id: \.self) { Text(format == .ogg ? "~\($0) kbps (VBR)" : "\($0) kbps").tag($0) }
                    }
                }
                TextField("File name prefix", text: $prefix)
                Toggle("Normalize each clip", isOn: $normalize)
                if normalize {
                    Picker("Peak level", selection: $normalizePeak) {
                        ForEach([0.0, -0.1, -0.3, -1, -3, -6], id: \.self) {
                            Text($0 == 0 ? "0 dBFS" : String(format: "%g dBFS", $0)).tag($0)
                        }
                    }
                }
                LabeledContent("Folder") {
                    HStack {
                        Text(folderPath.isEmpty ? "Not set" : (folderPath as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Choose…", action: chooseFolder)
                    }
                }
            }

            if let job = makeJob(), let first = job.destinations.first, let last = job.destinations.last {
                Text(first == last ? first.lastPathComponent : "\(first.lastPathComponent) … \(last.lastPathComponent)")
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
            }
            if let note = levelNote {
                Text(note.text)
                    .font(.caption)
                    .foregroundStyle(note.warning ? Color.orange : Color.secondary)
            }
            if let ffmpegNote {
                Text(ffmpegNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let exportError {
                Text(exportError)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            HStack {
                if isExporting {
                    ProgressView(value: Double(completed), total: Double(max(model.sections.count, 1)))
                        .frame(width: 200)
                    Text("\(completed) of \(model.sections.count)")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isExporting)
                Button("Export", action: startExport)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isExporting || folderPath.isEmpty || model.sections.isEmpty)
            }
        }
    }

    private func finished(_ urls: [URL]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Exported \(urls.count) file\(urls.count == 1 ? "" : "s").", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            HStack {
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var levelNote: (text: String, warning: Bool)? {
        if normalize {
            let ignored = model.gainDB != 0 ? " The volume setting is ignored." : ""
            return ("Each clip's loudest peak is set to \(String(format: "%g", normalizePeak)) dBFS.\(ignored)", false)
        }
        guard model.gainDB != 0 else { return nil }
        let volume = String(format: "%+.1f dB", model.gainDB)
        if model.isClipping {
            let fate = (format == .wav || format == .caf) && bitDepth == 32
                ? "kept above full scale in 32-bit float" : "clipped"
            return ("Volume \(volume) is applied. The loudest peaks will be \(fate). Consider normalizing instead.", true)
        }
        return ("Volume \(volume) is applied to every clip.", false)
    }

    private func prepare() {
        prefix = model.sourceURL?.deletingPathExtension().lastPathComponent ?? "section"
        if folderPath.isEmpty || !FileManager.default.fileExists(atPath: folderPath),
           let folder = model.sourceURL?.deletingLastPathComponent() {
            folderPath = folder.path
        }
        if !availableFormats.contains(format) { formatRaw = ExportFormat.wav.rawValue }
        normalizeOptions()
    }

    private func normalizeOptions() {
        if !format.bitDepths.isEmpty, !format.bitDepths.contains(bitDepth) { bitDepth = format.defaultBitDepth }
        if !format.bitrates.isEmpty, !format.bitrates.contains(bitrate) { bitrate = format.defaultBitrate }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if !folderPath.isEmpty { panel.directoryURL = URL(fileURLWithPath: folderPath) }
        if panel.runModal() == .OK, let url = panel.url {
            folderPath = url.path
        }
    }

    private func makeJob() -> ExportJob? {
        guard let source = model.audioURL, !folderPath.isEmpty else { return nil }
        return ExportJob(sourceURL: source, sections: model.sections, format: format, bitDepth: bitDepth,
                         bitrateKbps: bitrate, folder: URL(fileURLWithPath: folderPath, isDirectory: true),
                         prefix: prefix, ffmpegPath: model.ffmpegPath, gainDB: model.gainDB,
                         normalizePeakDB: normalize ? normalizePeak : nil)
    }

    private func startExport() {
        guard let job = makeJob() else { return }
        let existing = job.destinations.filter { FileManager.default.fileExists(atPath: $0.path) }
        if !existing.isEmpty {
            let alert = NSAlert()
            alert.messageText = "\(existing.count) file\(existing.count == 1 ? " already exists" : "s already exist")."
            alert.informativeText = "Do you want to replace \(existing.count == 1 ? "it" : "them")?"
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        exportError = nil
        completed = 0
        isExporting = true
        Task.detached(priority: .userInitiated) {
            do {
                let urls = try Exporter.run(job) { count in
                    DispatchQueue.main.async { completed = count }
                }
                await MainActor.run {
                    isExporting = false
                    exportedURLs = urls
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    exportError = error.localizedDescription
                }
            }
        }
    }
}
