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

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { SlicerModel.shared.open(url) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SlicerModel.shared.cleanupTempFiles()
    }
}

/// Not observing the model on purpose: commands would otherwise rebuild on every playhead tick.
struct AppCommands: Commands {
    let model: SlicerModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { model.showOpenPanel() }
                .keyboardShortcut("o")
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
