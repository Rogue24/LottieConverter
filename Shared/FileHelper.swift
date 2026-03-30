import Foundation

enum FileHelper {
    static func resourceValues(for url: URL) throws -> URLResourceValues {
        try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
    }

    static func isDirectory(_ url: URL) -> Bool {
        (try? resourceValues(for: url).isDirectory) == true
    }

    static func isRegularFile(_ url: URL) -> Bool {
        (try? resourceValues(for: url).isRegularFile) == true
    }

    static func uniqueSiblingURL(for originalURL: URL, isDirectory: Bool) -> URL {
        let parentURL = originalURL.deletingLastPathComponent()
        let pathExtension = originalURL.pathExtension
        let baseName = pathExtension.isEmpty ? originalURL.lastPathComponent : originalURL.deletingPathExtension().lastPathComponent

        var candidateURL = originalURL
        var index = 1

        while FileManager.default.fileExists(atPath: candidateURL.path) {
            let candidateName = pathExtension.isEmpty ? "\(baseName)_\(index)" : "\(baseName)_\(index).\(pathExtension)"
            candidateURL = parentURL.appendingPathComponent(candidateName, isDirectory: isDirectory)
            index += 1
        }

        return candidateURL
    }

    static func makeTemporaryDirectory(prefix: String) throws -> URL {
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryURL, withIntermediateDirectories: true)
        return temporaryURL
    }

    static func topLevelJSONFiles(in directoryURL: URL) throws -> [URL] {
        let contents = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        )

        return contents.filter { url in
            url.pathExtension == "json" && isRegularFile(url)
        }
    }
}
