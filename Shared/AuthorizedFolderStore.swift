//
//  AuthorizedFolderStore.swift
//  LottieConverter
//
//  Created by Codex on 2026/04/23.
//

import Foundation
import OSLog

struct AuthorizedFolder: Identifiable, Hashable {
    let url: URL
    let bookmarkData: Data?

    var id: String {
        url.path
    }
}

final class AuthorizedFolderStore {
    static let appGroupIdentifier = "group.com.zhoujianping.LottieConverter.shared"
    static let authorizedFolderRecordsKey = "authorizedFolderRecords"
    static let authorizedFoldersKey = "authorizedFolderBookmarks"
    static let authorizedFoldersDidChangeNotification = Notification.Name("com.zhoujianping.LottieConverter.authorizedFoldersDidChange")
    static let authorizedFoldersDidChangeObject = appGroupIdentifier

    private let defaults: UserDefaults
    private let recordsFileURL: URL?
    private let logger = Logger(subsystem: "com.zhoujianping.LottieConverter", category: "AuthorizedFolderStore")

    init(userDefaults: UserDefaults? = nil) {
        let appGroupDefaults = userDefaults ?? UserDefaults(suiteName: Self.appGroupIdentifier)
        defaults = appGroupDefaults ?? .standard
        recordsFileURL = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier)?
            .appendingPathComponent("AuthorizedFolders.plist", isDirectory: false)

        if appGroupDefaults == nil {
            logger.error("无法创建 App Group UserDefaults，已回退到 standard defaults。")
        }

        if recordsFileURL == nil {
            logger.error("无法定位 App Group 容器，授权目录将回退到 UserDefaults。")
        }
    }

    func loadFolders() -> [AuthorizedFolder] {
        if let records = loadRecordsFromFile(), !records.isEmpty {
            let folders = normalizedFolders(from: records)
            logger.info("从 App Group 文件读取授权目录 records=\(records.count, privacy: .public), resolved=\(folders.count, privacy: .public)")
            return folders
        }

        if let records = defaults.array(forKey: Self.authorizedFolderRecordsKey) as? [[String: Any]], !records.isEmpty {
            let folders = normalizedFolders(from: records)
            saveRecordsToFile(folders.map { StoredAuthorizedFolder(path: $0.url.path, bookmarkData: $0.bookmarkData) })
            logger.info("读取授权目录 records=\(records.count, privacy: .public), resolved=\(folders.count, privacy: .public)")
            return folders
        }

        let bookmarkDataArray = defaults.array(forKey: Self.authorizedFoldersKey) as? [Data] ?? []
        let folders = normalizedFolders(from: bookmarkDataArray)
        if !folders.isEmpty {
            saveRecordsToFile(folders.map { StoredAuthorizedFolder(path: $0.url.path, bookmarkData: $0.bookmarkData) })
        }
        logger.info("读取授权目录 legacyBookmarks=\(bookmarkDataArray.count, privacy: .public), resolved=\(folders.count, privacy: .public)")
        return folders
    }

    @discardableResult
    func addFolders(_ urls: [URL]) throws -> [AuthorizedFolder] {
        var foldersByPath = Dictionary(uniqueKeysWithValues: loadFolders().map { ($0.url.path, $0) })

        for url in urls.map(\.standardizedFileURL) {
            let bookmarkData = try makeBookmarkData(for: url)
            foldersByPath[url.path] = AuthorizedFolder(url: url, bookmarkData: bookmarkData)
        }

        let folders = foldersByPath.values.sorted { lhs, rhs in
            lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedAscending
        }

        saveFolders(folders, notify: true)
        return folders
    }

    @discardableResult
    func removeFolder(_ folder: AuthorizedFolder) -> [AuthorizedFolder] {
        let folders = loadFolders().filter { $0.url.path != folder.url.path }
        saveFolders(folders, notify: true)
        return folders
    }

    private func saveFolders(_ folders: [AuthorizedFolder], notify: Bool) {
        let storedRecords = folders.map { StoredAuthorizedFolder(path: $0.url.path, bookmarkData: $0.bookmarkData) }
        saveRecordsToFile(storedRecords)

        let records = storedRecords.map(\.propertyListValue)
        defaults.set(records, forKey: Self.authorizedFolderRecordsKey)
        defaults.set(folders.compactMap(\.bookmarkData), forKey: Self.authorizedFoldersKey)
        let synchronized = defaults.synchronize()
        logger.info("保存授权目录 count=\(folders.count, privacy: .public), synchronized=\(synchronized, privacy: .public)")

        if notify {
            DistributedNotificationCenter.default().post(
                name: Self.authorizedFoldersDidChangeNotification,
                object: Self.authorizedFoldersDidChangeObject,
                userInfo: nil
            )
        }
    }

    private func loadRecordsFromFile() -> [StoredAuthorizedFolder]? {
        guard let recordsFileURL else {
            return nil
        }

        do {
            let data = try Data(contentsOf: recordsFileURL)
            return try PropertyListDecoder().decode([StoredAuthorizedFolder].self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            logger.error("读取 App Group 授权目录文件失败: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func saveRecordsToFile(_ records: [StoredAuthorizedFolder]) {
        guard let recordsFileURL else {
            return
        }

        do {
            try FileManager.default.createDirectory(
                at: recordsFileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let data = try PropertyListEncoder().encode(records)
            try data.write(to: recordsFileURL, options: .atomic)
            logger.info("写入 App Group 授权目录文件: \(recordsFileURL.path, privacy: .public), count=\(records.count, privacy: .public)")
        } catch {
            logger.error("写入 App Group 授权目录文件失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func normalizedFolders(from bookmarkDataArray: [Data]) -> [AuthorizedFolder] {
        var foldersByPath: [String: AuthorizedFolder] = [:]

        for bookmarkData in bookmarkDataArray {
            guard let folder = resolveFolder(from: bookmarkData) else {
                continue
            }

            foldersByPath[folder.url.path] = folder
        }

        return foldersByPath.values.sorted { lhs, rhs in
            lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedAscending
        }
    }

    private func normalizedFolders(from records: [StoredAuthorizedFolder]) -> [AuthorizedFolder] {
        normalizedFolders(from: records.map(\.propertyListValue))
    }

    private func normalizedFolders(from records: [[String: Any]]) -> [AuthorizedFolder] {
        var foldersByPath: [String: AuthorizedFolder] = [:]

        for record in records {
            let fallbackPath = record["path"] as? String
            let bookmarkData = record["bookmarkData"] as? Data

            if let bookmarkData,
               let folder = resolveFolder(from: bookmarkData, fallbackPath: fallbackPath) {
                foldersByPath[folder.url.path] = folder
                continue
            }

            guard let fallbackPath else {
                continue
            }

            let fallbackURL = URL(fileURLWithPath: fallbackPath, isDirectory: true).standardizedFileURL
            foldersByPath[fallbackURL.path] = AuthorizedFolder(url: fallbackURL, bookmarkData: bookmarkData)
        }

        return foldersByPath.values.sorted { lhs, rhs in
            lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedAscending
        }
    }

    private func resolveFolder(from bookmarkData: Data) -> AuthorizedFolder? {
        resolveFolder(from: bookmarkData, fallbackPath: nil)
    }

    private func resolveFolder(from bookmarkData: Data, fallbackPath: String?) -> AuthorizedFolder? {
        var isStale = false

        do {
            let url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ).standardizedFileURL

            if isStale {
                logger.info("授权目录书签已过期，正在刷新: \(url.path, privacy: .public)")
                let refreshedBookmarkData = try makeBookmarkData(for: url)
                return AuthorizedFolder(url: url, bookmarkData: refreshedBookmarkData)
            }

            return AuthorizedFolder(url: url, bookmarkData: bookmarkData)
        } catch {
            logger.error("解析授权目录书签失败: \(error.localizedDescription, privacy: .public)")

            if let fallbackPath {
                let fallbackURL = URL(fileURLWithPath: fallbackPath, isDirectory: true).standardizedFileURL
                logger.info("使用授权目录路径兜底: \(fallbackURL.path, privacy: .public)")
                return AuthorizedFolder(url: fallbackURL, bookmarkData: bookmarkData)
            }

            return nil
        }
    }

    private func makeBookmarkData(for url: URL) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }

        return try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }
}

private struct StoredAuthorizedFolder: Codable {
    let path: String
    let bookmarkData: Data?

    var propertyListValue: [String: Any] {
        var value: [String: Any] = ["path": path]

        if let bookmarkData {
            value["bookmarkData"] = bookmarkData
        }

        return value
    }
}
