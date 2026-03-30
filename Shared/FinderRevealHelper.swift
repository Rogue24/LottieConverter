//
//  FinderRevealHelper.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import AppKit
import Foundation

enum FinderRevealHelper {
    @MainActor
    static func revealGeneratedItems(_ urls: [URL]) async {
        let groups = Dictionary(grouping: urls) { $0.deletingLastPathComponent() }
            .values
            .sorted { lhs, rhs in
                lhs.first?.deletingLastPathComponent().path ?? "" < rhs.first?.deletingLastPathComponent().path ?? ""
            }

        for group in groups where !group.isEmpty {
            // Finder 会自动打开对应目录并选中目标文件；多目录时逐组 reveal。
            NSWorkspace.shared.activateFileViewerSelecting(group)
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }
}
