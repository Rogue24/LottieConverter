//
//  LottieConverterService.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation
import OSLog

final class LottieConverterService {
    private static let manifestVersion = 1
    private static let manifestAuthor = "zhoujianping"
    private static let manifestGenerator = "build_dotlottie"

    private let fileManager: FileManager
    private let zipHandler: ZipHandling
    private let managesSecurityScopedAccess: Bool
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.zhoujianping.LottieConverter", category: "LottieConverterService")

    init(
        fileManager: FileManager = .default,
        zipHandler: ZipHandling = ZipHandler(),
        managesSecurityScopedAccess: Bool = true
    ) {
        self.fileManager = fileManager
        self.zipHandler = zipHandler
        self.managesSecurityScopedAccess = managesSecurityScopedAccess
    }

    func itemKind(for url: URL) -> LottieItemKind? {
        if FileHelper.isRegularFile(url), url.pathExtension == "lottie" {
            return .lottieFile
        }

        guard FileHelper.isDirectory(url) else {
            return nil
        }

        guard let jsonFiles = try? FileHelper.topLevelJSONFiles(in: url), !jsonFiles.isEmpty else {
            return nil
        }

        return .lottieFolder
    }

    func convertBatch(items: [URL]) -> LottieBatchConversionReport {
        var successes: [LottieConversionResult] = []
        var failures: [LottieConversionFailure] = []

        for itemURL in items {
            guard itemKind(for: itemURL) != nil else {
                continue
            }

            do {
                let result = try convert(itemAt: itemURL)
                successes.append(result)
            } catch {
                logger.error("转换失败: \(itemURL.path, privacy: .public) - \(error.localizedDescription, privacy: .public)")
                failures.append(.init(sourceURL: itemURL, error: error))
            }
        }

        return LottieBatchConversionReport(successes: successes, failures: failures)
    }

    func convert(itemAt url: URL) throws -> LottieConversionResult {
        // 这里再做一次权限兜底，而不是只依赖 FinderSync 入口，
        // 这样后续如果从别的入口复用这个 Service，也不会漏掉访问范围。
        try withSecurityScopedAccessIfNeeded(
            to: [url, url.deletingLastPathComponent()]
        ) {
            guard let kind = itemKind(for: url) else {
                throw LottieConverterError.invalidInput("不支持的输入: \(url.path)")
            }

            switch kind {
            case .lottieFile:
                let outputURL = try extractLottie(from: url)
                return LottieConversionResult(sourceURL: url, outputURL: outputURL, kind: .lottieToFolder)
            case .lottieFolder:
                let outputURL = try createLottie(from: url)
                return LottieConversionResult(sourceURL: url, outputURL: outputURL, kind: .folderToLottie)
            }
        }
    }

    private func createLottie(from inputDirectoryURL: URL) throws -> URL {
        guard FileHelper.isDirectory(inputDirectoryURL) else {
            throw LottieConverterError.invalidInput("输入路径必须是文件夹")
        }

        let jsonFiles = try FileHelper.topLevelJSONFiles(in: inputDirectoryURL)
        guard !jsonFiles.isEmpty else {
            throw LottieConverterError.missingJSONFiles
        }

        let outputFileName = "\(inputDirectoryURL.lastPathComponent).lottie"
        let preferredOutputURL = inputDirectoryURL
            .deletingLastPathComponent()
            .appendingPathComponent(outputFileName, isDirectory: false)
        let outputURL = FileHelper.uniqueSiblingURL(for: preferredOutputURL, isDirectory: false)

        // 先把 Python 脚本要求的 dotLottie 目录结构拼到临时目录里，
        // 最后再一次性压成 .lottie，避免直接在目标目录边写边打包。
        let temporaryDirectoryURL = try FileHelper.makeTemporaryDirectory(prefix: "temp_lottie")
        defer { try? fileManager.removeItem(at: temporaryDirectoryURL) }

        let animationsDirectoryURL = temporaryDirectoryURL.appendingPathComponent("animations", isDirectory: true)
        try fileManager.createDirectory(at: animationsDirectoryURL, withIntermediateDirectories: true)

        // Python 脚本只处理输入目录顶层的 json 文件，这里保持一致。
        let animations = try jsonFiles.map { jsonFileURL -> LottieAnimationDescriptor in
            let destinationURL = animationsDirectoryURL.appendingPathComponent(jsonFileURL.lastPathComponent, isDirectory: false)
            try copyReplacingIfNeeded(from: jsonFileURL, to: destinationURL)

            return LottieAnimationDescriptor(
                id: jsonFileURL.deletingPathExtension().lastPathComponent,
                direction: 1,
                speed: 1,
                mode: "normal",
                loop: true
            )
        }

        let manifest = LottieManifest(
            version: String(Self.manifestVersion),
            author: Self.manifestAuthor,
            generator: Self.manifestGenerator,
            animations: animations
        )
        // 需求里要求 version 固定为 1，所以这里不做对外配置。
        try writeManifest(manifest, to: temporaryDirectoryURL.appendingPathComponent("manifest.json", isDirectory: false))

        let inputImagesURL = inputDirectoryURL.appendingPathComponent("images", isDirectory: true)
        if fileManager.fileExists(atPath: inputImagesURL.path) {
            guard FileHelper.isDirectory(inputImagesURL) else {
                throw LottieConverterError.invalidImagesDirectory(inputImagesURL)
            }

            let destinationImagesURL = temporaryDirectoryURL.appendingPathComponent("images", isDirectory: true)
            try copyReplacingIfNeeded(from: inputImagesURL, to: destinationImagesURL)
        }

        try zipHandler.zipContents(of: temporaryDirectoryURL, to: outputURL)
        return outputURL
    }

    private func extractLottie(from archiveURL: URL) throws -> URL {
        guard FileHelper.isRegularFile(archiveURL), archiveURL.pathExtension == "lottie" else {
            throw LottieConverterError.invalidInput("输入必须是 .lottie 文件")
        }

        let preferredOutputURL = archiveURL
            .deletingPathExtension()
            .deletingLastPathComponent()
            .appendingPathComponent(archiveURL.deletingPathExtension().lastPathComponent, isDirectory: true)
        let outputDirectoryURL = FileHelper.uniqueSiblingURL(for: preferredOutputURL, isDirectory: true)

        return try withSecurityScopedAccessIfNeeded(
            to: [archiveURL, archiveURL.deletingLastPathComponent(), outputDirectoryURL.deletingLastPathComponent()]
        ) {
            let temporaryDirectoryURL = try FileHelper.makeTemporaryDirectory(prefix: "temp_unzip")
            defer { try? fileManager.removeItem(at: temporaryDirectoryURL) }

            try zipHandler.unzipArchive(at: archiveURL, to: temporaryDirectoryURL)

            let version = try readManifestVersion(in: temporaryDirectoryURL)
            // Python 脚本对 version > 1 的兼容是读取 a / i 目录；
            // 虽然我们生成时固定写 version=1，这里仍保留兼容读取行为。
            let animationsFolderName = version > 1 ? "a" : "animations"
            let imagesFolderName = version > 1 ? "i" : "images"

            let animationsDirectoryURL = temporaryDirectoryURL.appendingPathComponent(animationsFolderName, isDirectory: true)
            let imagesDirectoryURL = temporaryDirectoryURL.appendingPathComponent(imagesFolderName, isDirectory: true)

            try fileManager.createDirectory(at: outputDirectoryURL, withIntermediateDirectories: true)

            if fileManager.fileExists(atPath: animationsDirectoryURL.path) {
                let animationJSONFiles = try FileHelper.topLevelJSONFiles(in: animationsDirectoryURL)
                for jsonFileURL in animationJSONFiles {
                    let destinationURL = outputDirectoryURL.appendingPathComponent(jsonFileURL.lastPathComponent, isDirectory: false)
                    try copyReplacingIfNeeded(from: jsonFileURL, to: destinationURL)
                }
            }

            if fileManager.fileExists(atPath: imagesDirectoryURL.path) {
                guard FileHelper.isDirectory(imagesDirectoryURL) else {
                    throw LottieConverterError.invalidImagesDirectory(imagesDirectoryURL)
                }

                let destinationImagesURL = outputDirectoryURL.appendingPathComponent("images", isDirectory: true)
                try copyReplacingIfNeeded(from: imagesDirectoryURL, to: destinationImagesURL)
            }

            return outputDirectoryURL
        }
    }

    private func withSecurityScopedAccessIfNeeded<T>(to urls: [URL], _ body: () throws -> T) throws -> T {
        guard managesSecurityScopedAccess else {
            return try body()
        }

        return try FileHelper.withSecurityScopedAccess(to: urls, body)
    }

    private func readManifestVersion(in directoryURL: URL) throws -> Int {
        let manifestURL = directoryURL.appendingPathComponent("manifest.json", isDirectory: false)
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            throw LottieConverterError.missingManifest
        }

        // 这里故意用松一点的 JSON 解析，而不是直接解码成模型，
        // 是为了兼容 manifest 把 version 写成字符串或数字两种情况。
        let manifestData = try Data(contentsOf: manifestURL)
        let jsonObject = try JSONSerialization.jsonObject(with: manifestData)
        guard let manifest = jsonObject as? [String: Any] else {
            throw LottieConverterError.invalidManifestVersion
        }

        if let versionString = manifest["version"] as? String {
            guard let version = Int(versionString) else {
                throw LottieConverterError.invalidManifestVersion
            }
            return version
        }

        if let versionNumber = manifest["version"] as? NSNumber {
            return versionNumber.intValue
        }

        return Self.manifestVersion
    }

    private func writeManifest(_ manifest: LottieManifest, to destinationURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        let data = try encoder.encode(manifest)
        try data.write(to: destinationURL, options: .atomic)
    }

    private func copyReplacingIfNeeded(from sourceURL: URL, to destinationURL: URL) throws {
        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }

        try fileManager.copyItem(at: sourceURL, to: destinationURL)
    }
}
