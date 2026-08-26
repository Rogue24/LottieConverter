//
//  AppGroup.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation

enum AppGroup {
    /// App Group 标识符写在两个 target 的 Info.plist 里，值用 $(DEVELOPMENT_TEAM) 展开，
    /// 这样 Team ID 不会硬编码进代码，宿主与扩展也不会出现两处不一致。
    /// macOS 的 App Group 必须带 Team ID 前缀，否则拿不到容器目录；
    /// 这里不用 $(TeamIdentifierPrefix)，那个变量只在签名阶段有值，处理 Info.plist 时是空的。
    static let identifier: String = {
        (Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String) ?? ""
    }()

    /// 宿主 App 与 Finder 扩展唯一的共享读写位置。
    static var containerURL: URL? {
        guard !identifier.isEmpty else {
            return nil
        }

        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}
