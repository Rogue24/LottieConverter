import Foundation

protocol ZipHandling {
    func zipContents(of sourceDirectoryURL: URL, to destinationArchiveURL: URL) throws
    func unzipArchive(at archiveURL: URL, to destinationDirectoryURL: URL) throws
}

struct ZipHandler: ZipHandling {
    func zipContents(of sourceDirectoryURL: URL, to destinationArchiveURL: URL) throws {
        try runDitto(arguments: [
            "-c",
            "-k",
            "--norsrc",
            sourceDirectoryURL.path,
            destinationArchiveURL.path,
        ])
    }

    func unzipArchive(at archiveURL: URL, to destinationDirectoryURL: URL) throws {
        try runDitto(arguments: [
            "-x",
            "-k",
            archiveURL.path,
            destinationDirectoryURL.path,
        ])
    }

    private func runDitto(arguments: [String]) throws {
        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()

        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            throw LottieConverterError.archiveCommandFailed(
                command: "/usr/bin/ditto \(arguments.joined(separator: " "))",
                output: error.localizedDescription
            )
        }

        process.waitUntilExit()

        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let combinedOutput = String(decoding: outputData + errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)

        guard process.terminationStatus == 0 else {
            throw LottieConverterError.archiveCommandFailed(
                command: "/usr/bin/ditto \(arguments.joined(separator: " "))",
                output: combinedOutput
            )
        }
    }
}
