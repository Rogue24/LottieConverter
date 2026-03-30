import AppKit
import FinderSync
import OSLog

final class FinderSync: FIFinderSync {
    private let controller = FIFinderSyncController.default()
    private let converter = LottieConverterService()
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieFinderExtension", category: "FinderSync")

    private var pendingSelection: [URL] = []

    override init() {
        super.init()

        // 监控根目录，尽量让右键菜单在 Finder 的常见位置都能出现。
        controller.directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let selection = currentSelection(for: menuKind)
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

        Task.detached(priority: .userInitiated) { [converter, logger] in
            let report = converter.convertBatch(items: selection)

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
