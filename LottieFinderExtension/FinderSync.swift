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
    private let converter = LottieConverterService()
    private let store = AuthorizedFolderStore.shared
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieFinderExtension",
        category: "FinderSync"
    )

    /// 已授权目录的访问权在扩展整个生命周期内持续持有，授权列表变化时整体替换。
    private var folderAccess: SecurityScopedFolderAccess?
    private var authorizedFolderURLs: [URL] = []
    private var pendingSelection: [URL] = []

    override init() {
        super.init()

        reloadAuthorizedFolders()

        // 用户在宿主 App 里增删授权后，这里立即跟着刷新，不用重启 Finder。
        store.startObservingChanges { [weak self] in
            DispatchQueue.main.async {
                self?.reloadAuthorizedFolders()
            }
        }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let selection = currentSelection(for: menuKind)
        guard !selection.isEmpty else {
            pendingSelection = []
            return nil
        }

        // 诊断：确认沙盒是否允许扩展直接读取用户在 Finder 里选中的项目。
        // 用 error 级别是为了确保落盘，方便事后用 log show 取回。
        for url in selection where FileHelper.isDirectory(url) {
            do {
                let names = try FileManager.default.contentsOfDirectory(atPath: url.path)
                logger.error("[诊断] 可直读目录 \(url.lastPathComponent, privacy: .public)，条目数 \(names.count, privacy: .public)")
            } catch {
                logger.error("[诊断] 无法直读目录 \(url.lastPathComponent, privacy: .public)：\(error.localizedDescription, privacy: .public)")
            }
        }

        // 暂时不看 bookmark 授权范围，改由能否真正读取来决定菜单是否出现。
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

        // 把当前的访问权一起捕获进任务：即使转换途中用户改了授权列表，
        // 这一批文件的读写也能安全做完。
        let access = folderAccess

        Task.detached(priority: .userInitiated) { [converter, logger, access] in
            let report = converter.convertBatch(items: selection)
            _ = access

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

    @objc
    private func handleOpenHostAppAction(_ sender: Any?) {
        guard let hostAppURL = hostApplicationURL else {
            logger.error("未能定位宿主 App")
            return
        }

        NSWorkspace.shared.open(hostAppURL)
    }

    // MARK: - 授权范围

    private func reloadAuthorizedFolders() {
        let folderURLs = store.folders().map(\.url)

        // 先建立新的访问权，再让旧的释放：两者路径重复时，
        // security scope 的引用计数不会中途归零。
        let refreshedAccess = SecurityScopedFolderAccess(urls: folderURLs)
        folderAccess = refreshedAccess
        authorizedFolderURLs = folderURLs

        // 诊断期间固定监控主目录与外接卷，先排除 directoryURLs 范围带来的干扰。
        controller.directoryURLs = [
            FileHelper.realUserHomeURL,
            URL(fileURLWithPath: "/Volumes", isDirectory: true),
        ]

        logger.info("已授权目录数量: \(folderURLs.count, privacy: .public)")
    }

    private func isAuthorized(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path

        return authorizedFolderURLs.contains { folderURL in
            let folderPath = folderURL.path
            return path == folderPath || path.hasPrefix(folderPath + "/")
        }
    }

    private var hostApplicationURL: URL? {
        // .appex 位于 LottieConverter.app/Contents/PlugIns/ 下，回退三层就是宿主 App。
        var candidateURL = Bundle.main.bundleURL
        for _ in 0..<3 {
            candidateURL = candidateURL.deletingLastPathComponent()
        }

        return candidateURL.pathExtension == "app" ? candidateURL : nil
    }

    private func authorizationPromptMenu() -> NSMenu? {
        guard hostApplicationURL != nil else {
            return nil
        }

        let menu = NSMenu(title: "")
        let item = NSMenuItem(
            title: String(localized: "Add This Location in LottieConverter…"),
            action: #selector(handleOpenHostAppAction(_:)),
            keyEquivalent: ""
        )
        item.target = self
        menu.addItem(item)
        return menu
    }

    // MARK: - 选中项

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

    private func menuTitle(for urls: [URL]) -> String {
        let kinds = Set(urls.compactMap { converter.itemKind(for: $0) })

        // NSMenuItem 的标题不会自动本地化，这里显式取本地化字符串。
        switch kinds {
        case [.lottieFolder]:
            return String(localized: "Convert to .lottie")
        case [.lottieFile]:
            return String(localized: "Extract to lottie folder")
        default:
            return String(localized: "Convert Lottie Items")
        }
    }
}
