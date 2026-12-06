import AppKit
import SwiftUI

@main
struct AudioSlicerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = SlicerModel.shared

    var body: some Scene {
        Window("AudioSlicer", id: "main") {
            ContentView(model: model)
                .onAppear { model.installKeyMonitor() }
        }
        .commands { AppCommands(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (swift run) rather than an .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        SlicerModel.shared.confirmDiscardChanges() ? .terminateNow : .terminateCancel
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { SlicerModel.shared.open(url) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SlicerModel.shared.cleanupTempFiles()
    }
}

/// Wraps SwiftUI's window delegate to ask about unsaved changes before closing, forwarding everything else.
final class WindowCloseGuard: NSObject, NSWindowDelegate {
    private weak var original: NSWindowDelegate?
    private let shouldClose: () -> Bool

    init(original: NSWindowDelegate?, shouldClose: @escaping () -> Bool) {
        self.original = original
        self.shouldClose = shouldClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        shouldClose() && (original?.windowShouldClose?(sender) ?? true)
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        original?.responds(to: aSelector) == true ? original : super.forwardingTarget(for: aSelector)
    }
}

/// Reports the NSWindow hosting a SwiftUI view.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView { ReportingView(onWindow: onWindow) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ReportingView: NSView {
        let onWindow: (NSWindow) -> Void

        init(onWindow: @escaping (NSWindow) -> Void) {
            self.onWindow = onWindow
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // Defer so SwiftUI has installed its own window delegate first.
            DispatchQueue.main.async { self.onWindow(window) }
        }
    }
}

/// Not observing the model on purpose: commands would otherwise rebuild on every playhead tick.
struct AppCommands: Commands {
    let model: SlicerModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { model.showOpenPanel() }
                .keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save Project") { model.saveProject() }
                .keyboardShortcut("s")
            Button("Save Project As…") { model.saveProjectAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Divider()
            Button("Export Sections…") { model.requestExport() }
                .keyboardShortcut("e")
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo Marker Change") { model.undo() }
                .keyboardShortcut("z")
            Button("Redo Marker Change") { model.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandMenu("Markers") {
            Button("Set In Point  (I)") { model.addMarker(.inPoint) }
            Button("Set Out Point  (O)") { model.addMarker(.outPoint) }
            Button("Remove Marker  (X)") { model.removeSelectedOrNearestMarker() }
            Divider()
            Button("Previous Marker  ([)") { model.jumpToMarker(next: false) }
            Button("Next Marker  (])") { model.jumpToMarker(next: true) }
            Divider()
            Button("Clear All Markers") { model.clearMarkers() }
        }
        CommandMenu("Playback") {
            Button("Play / Pause  (Space)") { model.togglePlay() }
            Button("Restart  (Space Space)") { model.restartPlayback() }
            Button("Go to Start") { model.goTo(0) }
            Divider()
            Button("Zoom In") { model.zoom(by: 2) }
                .keyboardShortcut("=")
            Button("Zoom Out") { model.zoom(by: 0.5) }
                .keyboardShortcut("-")
            Button("Zoom to Fit") { model.zoomToFit() }
                .keyboardShortcut("0")
        }
    }
}
