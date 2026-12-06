import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let audioSlicerProject = UTType(filenameExtension: ProjectFile.fileExtension, conformingTo: .json) ?? .json
}

/// On-disk project format (JSON).
struct ProjectFile: Codable {
    struct StoredMarker: Codable {
        var kind: MarkerKind
        var time: TimeInterval
        var name: String?
    }

    static let fileExtension = "audioslicer"

    var version = 1
    var audioPath: String
    /// Relative to the project's folder, so a project moved together with its audio still opens.
    var audioRelativePath: String?
    var markers: [StoredMarker]
    var playhead: TimeInterval?
    var visibleStart: TimeInterval?
    var visibleDuration: TimeInterval?
    var gainDB: Double?

    static func read(from url: URL) throws -> ProjectFile {
        let project = try JSONDecoder().decode(ProjectFile.self, from: Data(contentsOf: url))
        guard project.version <= 1 else {
            throw AppError("This project was saved by a newer version of AudioSlicer.")
        }
        return project
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    func resolveAudioURL(projectURL: URL) -> URL? {
        var candidates: [URL] = []
        if let relative = audioRelativePath {
            candidates.append(URL(fileURLWithPath: relative, relativeTo: projectURL.deletingLastPathComponent()).standardizedFileURL)
        }
        candidates.append(URL(fileURLWithPath: audioPath))
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func relativePath(from folder: URL, to file: URL) -> String {
        let base = folder.standardizedFileURL.pathComponents
        let target = file.standardizedFileURL.pathComponents
        var common = 0
        while common < base.count, common < target.count, base[common] == target[common] { common += 1 }
        return (Array(repeating: "..", count: base.count - common) + target[common...]).joined(separator: "/")
    }
}
