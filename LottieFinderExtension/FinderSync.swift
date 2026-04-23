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
    private let authorizedFolderStore = AuthorizedFolderStore()
    private let converter = LottieConverterService()
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieFinderExtension", category: "FinderSync")
    private let monitoredFolderAccess = MonitoredFolderAccess()

    private var pendingSelection: [URL] = []

    override init() {
        super.init()
        reloadMonitoredFolders()

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleAuthorizedFoldersDidChange(_:)),
            name: AuthorizedFolderStore.authorizedFoldersDidChangeNotification,
            object: AuthorizedFolderStore.authorizedFoldersDidChangeObject,
            suspensionBehavior: .deliverImmediately
        )
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let selection = currentSelection(for: menuKind)
        logger.info("请求 Finder 菜单: kind=\(self.menuKindDescription(menuKind), privacy: .public), selectionCount=\(selection.count, privacy: .public), selection=\(selection.map(\.path).joined(separator: " | "), privacy: .public)")

        // Finder 给到的 URL 在扩展里不一定始终可读，这里先临时开启访问，
        // 仅用于判断哪些项真的支持转换，避免菜单误显示。
        let convertibleItems = SecurityScopedAccessSession.withAccess(to: selection) {
            selection.filter { url in
                let kind = converter.itemKind(for: url)
                logger.info("检查 Finder 选中项: \(url.path, privacy: .public), kind=\(String(describing: kind), privacy: .public)")
                return kind != nil
            }
        }

        guard !convertibleItems.isEmpty else {
            pendingSelection = []
            logger.info("没有可转换项目，不显示 Finder 菜单。")
            return nil
        }

        pendingSelection = convertibleItems
        logger.info("显示 Finder 菜单: \(convertibleItems.map(\.path).joined(separator: " | "), privacy: .public)")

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

    override func beginObservingDirectory(at url: URL) {
        logger.info("开始观察 Finder 目录: \(url.path, privacy: .public)")
    }

    override func endObservingDirectory(at url: URL) {
        logger.info("结束观察 Finder 目录: \(url.path, privacy: .public)")
    }

    @objc
    private func handleConversionAction(_ sender: Any?) {
        let selection = pendingSelection
        guard !selection.isEmpty else {
            return
        }

        // 真正执行批量转换时，需要把权限范围持续到异步任务结束，
        // 否则 Task 里再去读写文件时很容易触发 Code=257。
        let securityScope = SecurityScopedAccessSession(urls: selection)

        Task.detached(priority: .userInitiated) { [converter, logger, securityScope] in
            let report = converter.convertBatch(items: selection)
            _ = securityScope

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
        case .toolbarItemMenu:
            if let selectedURLs = controller.selectedItemURLs(), !selectedURLs.isEmpty {
                return selectedURLs
            }

            return controller.targetedURL().map { [$0] } ?? []
        case .contextualMenuForContainer:
            return controller.targetedURL().map { [$0] } ?? []
        @unknown default:
            return []
        }
    }

    private func menuKindDescription(_ menuKind: FIMenuKind) -> String {
        switch menuKind {
        case .contextualMenuForItems:
            return "contextualMenuForItems"
        case .contextualMenuForContainer:
            return "contextualMenuForContainer"
        case .contextualMenuForSidebar:
            return "contextualMenuForSidebar"
        case .toolbarItemMenu:
            return "toolbarItemMenu"
        @unknown default:
            return "unknown"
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

    @objc
    private func handleAuthorizedFoldersDidChange(_ notification: Notification) {
        reloadMonitoredFolders()
    }

    private func reloadMonitoredFolders() {
        let folders = authorizedFolderStore.loadFolders().map(\.url)
        monitoredFolderAccess.replace(with: folders)
        controller.directoryURLs = Set(monitoredFolderAccess.urls)

        logger.info("Finder 扩展已加载 \(self.monitoredFolderAccess.urls.count, privacy: .public) 个监控目录: \(self.monitoredFolderAccess.urls.map(\.path).joined(separator: " | "), privacy: .public)")
    }
}

private final class SecurityScopedAccessSession {
    private let scopedURLs: [URL]

    init(urls: [URL]) {
        var seenPaths = Set<String>()
        var acquiredURLs: [URL] = []

        // 同时为“选中项本身”和“所在目录”申请访问：
        // 读源文件靠前者，生成新文件/文件夹通常依赖后者。
        for url in urls.flatMap({ [$0.standardizedFileURL, $0.deletingLastPathComponent().standardizedFileURL] }) {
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

    static func withAccess<T>(to urls: [URL], _ body: () throws -> T) rethrows -> T {
        // 用 withExtendedLifetime 保证 session 在闭包执行完成前不会被提前释放。
        let session = SecurityScopedAccessSession(urls: urls)
        return try withExtendedLifetime(session) {
            try body()
        }
    }
}

private final class MonitoredFolderAccess {
    private(set) var urls: [URL] = []
    private var scopedURLs: [URL] = []
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieFinderExtension", category: "FinderSync")

    func replace(with newURLs: [URL]) {
        stopAccessingAll()

        urls = newURLs.map(\.standardizedFileURL)

        var accessedURLs: [URL] = []
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            logger.info("准备监控授权目录: \(url.path, privacy: .public), securityScope=\(accessed, privacy: .public)")

            if accessed {
                accessedURLs.append(url)
            }
        }

        scopedURLs = accessedURLs
    }

    deinit {
        stopAccessingAll()
    }

    private func stopAccessingAll() {
        for url in scopedURLs.reversed() {
            url.stopAccessingSecurityScopedResource()
        }

        scopedURLs = []
        urls = []
    }
}
