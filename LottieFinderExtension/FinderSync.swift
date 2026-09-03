//
//  FinderSync.swift
//  LottieFinderExtension
//
//  Created by aa on 2026/03/30.
//

import AppKit
import FinderSync
import OSLog

/// 这个扩展只做两件事：决定右键菜单要不要出现，以及把用户的点击转交给宿主 App。
///
/// 它不读也不写任何用户文件。沙盒不给 Finder 扩展进程这个权限：
/// user-selected 不覆盖 Finder 里的右键选择，宿主创建的 app-scoped bookmark
/// 也无法在扩展进程里解析（scopedbookmarksagent 会以“格式不正确”拒绝）。
/// 唯一能绕开的是全盘 temporary-exception，而那正是 App Store 明确拒绝的。
final class FinderSync: FIFinderSync {
    private let controller = FIFinderSyncController.default()
    private let store = AuthorizedFolderStore.shared
    private let taskQueue = ConversionTaskQueue.shared
    private let heartbeatResponder = ExtensionHeartbeat.Responder()
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieFinderExtension",
        category: "FinderSync"
    )

    private var authorizedPaths: [String] = []
    private var hasAppliedDirectoryURLs = false
    private var pendingSelection: [URL] = []

    override init() {
        super.init()

        reloadAuthorizedPaths()

        // 宿主可能在本进程被系统拉起之前就写下了 Ping，那一次写入不会再触发下面的目录监听，
        // 所以启动时先主动应答一次，宿主界面才能立刻显示成已启用。
        heartbeatResponder.respondIfPinged()

        // 用户在宿主 App 里增删授权后立即跟进，不用重启 Finder。
        store.startObservingChanges { [weak self] in
            DispatchQueue.main.async {
                self?.reloadAuthorizedPaths()
                self?.heartbeatResponder.respondIfPinged()
            }
        }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let selection = currentSelection(for: menuKind)
        pendingSelection = []

        guard !selection.isEmpty else {
            return nil
        }

        let convertibleItems = selection.filter { isConvertible($0) }
        guard !convertibleItems.isEmpty else {
            // 落在授权范围之外时，只有能靠后缀确认是 .lottie 的才提示去添加位置，
            // 否则对任意文件夹右键都会多出一个菜单项，太吵。
            let needsAuthorization = selection.contains {
                $0.pathExtension == "lottie" && !isWithinAuthorizedPaths($0)
            }
            return needsAuthorization ? authorizationPromptMenu() : nil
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
        guard !selection.isEmpty, let hostAppURL = hostApplicationURL else {
            return
        }

        // 转换本身交给宿主 App：它持有 bookmark，能读源文件也能往父目录写输出。
        taskQueue.enqueue(paths: selection.map(\.path))

        let configuration = NSWorkspace.OpenConfiguration()
        // 不抢焦点，用户留在 Finder 里等结果就行。
        configuration.activates = false

        NSWorkspace.shared.openApplication(at: hostAppURL, configuration: configuration) { [logger] _, error in
            if let error {
                logger.error("唤起宿主 App 失败: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    @objc
    private func handleOpenHostAppAction(_ sender: Any?) {
        guard let hostAppURL = hostApplicationURL else {
            return
        }

        NSWorkspace.shared.open(hostAppURL)
    }

    // MARK: - 菜单判断

    private func reloadAuthorizedPaths() {
        let reloadedPaths = store.authorizedPaths().map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        }

        // 心跳文件的读写同样会触发容器目录监听。授权列表没变就别再赋一遍 directoryURLs，
        // 那会让 Finder 重新注册一次监视范围，纯属白做。
        guard !hasAppliedDirectoryURLs || reloadedPaths != authorizedPaths else {
            return
        }

        hasAppliedDirectoryURLs = true
        authorizedPaths = reloadedPaths

        // 授权目录之外不需要被回调，但一个都没授权时仍监控主目录，
        // 好让上面那个引导菜单有机会出现。
        controller.directoryURLs = reloadedPaths.isEmpty
            ? [FileHelper.realUserHomeURL]
            : Set(reloadedPaths.map { URL(fileURLWithPath: $0, isDirectory: true) })

        logger.info("已授权目录数量: \(reloadedPaths.count, privacy: .public)")
    }

    private func isWithinAuthorizedPaths(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path

        return authorizedPaths.contains { folderPath in
            path == folderPath || path.hasPrefix(folderPath + "/")
        }
    }

    /// 判断菜单该不该出现。只能用元数据（是文件还是目录、什么后缀），
    /// 因为读取目录内容的权限扩展进程并没有。
    private func isConvertible(_ url: URL) -> Bool {
        guard isWithinAuthorizedPaths(url) else {
            return false
        }

        if FileHelper.isRegularFile(url) {
            return url.pathExtension == "lottie"
        }

        guard FileHelper.isDirectory(url) else {
            return false
        }

        return folderLooksConvertible(url)
    }

    /// 能列出目录内容时就精确判断有没有顶层 .json；
    /// 沙盒不允许时退一步认为可转换，真正的校验留给宿主 App。
    private func folderLooksConvertible(_ url: URL) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
            return true
        }

        return names.contains { $0.hasSuffix(".json") }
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
            title: String(localized: "Add This Location in Lottie Converter…"),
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
        let hasFolder = urls.contains { FileHelper.isDirectory($0) }
        let hasArchive = urls.contains { $0.pathExtension == "lottie" && FileHelper.isRegularFile($0) }

        // NSMenuItem 的标题不会自动本地化，这里显式取本地化字符串。
        switch (hasFolder, hasArchive) {
        case (true, false):
            return String(localized: "Convert to .lottie")
        case (false, true):
            return String(localized: "Extract to lottie folder")
        default:
            return String(localized: "Convert Lottie Items")
        }
    }
}
