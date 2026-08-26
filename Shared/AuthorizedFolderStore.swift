//
//  AuthorizedFolderStore.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation
import OSLog

/// 一条已授权文件夹记录，bookmark 解析成功后的结果。
struct AuthorizedFolder: Identifiable, Hashable {
    let id: UUID
    let url: URL
}

/// 沙盒下宿主 App 与 Finder 扩展共享文件访问权限的唯一可行路径：
/// 宿主用 NSOpenPanel 拿到目录后生成 security-scoped bookmark，写进 App Group 容器；
/// 扩展再从同一个文件里解析出可访问的 URL，并在自身生命周期内持续持有访问权。
///
/// 之所以不能让扩展直接使用 Finder 传进来的 URL：那些 URL 不来自 bookmark，
/// 也不来自 NSOpenPanel，startAccessingSecurityScopedResource() 对它们会返回 false。
final class AuthorizedFolderStore {
    static let shared = AuthorizedFolderStore()

    private struct Entry: Codable {
        let id: UUID
        var bookmark: Data
        /// 仅用于界面展示和去重，真正的访问权限只来自 bookmark。
        var path: String
    }

    private static let fileName = "AuthorizedFolders.plist"

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieConverter",
        category: "AuthorizedFolderStore"
    )
    private let lock = NSLock()
    private let observer = AppGroupDirectoryObserver(label: "AuthorizedFolderStore")

    private var storeURL: URL? {
        AppGroup.containerURL?.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    // MARK: - 读取

    /// 只取授权目录的路径字符串，不解析 bookmark。
    ///
    /// 扩展进程解析不了宿主创建的 app-scoped bookmark，但它判断
    /// “这个选中项是否落在授权范围内” 只需要路径做前缀匹配，并不需要访问权，
    /// 真正的读写由宿主 App 完成。
    func authorizedPaths() -> [String] {
        loadEntries().map(\.path)
    }

    /// 解析出当前所有可用的授权目录，只有宿主 App 能成功。
    /// - Parameter repairingStaleBookmarks： 宿主 App 传 true，顺手把失效的 bookmark 重建回去。
    func folders(repairingStaleBookmarks: Bool = false) -> [AuthorizedFolder] {
        var entries = loadEntries()
        var folders: [AuthorizedFolder] = []
        var needsRewrite = false

        for index in entries.indices {
            var isStale = false
            let resolvedURL: URL

            do {
                resolvedURL = try URL(
                    resolvingBookmarkData: entries[index].bookmark,
                    options: [.withSecurityScope],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
            } catch {
                logger.error("bookmark 解析失败: \(entries[index].path, privacy: .public) - \(error.localizedDescription, privacy: .public)")
                continue
            }

            // bookmark 过期通常是目录被移动或重命名，此时 URL 仍然可用，
            // 但需要按新位置重新生成一份，否则下次可能彻底失效。
            if isStale, repairingStaleBookmarks {
                if let refreshedBookmark = try? makeBookmark(for: resolvedURL) {
                    entries[index].bookmark = refreshedBookmark
                    entries[index].path = resolvedURL.standardizedFileURL.path
                    needsRewrite = true
                } else {
                    logger.error("bookmark 已过期且无法重建: \(resolvedURL.path, privacy: .public)")
                }
            }

            folders.append(AuthorizedFolder(id: entries[index].id, url: resolvedURL.standardizedFileURL))
        }

        if needsRewrite {
            saveEntries(entries)
        }

        return folders
    }

    // MARK: - 写入（仅宿主 App）

    /// 把用户在 NSOpenPanel 里选中的目录记录下来。同一路径重复授权时覆盖旧记录。
    func authorize(_ urls: [URL]) throws {
        var entries = loadEntries()

        for url in urls {
            let standardizedURL = url.standardizedFileURL
            let bookmark = try makeBookmark(for: standardizedURL)
            let path = standardizedURL.path

            if let existingIndex = entries.firstIndex(where: { $0.path == path }) {
                entries[existingIndex].bookmark = bookmark
            } else {
                entries.append(Entry(id: UUID(), bookmark: bookmark, path: path))
            }
        }

        entries.sort { $0.path < $1.path }
        saveEntries(entries)
    }

    func remove(id: UUID) {
        var entries = loadEntries()
        entries.removeAll { $0.id == id }
        saveEntries(entries)
    }

    // MARK: - 变更通知

    /// 监听 App Group 容器目录的写入事件，让扩展在用户增删授权后能立即刷新，
    /// 不必等到下一次重启 Finder。
    func startObservingChanges(_ handler: @escaping () -> Void) {
        observer.start(handler)
    }

    // MARK: - 私有

    private func makeBookmark(for url: URL) throws -> Data {
        try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    private func loadEntries() -> [Entry] {
        lock.lock()
        defer { lock.unlock() }

        guard let storeURL, let data = try? Data(contentsOf: storeURL) else {
            return []
        }

        do {
            return try PropertyListDecoder().decode([Entry].self, from: data)
        } catch {
            logger.error("授权列表解码失败: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private func saveEntries(_ entries: [Entry]) {
        lock.lock()
        defer { lock.unlock() }

        guard let storeURL, let containerURL = AppGroup.containerURL else {
            logger.error("App Group 容器不可用，授权列表无法保存")
            return
        }

        do {
            try FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .xml
            try encoder.encode(entries).write(to: storeURL, options: .atomic)
        } catch {
            logger.error("授权列表保存失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// 在整个持有期内保持一组授权目录的访问权。
/// 扩展进程常驻，所以这份访问权也一直持有，直到授权列表变化时整体替换。
final class SecurityScopedFolderAccess {
    private let accessedURLs: [URL]

    init(urls: [URL]) {
        var seenPaths = Set<String>()
        var acquiredURLs: [URL] = []

        for url in urls {
            let standardizedURL = url.standardizedFileURL
            guard seenPaths.insert(standardizedURL.path).inserted else {
                continue
            }

            if standardizedURL.startAccessingSecurityScopedResource() {
                acquiredURLs.append(standardizedURL)
            }
        }

        accessedURLs = acquiredURLs
    }

    deinit {
        for url in accessedURLs.reversed() {
            url.stopAccessingSecurityScopedResource()
        }
    }
}
