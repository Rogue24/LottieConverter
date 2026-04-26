//
//  AuthorizedFolderStore.swift
//  LottieConverter
//
//  Created by Codex on 2026/04/26.
//

import CoreFoundation
import Foundation

enum AuthorizedFolderStore {
    static let appGroupIdentifier = "group.com.zhoujianping.LottieConverter"
    static let foldersDidChangeNotificationName = "com.zhoujianping.LottieConverter.authorizedFoldersDidChange"

    private static let bookmarksKey = "authorizedFolderBookmarks"

    static func loadFolderURLs() throws -> [URL] {
        try loadRecords().map(\.url)
    }

    @discardableResult
    static func addFolderURLs(_ urls: [URL]) throws -> [URL] {
        var records = try loadRecords()
        var existingPaths = Set(records.map { $0.url.standardizedFileURL.path })

        for url in urls.map(\.standardizedFileURL) {
            guard existingPaths.insert(url.path).inserted else {
                continue
            }

            let bookmarkData = try makeBookmarkData(for: url)
            records.append(FolderRecord(url: url, bookmarkData: bookmarkData))
        }

        records.sortByPath()
        try saveRecords(records)
        return records.map(\.url)
    }

    @discardableResult
    static func removeFolderURL(_ url: URL) throws -> [URL] {
        let path = url.standardizedFileURL.path
        let records = try loadRecords()
            .filter { $0.url.standardizedFileURL.path != path }

        try saveRecords(records)
        return records.map(\.url)
    }

    static func postFoldersDidChange() {
        DarwinNotification.post(name: foldersDidChangeNotificationName)
    }

    private static func loadRecords() throws -> [FolderRecord] {
        let defaults = try sharedDefaults()
        let bookmarkDataList = defaults.array(forKey: bookmarksKey) as? [Data] ?? []
        var records: [FolderRecord] = []
        var didDropInvalidBookmark = false
        var didRefreshBookmark = false
        var seenPaths = Set<String>()

        for bookmarkData in bookmarkDataList {
            do {
                let resolvedRecord = try resolveRecord(from: bookmarkData)
                let path = resolvedRecord.url.standardizedFileURL.path

                guard seenPaths.insert(path).inserted else {
                    didDropInvalidBookmark = true
                    continue
                }

                records.append(resolvedRecord.record)
                didRefreshBookmark = didRefreshBookmark || resolvedRecord.didRefreshBookmark
            } catch {
                didDropInvalidBookmark = true
            }
        }

        records.sortByPath()

        if didDropInvalidBookmark || didRefreshBookmark {
            try saveRecords(records)
        }

        return records
    }

    private static func resolveRecord(from bookmarkData: Data) throws -> ResolvedRecord {
        var isStale = false
        let url = try URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ).standardizedFileURL

        guard isStale else {
            return ResolvedRecord(record: FolderRecord(url: url, bookmarkData: bookmarkData), didRefreshBookmark: false)
        }

        let refreshedBookmarkData = try makeBookmarkData(for: url)
        return ResolvedRecord(record: FolderRecord(url: url, bookmarkData: refreshedBookmarkData), didRefreshBookmark: true)
    }

    private static func saveRecords(_ records: [FolderRecord]) throws {
        let defaults = try sharedDefaults()
        defaults.set(records.map(\.bookmarkData), forKey: bookmarksKey)
        _ = defaults.synchronize()
    }

    private static func sharedDefaults() throws -> UserDefaults {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) != nil,
              let defaults = UserDefaults(suiteName: appGroupIdentifier) else {
            throw AuthorizedFolderStoreError.appGroupUnavailable(appGroupIdentifier)
        }

        return defaults
    }

    private static func makeBookmarkData(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            throw AuthorizedFolderStoreError.bookmarkCreationFailed(url, error)
        }
    }
}

enum AuthorizedFolderStoreError: LocalizedError {
    case appGroupUnavailable(String)
    case bookmarkCreationFailed(URL, Error)

    var errorDescription: String? {
        switch self {
        case let .appGroupUnavailable(identifier):
            return "无法访问 App Group：\(identifier)。请确认宿主 App 和 Finder Extension 都已启用同一个 App Group。"
        case let .bookmarkCreationFailed(url, error):
            return "无法保存授权文件夹：\(url.path)。\(error.localizedDescription)"
        }
    }
}

final class DarwinNotificationObserver {
    private let name: String
    private let handler: () -> Void

    init(name: String, handler: @escaping () -> Void) {
        self.name = name
        self.handler = handler

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else {
                    return
                }

                let notificationObserver = Unmanaged<DarwinNotificationObserver>
                    .fromOpaque(observer)
                    .takeUnretainedValue()
                notificationObserver.handler()
            },
            name as CFString,
            nil,
            .deliverImmediately
        )
    }

    deinit {
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            CFNotificationName(name as CFString),
            nil
        )
    }
}

private enum DarwinNotification {
    static func post(name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }
}

private struct FolderRecord {
    let url: URL
    let bookmarkData: Data
}

private struct ResolvedRecord {
    let record: FolderRecord
    let didRefreshBookmark: Bool

    var url: URL {
        record.url
    }
}

private extension Array where Element == FolderRecord {
    mutating func sortByPath() {
        sort {
            $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending
        }
    }
}
