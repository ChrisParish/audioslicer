import Foundation
import Testing
@testable import AudioSlicer

@Suite("Project files")
struct ProjectFileTests {
    private func sample(audioPath: String, relative: String?) -> ProjectFile {
        ProjectFile(audioPath: audioPath, audioRelativePath: relative,
                    markers: [.init(kind: .inPoint, time: 1.5, name: "Intro"), .init(kind: .outPoint, time: 3)],
                    playhead: 2, visibleStart: 0.5, visibleDuration: 10, gainDB: -3.5)
    }

    @Test func roundTrips() throws {
        let dir = try Fixtures.tempDirectory()
        let url = dir.appendingPathComponent("p.audioslicer")

        try sample(audioPath: "/a/b.wav", relative: "b.wav").write(to: url)
        let back = try ProjectFile.read(from: url)

        #expect(back.audioPath == "/a/b.wav")
        #expect(back.audioRelativePath == "b.wav")
        #expect(back.markers.map(\.kind) == [.inPoint, .outPoint])
        #expect(back.markers.map(\.time) == [1.5, 3])
        #expect(back.markers.map(\.name) == ["Intro", nil])
        #expect(back.playhead == 2)
        #expect(back.visibleStart == 0.5)
        #expect(back.visibleDuration == 10)
        #expect(back.gainDB == -3.5)
    }

    @Test func readsProjectsWithoutOptionalFields() throws {
        let dir = try Fixtures.tempDirectory()
        let url = dir.appendingPathComponent("minimal.audioslicer")
        try Data(#"{"version": 1, "audioPath": "/a.wav", "markers": []}"#.utf8).write(to: url)

        let project = try ProjectFile.read(from: url)

        #expect(project.gainDB == nil)
        #expect(project.playhead == nil)
    }

    @Test func writesReadableJSON() throws {
        let dir = try Fixtures.tempDirectory()
        let url = dir.appendingPathComponent("p.audioslicer")
        try sample(audioPath: "/a/b.wav", relative: nil).write(to: url)

        let json = try String(contentsOf: url, encoding: .utf8)

        #expect(json.contains("\"kind\" : \"in\""))
        #expect(json.contains("\"kind\" : \"out\""))
        #expect(json.contains("\"version\" : 1"))
    }

    @Test func rejectsNewerVersions() throws {
        let dir = try Fixtures.tempDirectory()
        let url = dir.appendingPathComponent("future.audioslicer")
        try Data(#"{"version": 99, "audioPath": "/a.wav", "markers": []}"#.utf8).write(to: url)

        #expect(throws: AppError.self) { try ProjectFile.read(from: url) }
    }

    @Test(arguments: [
        ("/p", "/p/song.wav", "song.wav"),
        ("/p/projects", "/p/media/song.wav", "../media/song.wav"),
        ("/p", "/p/audio/raw/song.wav", "audio/raw/song.wav"),
        ("/p/a/b", "/x/song.wav", "../../../x/song.wav"),
    ])
    func computesRelativePaths(folder: String, file: String, expected: String) {
        let path = ProjectFile.relativePath(from: URL(fileURLWithPath: folder, isDirectory: true),
                                            to: URL(fileURLWithPath: file))
        #expect(path == expected)
    }

    @Test func prefersRelativeAudioPathThenAbsolute() throws {
        let dir = try Fixtures.tempDirectory()
        let projectURL = dir.appendingPathComponent("projects/p.audioslicer")
        let moved = dir.appendingPathComponent("media/song.wav")
        try FileManager.default.createDirectory(at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: moved.path, contents: Data())
        let absolute = dir.appendingPathComponent("elsewhere.wav")
        FileManager.default.createFile(atPath: absolute.path, contents: Data())

        let bothExist = sample(audioPath: absolute.path, relative: "../media/song.wav")
        #expect(bothExist.resolveAudioURL(projectURL: projectURL)?.path == moved.standardizedFileURL.path)

        let relativeMissing = sample(audioPath: absolute.path, relative: "../media/missing.wav")
        #expect(relativeMissing.resolveAudioURL(projectURL: projectURL)?.path == absolute.path)

        let nothing = sample(audioPath: "/nonexistent/x.wav", relative: "missing.wav")
        #expect(nothing.resolveAudioURL(projectURL: projectURL) == nil)
    }
}
