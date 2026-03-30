//
//  ZipHandler.swift
//  LottieConverter
//
//  Created by aa on 2026/03/30.
//

import Foundation
import zlib

protocol ZipHandling {
    func zipContents(of sourceDirectoryURL: URL, to destinationArchiveURL: URL) throws
    func unzipArchive(at archiveURL: URL, to destinationDirectoryURL: URL) throws
}

struct ZipHandler: ZipHandling {
    func zipContents(of sourceDirectoryURL: URL, to destinationArchiveURL: URL) throws {
        let fileManager = FileManager.default
        guard FileHelper.isDirectory(sourceDirectoryURL) else {
            throw LottieConverterError.invalidInput("输入路径必须是文件夹")
        }

        let fileURLs = try collectedFileURLs(in: sourceDirectoryURL)

        fileManager.createFile(atPath: destinationArchiveURL.path, contents: nil)
        let fileHandle = try FileHandle(forWritingTo: destinationArchiveURL)
        defer { try? fileHandle.close() }

        // 手写 ZIP 的关键点是两段结构：
        // 1. 每个文件前面的 local file header
        // 2. 文件尾部汇总所有条目的 central directory
        var centralDirectory = Data()
        var localHeaderOffset: UInt32 = 0

        for fileURL in fileURLs {
            let relativePath = try relativeArchivePath(for: fileURL, relativeTo: sourceDirectoryURL)
            let fileData = try Data(contentsOf: fileURL)
            let checksum = CRC32.checksum(data: fileData)
            let compressedData = try Self.deflate(fileData)

            let compressionMethod: UInt16
            let payload: Data
            // 如果压缩后反而更大，就按 ZIP 规范直接存原文。
            if compressedData.count < fileData.count {
                compressionMethod = 8
                payload = compressedData
            } else {
                compressionMethod = 0
                payload = fileData
            }

            let compressedSize = try Self.checkedUInt32(payload.count)
            let uncompressedSize = try Self.checkedUInt32(fileData.count)
            let nameData = Data(relativePath.utf8)
            let (dosTime, dosDate) = try dosTimestamp(for: fileURL)
            let generalPurposeBitFlag: UInt16 = 0x0800

            var localHeader = Data()
            localHeader.appendUInt32LE(0x04034b50)
            localHeader.appendUInt16LE(20)
            localHeader.appendUInt16LE(generalPurposeBitFlag)
            localHeader.appendUInt16LE(compressionMethod)
            localHeader.appendUInt16LE(dosTime)
            localHeader.appendUInt16LE(dosDate)
            localHeader.appendUInt32LE(checksum)
            localHeader.appendUInt32LE(compressedSize)
            localHeader.appendUInt32LE(uncompressedSize)
            localHeader.appendUInt16LE(try Self.checkedUInt16(nameData.count))
            localHeader.appendUInt16LE(0)
            localHeader.append(nameData)

            try fileHandle.write(contentsOf: localHeader)
            try fileHandle.write(contentsOf: payload)

            var centralDirectoryEntry = Data()
            centralDirectoryEntry.appendUInt32LE(0x02014b50)
            centralDirectoryEntry.appendUInt16LE(20)
            centralDirectoryEntry.appendUInt16LE(20)
            centralDirectoryEntry.appendUInt16LE(generalPurposeBitFlag)
            centralDirectoryEntry.appendUInt16LE(compressionMethod)
            centralDirectoryEntry.appendUInt16LE(dosTime)
            centralDirectoryEntry.appendUInt16LE(dosDate)
            centralDirectoryEntry.appendUInt32LE(checksum)
            centralDirectoryEntry.appendUInt32LE(compressedSize)
            centralDirectoryEntry.appendUInt32LE(uncompressedSize)
            centralDirectoryEntry.appendUInt16LE(try Self.checkedUInt16(nameData.count))
            centralDirectoryEntry.appendUInt16LE(0)
            centralDirectoryEntry.appendUInt16LE(0)
            centralDirectoryEntry.appendUInt16LE(0)
            centralDirectoryEntry.appendUInt16LE(0)
            centralDirectoryEntry.appendUInt32LE(0)
            centralDirectoryEntry.appendUInt32LE(localHeaderOffset)
            centralDirectoryEntry.append(nameData)
            centralDirectory.append(centralDirectoryEntry)

            localHeaderOffset += try Self.checkedUInt32(localHeader.count + payload.count)
        }

        let centralDirectoryOffset = localHeaderOffset
        try fileHandle.write(contentsOf: centralDirectory)

        var endOfCentralDirectory = Data()
        endOfCentralDirectory.appendUInt32LE(0x06054b50)
        endOfCentralDirectory.appendUInt16LE(0)
        endOfCentralDirectory.appendUInt16LE(0)
        endOfCentralDirectory.appendUInt16LE(try Self.checkedUInt16(fileURLs.count))
        endOfCentralDirectory.appendUInt16LE(try Self.checkedUInt16(fileURLs.count))
        endOfCentralDirectory.appendUInt32LE(try Self.checkedUInt32(centralDirectory.count))
        endOfCentralDirectory.appendUInt32LE(centralDirectoryOffset)
        endOfCentralDirectory.appendUInt16LE(0)
        try fileHandle.write(contentsOf: endOfCentralDirectory)
    }

    func unzipArchive(at archiveURL: URL, to destinationDirectoryURL: URL) throws {
        let archiveData = try Data(contentsOf: archiveURL)
        // 先从 central directory 拿到完整目录表，再回头逐条定位本地文件头，
        // 这样比从头顺扫 local header 更稳，也更方便做一致性校验。
        let centralDirectory = try Self.readCentralDirectory(from: archiveData)
        try FileManager.default.createDirectory(at: destinationDirectoryURL, withIntermediateDirectories: true)

        for entry in centralDirectory.entries {
            let relativePath = try Self.safeArchivePath(entry.fileName)
            guard !relativePath.isEmpty else {
                continue
            }

            let destinationURL = destinationDirectoryURL.appendingPathComponent(relativePath, isDirectory: entry.isDirectory)

            if entry.isDirectory {
                try FileManager.default.createDirectory(at: destinationURL, withIntermediateDirectories: true)
                continue
            }

            let localRecord = try Self.readLocalFileRecord(for: entry, archiveData: archiveData)
            let fileData: Data

            switch entry.compressionMethod {
            case 0:
                fileData = localRecord.compressedPayload
            case 8:
                fileData = try Self.inflate(localRecord.compressedPayload, expectedSize: Int(entry.uncompressedSize))
            default:
                throw LottieConverterError.unsupportedArchiveFeature("compression method \(entry.compressionMethod)")
            }

            // 同时校验大小和 CRC32，避免把损坏归档静默解出来。
            guard fileData.count == entry.uncompressedSize else {
                throw LottieConverterError.invalidArchive("文件大小与 central directory 不一致: \(entry.fileName)")
            }

            let checksum = CRC32.checksum(data: fileData)
            guard checksum == entry.crc32 else {
                throw LottieConverterError.invalidArchive("CRC32 校验失败: \(entry.fileName)")
            }

            try FileManager.default.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileData.write(to: destinationURL, options: .atomic)
        }
    }

    private func collectedFileURLs(in directoryURL: URL) throws -> [URL] {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        ) else {
            return []
        }

        var files: [URL] = []
        for case let fileURL as URL in enumerator where FileHelper.isRegularFile(fileURL) {
            files.append(fileURL)
        }

        return files.sorted { lhs, rhs in
            lhs.path < rhs.path
        }
    }

    private func relativeArchivePath(for fileURL: URL, relativeTo rootURL: URL) throws -> String {
        let rootComponents = rootURL.standardizedFileURL.pathComponents
        let fileComponents = fileURL.standardizedFileURL.pathComponents

        guard fileComponents.starts(with: rootComponents) else {
            throw LottieConverterError.invalidInput("文件不在待压缩目录中: \(fileURL.path)")
        }

        return fileComponents
            .dropFirst(rootComponents.count)
            .joined(separator: "/")
    }

    private func dosTimestamp(for fileURL: URL) throws -> (UInt16, UInt16) {
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let date = (attributes[.modificationDate] as? Date) ?? Date()
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)

        let year = min(max(components.year ?? 1980, 1980), 2107)
        let month = min(max(components.month ?? 1, 1), 12)
        let day = min(max(components.day ?? 1, 1), 31)
        let hour = min(max(components.hour ?? 0, 0), 23)
        let minute = min(max(components.minute ?? 0, 0), 59)
        let second = min(max(components.second ?? 0, 0), 59)

        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }

    private static func checkedUInt16(_ value: Int) throws -> UInt16 {
        guard let result = UInt16(exactly: value) else {
            throw LottieConverterError.unsupportedArchiveFeature("字段超过 UInt16 上限")
        }
        return result
    }

    private static func checkedUInt32(_ value: Int) throws -> UInt32 {
        guard let result = UInt32(exactly: value) else {
            throw LottieConverterError.unsupportedArchiveFeature("字段超过 UInt32 上限")
        }
        return result
    }

    private static func deflate(_ data: Data) throws -> Data {
        var stream = z_stream()
        let status = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            // 负数 windowBits 表示读写“裸 deflate”流。
            // ZIP 容器自己管理头和校验，所以这里不能写 zlib/gzip 头。
            -MAX_WBITS,
            MAX_MEM_LEVEL,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard status == Z_OK else {
            throw LottieConverterError.compressionFailed
        }
        defer { deflateEnd(&stream) }

        let destinationBufferSize = 64 * 1024
        let sourceFallback = UnsafeMutablePointer<Bytef>.allocate(capacity: 1)
        let destinationBuffer = UnsafeMutablePointer<Bytef>.allocate(capacity: destinationBufferSize)
        defer {
            sourceFallback.deallocate()
            destinationBuffer.deallocate()
        }

        var output = Data()
        return try data.withUnsafeBytes { rawBuffer in
            stream.next_in = rawBuffer.baseAddress
                .map { UnsafeMutablePointer<Bytef>(mutating: $0.assumingMemoryBound(to: Bytef.self)) }
                ?? sourceFallback
            stream.avail_in = uInt(rawBuffer.count)

            repeat {
                stream.next_out = destinationBuffer
                stream.avail_out = uInt(destinationBufferSize)

                let flush = stream.avail_in == 0 ? Z_FINISH : Z_NO_FLUSH
                let processStatus = zlib.deflate(&stream, flush)
                let producedCount = destinationBufferSize - Int(stream.avail_out)
                if producedCount > 0 {
                    output.append(destinationBuffer, count: producedCount)
                }

                switch processStatus {
                case Z_OK:
                    continue
                case Z_STREAM_END:
                    return output
                default:
                    throw LottieConverterError.compressionFailed
                }
            } while true
        }
    }

    private static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        var stream = z_stream()
        let status = inflateInit2_(
            &stream,
            // 解压时也按裸 deflate 读取，和 ZIP entry 的存储格式对应。
            -MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard status == Z_OK else {
            throw LottieConverterError.decompressionFailed
        }
        defer { inflateEnd(&stream) }

        let destinationBufferSize = max(64 * 1024, expectedSize)
        let sourceFallback = UnsafeMutablePointer<Bytef>.allocate(capacity: 1)
        let destinationBuffer = UnsafeMutablePointer<Bytef>.allocate(capacity: destinationBufferSize)
        defer {
            sourceFallback.deallocate()
            destinationBuffer.deallocate()
        }

        var output = Data()
        output.reserveCapacity(expectedSize)

        return try data.withUnsafeBytes { rawBuffer in
            stream.next_in = rawBuffer.baseAddress
                .map { UnsafeMutablePointer<Bytef>(mutating: $0.assumingMemoryBound(to: Bytef.self)) }
                ?? sourceFallback
            stream.avail_in = uInt(rawBuffer.count)

            repeat {
                stream.next_out = destinationBuffer
                stream.avail_out = uInt(destinationBufferSize)

                let processStatus = zlib.inflate(&stream, Z_NO_FLUSH)
                let producedCount = destinationBufferSize - Int(stream.avail_out)
                if producedCount > 0 {
                    output.append(destinationBuffer, count: producedCount)
                }

                switch processStatus {
                case Z_OK:
                    continue
                case Z_STREAM_END:
                    return output
                default:
                    throw LottieConverterError.decompressionFailed
                }
            } while true
        }
    }

    private static func readCentralDirectory(from archiveData: Data) throws -> ZIPCentralDirectory {
        // ZIP 的目录表在文件尾部，所以先找 EOCD，再反推出 central directory 区间。
        let endOfCentralDirectoryOffset = try findEndOfCentralDirectory(in: archiveData)
        let entryCount = Int(archiveData.readUInt16LE(at: endOfCentralDirectoryOffset + 10))
        let centralDirectorySize = Int(archiveData.readUInt32LE(at: endOfCentralDirectoryOffset + 12))
        let centralDirectoryOffset = Int(archiveData.readUInt32LE(at: endOfCentralDirectoryOffset + 16))

        guard centralDirectoryOffset + centralDirectorySize <= archiveData.count else {
            throw LottieConverterError.invalidArchive("central directory 越界")
        }

        var entries: [ZIPCentralDirectoryEntry] = []
        var cursor = centralDirectoryOffset

        for _ in 0..<entryCount {
            guard cursor + 46 <= archiveData.count else {
                throw LottieConverterError.invalidArchive("central directory 记录不完整")
            }

            guard archiveData.readUInt32LE(at: cursor) == 0x02014b50 else {
                throw LottieConverterError.invalidArchive("central directory 签名错误")
            }

            let generalPurposeBitFlag = archiveData.readUInt16LE(at: cursor + 8)
            // 先明确拒绝我们没有实现的特性，避免后续把数据按错误方式解读。
            if generalPurposeBitFlag & 0x0001 != 0 {
                throw LottieConverterError.unsupportedArchiveFeature("暂不支持加密 ZIP")
            }

            let compressionMethod = archiveData.readUInt16LE(at: cursor + 10)
            let crc32 = archiveData.readUInt32LE(at: cursor + 16)
            let compressedSize = Int(archiveData.readUInt32LE(at: cursor + 20))
            let uncompressedSize = Int(archiveData.readUInt32LE(at: cursor + 24))
            let fileNameLength = Int(archiveData.readUInt16LE(at: cursor + 28))
            let extraFieldLength = Int(archiveData.readUInt16LE(at: cursor + 30))
            let commentLength = Int(archiveData.readUInt16LE(at: cursor + 32))
            let localHeaderOffset = Int(archiveData.readUInt32LE(at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + fileNameLength
            guard nameEnd <= archiveData.count else {
                throw LottieConverterError.invalidArchive("central directory 文件名越界")
            }

            let nameData = archiveData.subdata(in: nameStart..<nameEnd)
            let fileName = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)

            entries.append(
                ZIPCentralDirectoryEntry(
                    fileName: fileName,
                    isDirectory: fileName.hasSuffix("/"),
                    generalPurposeBitFlag: generalPurposeBitFlag,
                    compressionMethod: compressionMethod,
                    crc32: crc32,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localHeaderOffset: localHeaderOffset
                )
            )

            cursor = nameEnd + extraFieldLength + commentLength
        }

        return ZIPCentralDirectory(entries: entries)
    }

    private static func findEndOfCentralDirectory(in archiveData: Data) throws -> Int {
        let minimumRecordLength = 22
        guard archiveData.count >= minimumRecordLength else {
            throw LottieConverterError.invalidArchive("文件过小")
        }

        let searchStart = max(0, archiveData.count - (minimumRecordLength + Int(UInt16.max)))
        let signature: UInt32 = 0x06054b50

        for offset in stride(from: archiveData.count - minimumRecordLength, through: searchStart, by: -1) {
            if archiveData.readUInt32LE(at: offset) == signature {
                return offset
            }
        }

        throw LottieConverterError.invalidArchive("未找到 end of central directory")
    }

    private static func readLocalFileRecord(for entry: ZIPCentralDirectoryEntry, archiveData: Data) throws -> ZIPLocalFileRecord {
        let offset = entry.localHeaderOffset
        guard offset + 30 <= archiveData.count else {
            throw LottieConverterError.invalidArchive("local header 越界: \(entry.fileName)")
        }

        guard archiveData.readUInt32LE(at: offset) == 0x04034b50 else {
            throw LottieConverterError.invalidArchive("local header 签名错误: \(entry.fileName)")
        }

        let fileNameLength = Int(archiveData.readUInt16LE(at: offset + 26))
        let extraFieldLength = Int(archiveData.readUInt16LE(at: offset + 28))
        let payloadOffset = offset + 30 + fileNameLength + extraFieldLength
        let payloadEnd = payloadOffset + entry.compressedSize

        guard payloadEnd <= archiveData.count else {
            throw LottieConverterError.invalidArchive("文件数据越界: \(entry.fileName)")
        }

        return ZIPLocalFileRecord(
            compressedPayload: archiveData.subdata(in: payloadOffset..<payloadEnd)
        )
    }

    private static func safeArchivePath(_ path: String) throws -> String {
        let components = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)

        guard !components.isEmpty else {
            return ""
        }

        if path.hasPrefix("/") || components.contains("..") {
            throw LottieConverterError.unsafeArchivePath(path)
        }

        return components.joined(separator: "/")
    }
}

private struct ZIPCentralDirectory {
    let entries: [ZIPCentralDirectoryEntry]
}

private struct ZIPCentralDirectoryEntry {
    let fileName: String
    let isDirectory: Bool
    let generalPurposeBitFlag: UInt16
    let compressionMethod: UInt16
    let crc32: UInt32
    let compressedSize: Int
    let uncompressedSize: Int
    let localHeaderOffset: Int
}

private struct ZIPLocalFileRecord {
    let compressedPayload: Data
}

private enum CRC32 {
    private static let polynomial: UInt32 = 0xEDB88320
    private static let table: [UInt32] = (0..<256).map { byte in
        var value = UInt32(byte)
        for _ in 0..<8 {
            if value & 1 == 1 {
                value = (value >> 1) ^ polynomial
            } else {
                value >>= 1
            }
        }
        return value
    }

    static func checksum(data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF

        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = (crc >> 8) ^ table[index]
        }

        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendUInt16LE(_ value: UInt16) {
        append(UInt8(truncatingIfNeeded: value & 0x00FF))
        append(UInt8(truncatingIfNeeded: (value >> 8) & 0x00FF))
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        append(UInt8(truncatingIfNeeded: value & 0x000000FF))
        append(UInt8(truncatingIfNeeded: (value >> 8) & 0x000000FF))
        append(UInt8(truncatingIfNeeded: (value >> 16) & 0x000000FF))
        append(UInt8(truncatingIfNeeded: (value >> 24) & 0x000000FF))
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
