//
//  LottieModels.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation

struct LottieAnimationDescriptor: Codable {
    let id: String
    let direction: Int
    let speed: Int
    let mode: String
    let loop: Bool
}

struct LottieManifest: Codable {
    let version: String
    let author: String
    let generator: String
    let animations: [LottieAnimationDescriptor]
}

enum LottieItemKind {
    case lottieFile
    case lottieFolder
}

enum LottieConversionKind {
    case folderToLottie
    case lottieToFolder
}

struct LottieConversionResult {
    let sourceURL: URL
    let outputURL: URL
    let kind: LottieConversionKind
}

struct LottieConversionFailure {
    let sourceURL: URL
    let error: Error
}

struct LottieBatchConversionReport {
    let successes: [LottieConversionResult]
    let failures: [LottieConversionFailure]
}

enum LottieConverterError: LocalizedError {
    case invalidInput(String)
    case missingManifest
    case invalidManifestVersion
    case missingJSONFiles
    case invalidImagesDirectory(URL)
    case archiveCommandFailed(command: String, output: String)
    case invalidArchive(String)
    case unsupportedArchiveFeature(String)
    case unsafeArchivePath(String)
    case compressionFailed
    case decompressionFailed

    var errorDescription: String? {
        switch self {
        case .invalidInput(let message):
            return message
        case .missingManifest:
            return "缺少 manifest.json"
        case .invalidManifestVersion:
            return "manifest.json 中的 version 无效"
        case .missingJSONFiles:
            return "该文件夹下必须包含 .json 文件"
        case .invalidImagesDirectory(let url):
            return "images 路径不是目录: \(url.path)"
        case .archiveCommandFailed(let command, let output):
            return "归档命令失败: \(command)\(output.isEmpty ? "" : "\n\(output)")"
        case .invalidArchive(let message):
            return "ZIP 文件无效: \(message)"
        case .unsupportedArchiveFeature(let message):
            return "ZIP 文件包含暂不支持的特性: \(message)"
        case .unsafeArchivePath(let path):
            return "ZIP 内路径不安全: \(path)"
        case .compressionFailed:
            return "压缩失败"
        case .decompressionFailed:
            return "解压失败"
        }
    }
}
