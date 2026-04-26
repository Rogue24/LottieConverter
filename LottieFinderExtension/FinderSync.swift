//
//  FinderSync.swift
//  LottieFinderExtension
//
//  Created by aa on 2026/03/30.
//

import AppKit
import FinderSync
import OSLog

final class FinderSync: FIFinderSync {
    private let controller = FIFinderSyncController.default()
    private let converter = LottieConverterService(managesSecurityScopedAccess: false)
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieFinderExtension", category: "FinderSync")

    private var pendingSelection: [URL] = []
    private var authorizedFolderURLs: [URL] = []
    private var authorizedFolderAccessSession: SecurityScopedAccessSession?
    private var authorizedFoldersObserver: DarwinNotificationObserver?

    override init() {
        super.init()

        reloadAuthorizedFolders()
        authorizedFoldersObserver = DarwinNotificationObserver(name: AuthorizedFolderStore.foldersDidChangeNotificationName) { [weak self] in
            DispatchQueue.main.async {
                self?.reloadAuthorizedFolders()
            }
        }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard !authorizedFolderURLs.isEmpty else {
            pendingSelection = []
            return nil
        }

        let selection = currentSelection(for: menuKind)
            .filter(isAuthorizedURL)

        guard !selection.isEmpty else {
            pendingSelection = []
            return nil
        }

        let convertibleItems = selection.filter { converter.itemKind(for: $0) != nil }

        guard !convertibleItems.isEmpty else {
            pendingSelection = []
            return nil
        }

        pendingSelection = convertibleItems

        let menu = NSMenu(title: "")
        let item = NSMenuItem(
            title: menuTitle(for: convertibleItems),
            action: #selector(handleConversionAction(_:)),
            keyEquivalent: ""
        )
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc
    private func handleConversionAction(_ sender: Any?) {
        let selection = pendingSelection
        guard !selection.isEmpty else {
            return
        }

        // 真正执行批量转换时，需要把授权目录权限范围持续到异步任务结束。
        let authorizedFolderAccessSession = authorizedFolderAccessSession

        Task.detached(priority: .userInitiated) { [converter, logger, authorizedFolderAccessSession] in
            let report = converter.convertBatch(items: selection)
            _ = authorizedFolderAccessSession

            for failure in report.failures {
                logger.error("批量转换失败: \(failure.sourceURL.path, privacy: .public) - \(failure.error.localizedDescription, privacy: .public)")
            }

            let outputURLs = report.successes.map(\.outputURL)
            guard !outputURLs.isEmpty else {
                return
            }

            await FinderRevealHelper.revealGeneratedItems(outputURLs)
        }
    }

    private func currentSelection(for menuKind: FIMenuKind) -> [URL] {
        switch menuKind {
        case .contextualMenuForItems, .contextualMenuForSidebar:
            // 多选时优先取完整选中集；单项右键或边栏场景下再回退到 targetedURL。
            if let selectedURLs = controller.selectedItemURLs(), !selectedURLs.isEmpty {
                return selectedURLs
            }

            if let targetedURL = controller.targetedURL() {
                return [targetedURL]
            }

            return []
        case .contextualMenuForContainer, .toolbarItemMenu:
            return []
        @unknown default:
            return []
        }
    }

    private func reloadAuthorizedFolders() {
        do {
            let folderURLs = try AuthorizedFolderStore.loadFolderURLs()
            authorizedFolderURLs = folderURLs
            authorizedFolderAccessSession = SecurityScopedAccessSession(urls: folderURLs)
            controller.directoryURLs = Set(folderURLs)
            logger.info("已加载授权目录数量: \(folderURLs.count, privacy: .public)")
        } catch {
            authorizedFolderURLs = []
            authorizedFolderAccessSession = nil
            controller.directoryURLs = []
            logger.error("加载授权目录失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func isAuthorizedURL(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path

        return authorizedFolderURLs.contains { folderURL in
            let folderPath = folderURL.standardizedFileURL.path
            let folderPrefix = folderPath.hasSuffix("/") ? folderPath : "\(folderPath)/"

            return path == folderPath || path.hasPrefix(folderPrefix)
        }
    }

    private func menuTitle(for urls: [URL]) -> String {
        let kinds = Set(urls.compactMap { converter.itemKind(for: $0) })

        switch kinds {
        case [.lottieFolder]:
            return "Convert to .lottie"
        case [.lottieFile]:
            return "Extract to lottie folder"
        default:
            return "Convert Lottie Items"
        }
    }
}

private final class SecurityScopedAccessSession {
    private let scopedURLs: [URL]

    init(urls: [URL]) {
        var seenPaths = Set<String>()
        var acquiredURLs: [URL] = []

        // 这里只打开用户明确授权过的目录 bookmark；目录内项目复用该访问范围。
        for url in urls.map(\.standardizedFileURL) {
            let path = url.path
            guard seenPaths.insert(path).inserted else {
                continue
            }

            if url.startAccessingSecurityScopedResource() {
                acquiredURLs.append(url)
            }
        }

        scopedURLs = acquiredURLs
    }

    deinit {
        for url in scopedURLs.reversed() {
            url.stopAccessingSecurityScopedResource()
        }
    }

}
