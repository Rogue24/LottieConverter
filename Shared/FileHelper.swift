//
//  FileHelper.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation

enum FileHelper {
    /// 沙盒里 FileManager.homeDirectoryForCurrentUser 指向 App 容器，
    /// 需要用户真实主目录时直接问 passwd。
    static var realUserHomeURL: URL {
        guard let entry = getpwuid(getuid()), let home = entry.pointee.pw_dir else {
            return FileManager.default.homeDirectoryForCurrentUser
        }

        return URL(fileURLWithPath: String(cString: home), isDirectory: true)
    }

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

    static func withSecurityScopedAccess<T>(to urls: [URL], _ body: () throws -> T) rethrows -> T {
        // Finder / App Sandbox 下，同一路径可能被多次传入；
        // 这里先去重，再统一成对地 start/stopAccessing。
        let uniqueURLs = Array(
            Dictionary(
                urls.map { ($0.standardizedFileURL.path, $0.standardizedFileURL) },
                uniquingKeysWith: { current, _ in current }
            ).values
        )

        let accessedURLs = uniqueURLs.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for url in accessedURLs.reversed() {
                url.stopAccessingSecurityScopedResource()
            }
        }

        return try body()
    }
}
