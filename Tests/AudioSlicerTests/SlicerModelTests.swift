import Foundation
import Testing
@testable import AudioSlicer

/// Exercises the app model end to end against a real (generated) audio file.
@MainActor
@Suite("Slicer model")
struct SlicerModelTests {
    private func loadedModel(seconds: Double = 10) async throws -> (SlicerModel, URL) {
        let dir = try Fixtures.tempDirectory()
        let url = try Fixtures.sine(at: dir.appendingPathComponent("audio.wav"), seconds: seconds)
        let model = SlicerModel()
        model.open(url)
        try await waitUntil { !model.isLoading }
        #expect(model.hasAudio)
        #expect(model.errorMessage == nil)
        return (model, url)
    }

    // MARK: Loading

    @Test func loadsAudioAndResetsState() async throws {
        let (model, url) = try await loadedModel()

        #expect(model.sourceURL == url)
        #expect(abs(model.duration - 10) < 1e-6)
        #expect(model.currentTime == 0)
        #expect(model.visibleStart == 0)
        #expect(model.visibleDuration == model.duration)
        #expect(model.markers.isEmpty)
        #expect(!model.hasUnsavedChanges)
    }

    @Test func reportsUnreadableFiles() async throws {
        let dir = try Fixtures.tempDirectory()
        let url = dir.appendingPathComponent("broken.wav")
        try Data("nope".utf8).write(to: url)
        let model = SlicerModel()

        model.open(url)
        try await waitUntil { !model.isLoading }

        #expect(!model.hasAudio)
        #expect(model.errorMessage?.contains("broken.wav") == true)
    }

    // MARK: Markers and sections

    @Test func pairsInAndOutIntoSections() async throws {
        let (model, _) = try await loadedModel()

        model.addMarker(.inPoint, at: 1)
        model.addMarker(.outPoint, at: 2)
        model.addMarker(.inPoint, at: 4)
        model.addMarker(.outPoint, at: 6)

        #expect(model.sections.map(\.start) == [1, 4])
        #expect(model.sections.map(\.end) == [2, 6])
        #expect(model.sections.map(\.index) == [1, 2])
        #expect(model.unpairedMarkerIDs.isEmpty)
    }

    @Test func markersAreKeptSortedRegardlessOfInsertionOrder() async throws {
        let (model, _) = try await loadedModel()

        model.addMarker(.outPoint, at: 5)
        model.addMarker(.inPoint, at: 2)

        #expect(model.markers.map(\.time) == [2, 5])
        #expect(model.sections.count == 1)
    }

    @Test func laterInPointWinsAndEarlierIsUnpaired() async throws {
        let (model, _) = try await loadedModel()

        model.addMarker(.inPoint, at: 1)
        let firstIn = model.selectedMarkerID!
        model.addMarker(.inPoint, at: 2)
        model.addMarker(.outPoint, at: 3)

        #expect(model.sections.count == 1)
        #expect(model.sections[0].start == 2)
        #expect(model.unpairedMarkerIDs == [firstIn])
    }

    @Test func outWithoutInIsUnpaired() async throws {
        let (model, _) = try await loadedModel()

        model.addMarker(.outPoint, at: 1)

        #expect(model.sections.isEmpty)
        #expect(model.unpairedMarkerIDs.count == 1)
    }

    @Test func backToBackSectionsCanShareAPosition() async throws {
        let (model, _) = try await loadedModel()

        model.addMarker(.inPoint, at: 1)
        model.addMarker(.inPoint, at: 2)
        model.addMarker(.outPoint, at: 2)
        model.addMarker(.outPoint, at: 3)

        #expect(model.sections.map(\.start) == [1, 2])
        #expect(model.sections.map(\.end) == [2, 3])
    }

    @Test func ignoresDuplicateMarkersAndClampsToFile() async throws {
        let (model, _) = try await loadedModel()

        model.addMarker(.inPoint, at: 1)
        model.addMarker(.inPoint, at: 1)
        model.addMarker(.outPoint, at: -5)
        model.addMarker(.outPoint, at: 99)

        #expect(model.markers.count == 3)
        #expect(model.markers.map(\.time) == [0, 1, model.duration])
    }

    @Test func addsMarkersAtThePlayhead() async throws {
        let (model, _) = try await loadedModel()

        model.goTo(3.5)
        model.addMarker(.inPoint)

        #expect(model.markers.first?.time == 3.5)
        #expect(model.selectedMarkerID == model.markers.first?.id)
    }

    @Test func removesSelectedThenNearestMarker() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)
        model.addMarker(.outPoint, at: 2)

        model.removeSelectedOrNearestMarker()
        #expect(model.markers.map(\.kind) == [.inPoint])

        model.goTo(1)
        model.removeSelectedOrNearestMarker()
        #expect(model.markers.isEmpty)
    }

    @Test func doesNotRemoveDistantMarkers() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 8)
        model.selectedMarkerID = nil

        model.goTo(1)
        model.removeSelectedOrNearestMarker()

        #expect(model.markers.count == 1)
    }

    @Test func removesWholeSections() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)
        model.addMarker(.outPoint, at: 2)
        model.addMarker(.inPoint, at: 3)
        model.addMarker(.outPoint, at: 4)

        model.removeSection(model.sections[0])

        #expect(model.markers.map(\.time) == [3, 4])
        #expect(model.sections.first?.index == 1)
    }

    @Test func movingMarkersRePairsAndClamps() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)
        let inID = model.selectedMarkerID!
        model.addMarker(.outPoint, at: 2)

        model.beginMarkerDrag()
        model.moveMarker(inID, to: 3)
        model.endMarkerDrag()
        #expect(model.sections.isEmpty)

        model.moveMarker(inID, to: -1)
        #expect(model.markers.first?.time == 0)
        #expect(model.sections.first?.start == 0)
    }

    @Test func clearsAllMarkers() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)
        model.addMarker(.outPoint, at: 2)

        model.clearMarkers()

        #expect(model.markers.isEmpty)
        #expect(model.sections.isEmpty)
    }

    @Test func jumpsBetweenMarkers() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 2)
        model.addMarker(.outPoint, at: 5)

        model.jumpToMarker(next: true)
        #expect(model.currentTime == 2)
        model.jumpToMarker(next: true)
        #expect(model.currentTime == 5)
        model.jumpToMarker(next: false)
        #expect(model.currentTime == 2)
        #expect(model.selectedMarkerID == model.markers[0].id)
    }

    // MARK: Undo

    @Test func undoAndRedoMarkerChanges() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)
        model.addMarker(.outPoint, at: 2)

        model.undo()
        #expect(model.markers.map(\.time) == [1])
        model.undo()
        #expect(model.markers.isEmpty)
        model.redo()
        model.redo()
        #expect(model.markers.map(\.time) == [1, 2])
    }

    @Test func markerDragIsASingleUndoStep() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)
        let id = model.selectedMarkerID!

        model.beginMarkerDrag()
        model.moveMarker(id, to: 2)
        model.moveMarker(id, to: 3)
        model.endMarkerDrag()
        model.undo()

        #expect(model.markers.map(\.time) == [1])
    }

    @Test func clickingAMarkerWithoutMovingItAddsNoUndoStep() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)

        model.beginMarkerDrag()
        model.endMarkerDrag()
        model.undo()

        #expect(model.markers.isEmpty)
    }

    // MARK: Clip names

    @Test func namesClipsAndKeepsNamesAcrossUndo() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 1)
        model.addMarker(.outPoint, at: 2)
        let id = model.sections[0].id

        model.setName("Intro", for: id)
        #expect(model.sections[0].name == "Intro")

        model.addMarker(.inPoint, at: 5)
        model.undo()
        #expect(model.sections[0].name == "Intro")

        model.setName("", for: id)
        #expect(model.sections[0].name == "")
        #expect(model.clipNames[id] == nil)
    }

    // MARK: Selection

    @Test func selectingAClipMovesThePlayheadToItsStart() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 3)
        model.addMarker(.outPoint, at: 4)
        let section = model.sections[0]

        model.selectSection(section.id)

        #expect(model.selectedSection == section)
        #expect(model.currentTime == 3)
    }

    @Test func clickingOutsideTheSelectedClipDeselectsIt() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 3)
        model.addMarker(.outPoint, at: 4)
        model.selectSection(model.sections[0].id)

        model.deselectSection(unlessContaining: 3.5)
        #expect(model.selectedSectionID != nil)
        model.deselectSection(unlessContaining: 6)
        #expect(model.selectedSectionID == nil)
    }

    @Test func removingTheSelectedClipClearsSelection() async throws {
        let (model, _) = try await loadedModel()
        model.addMarker(.inPoint, at: 3)
        model.addMarker(.outPoint, at: 4)
        model.selectSection(model.sections[0].id)

        model.removeSection(model.sections[0])

        #expect(model.selectedSectionID == nil)
    }

    // MARK: Zoom and scrolling

    @Test func zoomsAroundAnAnchorWithinLimits() async throws {
        let (model, _) = try await loadedModel()

        model.zoom(by: 2, around: 5)
        #expect(abs(model.visibleDuration - 5) < 1e-9)
        #expect(abs(model.visibleStart - 2.5) < 1e-9)

        model.zoom(by: 1_000_000)
        #expect(model.visibleDuration == SlicerModel.minVisibleDuration)

        model.zoom(by: 0.000_001)
        #expect(model.visibleDuration == model.duration)
        #expect(model.visibleStart == 0)
    }

    @Test func zoomLevelMapsToVisibleDuration() async throws {
        let (model, _) = try await loadedModel()

        #expect(model.zoomLevel == 0)
        model.setZoomLevel(1)
        #expect(abs(model.visibleDuration - SlicerModel.minVisibleDuration) < 1e-9)
        model.setZoomLevel(0.5)
        #expect(abs(model.zoomLevel - 0.5) < 1e-9)
        model.zoomToFit()
        #expect(model.visibleDuration == model.duration)
    }

    @Test func panningStaysInsideTheFile() async throws {
        let (model, _) = try await loadedModel()
        model.zoom(by: 4, around: 0)

        model.pan(by: -100)
        #expect(model.visibleStart == 0)
        model.pan(by: 100)
        #expect(abs(model.visibleStart - (model.duration - model.visibleDuration)) < 1e-9)
    }

    @Test func seekingRevealsThePlayhead() async throws {
        let (model, _) = try await loadedModel()
        model.zoom(by: 10, around: 0)

        model.goTo(8)

        #expect(model.visibleStart <= 8)
        #expect(model.visibleStart + model.visibleDuration >= 8)
    }

    // MARK: Projects

    @Test func tracksUnsavedChanges() async throws {
        let (model, _) = try await loadedModel()
        #expect(!model.hasUnsavedChanges)

        model.zoom(by: 2)
        model.goTo(3)
        #expect(!model.hasUnsavedChanges)

        model.addMarker(.inPoint, at: 1)
        #expect(model.hasUnsavedChanges)
    }

    @Test func opensProjectsAndSavesChanges() async throws {
        let dir = try Fixtures.tempDirectory()
        let audio = try Fixtures.sine(at: dir.appendingPathComponent("audio.wav"), seconds: 10)
        let projectURL = dir.appendingPathComponent("test.audioslicer")
        try ProjectFile(audioPath: audio.path, audioRelativePath: "audio.wav",
                        markers: [.init(kind: .inPoint, time: 1, name: "Intro"), .init(kind: .outPoint, time: 2)],
                        playhead: 1.5, visibleStart: 1, visibleDuration: 4).write(to: projectURL)
        let model = SlicerModel()

        model.open(projectURL)
        try await waitUntil { !model.isLoading }

        #expect(model.projectURL == projectURL)
        #expect(model.windowTitle == "test")
        #expect(model.sections.count == 1)
        #expect(model.sections[0].name == "Intro")
        #expect(model.currentTime == 1.5)
        #expect(model.visibleStart == 1)
        #expect(model.visibleDuration == 4)
        #expect(!model.hasUnsavedChanges)

        model.addMarker(.inPoint, at: 5)
        model.addMarker(.outPoint, at: 6)
        model.setName("Outro", for: model.sections[1].id)
        #expect(model.hasUnsavedChanges)
        #expect(model.saveProject())
        #expect(!model.hasUnsavedChanges)

        let saved = try ProjectFile.read(from: projectURL)
        #expect(saved.markers.map(\.time) == [1, 2, 5, 6])
        #expect(saved.markers.compactMap(\.name) == ["Intro", "Outro"])
        #expect(saved.audioRelativePath == "audio.wav")
    }

    @Test func confirmingWithoutChangesDoesNotPrompt() async throws {
        let (model, _) = try await loadedModel()
        #expect(model.confirmDiscardChanges())
    }

    // MARK: Space bar

    private func mutedModel() async throws -> SlicerModel {
        let (model, _) = try await loadedModel()
        model.gainDB = -96
        return model
    }

    @Test(.enabled(if: Fixtures.hasAudioOutput, "requires an audio output device"))
    func tappingSpaceTogglesPlayback() async throws {
        let model = try await mutedModel()
        model.goTo(2)

        model.spaceDown(at: 10)
        model.spaceUp(at: 10.1)
        #expect(model.isPlaying)

        try await Task.sleep(nanoseconds: 200_000_000)
        model.spaceDown(at: 11)
        model.spaceUp(at: 11.5)
        #expect(!model.isPlaying)
        #expect(model.currentTime > 2)
    }

    @Test(.enabled(if: Fixtures.hasAudioOutput, "requires an audio output device"))
    func holdingSpaceReturnsToTheStartOnRelease() async throws {
        let model = try await mutedModel()
        model.goTo(2)

        model.spaceDown(at: 10)
        try await Task.sleep(nanoseconds: 200_000_000)
        model.spaceUp(at: 10 + SlicerModel.spaceHoldThreshold)

        #expect(!model.isPlaying)
        #expect(model.currentTime == 2)
    }

    @Test(.enabled(if: Fixtures.hasAudioOutput, "requires an audio output device"))
    func holdingSpaceOnASelectedClipReturnsToTheClipStart() async throws {
        let model = try await mutedModel()
        model.addMarker(.inPoint, at: 3)
        model.addMarker(.outPoint, at: 4)
        model.selectSection(model.sections[0].id)
        model.goTo(8)

        model.spaceDown(at: 10)
        try await Task.sleep(nanoseconds: 100_000_000)
        model.spaceUp(at: 11)

        #expect(model.currentTime == 3)
    }

    // MARK: Volume

    @Test func volumeIsAnUnsavedChangeAndDetectsClipping() async throws {
        let (model, _) = try await loadedModel()
        #expect(model.gainDB == 0)
        #expect(!model.isClipping)

        model.gainDB = 6
        #expect(model.hasUnsavedChanges)
        #expect(abs(model.gainLinear - 1.9953) < 0.001)
        #expect(!model.isClipping)

        model.gainDB = 6.5
        #expect(model.isClipping)
    }

    @Test func savesAndRestoresVolumeWithTheProject() async throws {
        let dir = try Fixtures.tempDirectory()
        let audio = try Fixtures.sine(at: dir.appendingPathComponent("audio.wav"), seconds: 2)
        let projectURL = dir.appendingPathComponent("v.audioslicer")
        try ProjectFile(audioPath: audio.path, audioRelativePath: "audio.wav", markers: [], gainDB: -4.5).write(to: projectURL)
        let model = SlicerModel()

        model.open(projectURL)
        try await waitUntil { !model.isLoading }
        #expect(model.gainDB == -4.5)
        #expect(!model.hasUnsavedChanges)

        model.gainDB = 3
        #expect(model.saveProject())
        #expect(try ProjectFile.read(from: projectURL).gainDB == 3)
    }

    @Test func openingAnotherFileResetsVolume() async throws {
        let dir = try Fixtures.tempDirectory()
        let audio = try Fixtures.sine(at: dir.appendingPathComponent("a.wav"), seconds: 1)
        let projectURL = dir.appendingPathComponent("a.audioslicer")
        try ProjectFile(audioPath: audio.path, markers: [], gainDB: 5).write(to: projectURL)
        let model = SlicerModel()
        model.open(projectURL)
        try await waitUntil { !model.isLoading }
        #expect(model.gainDB == 5)

        model.open(try Fixtures.sine(at: dir.appendingPathComponent("b.wav"), seconds: 1))
        try await waitUntil { !model.isLoading }

        #expect(model.gainDB == 0)
        #expect(model.projectURL == nil)
    }
}
