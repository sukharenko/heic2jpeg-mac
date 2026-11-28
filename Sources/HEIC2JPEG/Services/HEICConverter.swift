import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct HEICConverter: Sendable {
    public let jpegQuality: Double
    private let accessProvider: any DirectoryAccessProviding

    public init(
        jpegQuality: Double = 0.9,
        accessProvider: any DirectoryAccessProviding = DirectDirectoryAccessProvider()
    ) {
        self.jpegQuality = min(max(jpegQuality, 0.1), 1.0)
        self.accessProvider = accessProvider
    }

    /// Checks whether a file URL is a supported HEIC/HEIF image.
    public static func isSupportedHEICFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "heic" || ext == "heif" || ext == "hif" {
            return true
        }

        if let values = try? url.resourceValues(forKeys: [.contentTypeKey]),
           let contentType = values.contentType {
            return contentType.conforms(to: .heic) || contentType.conforms(to: .heif)
        }

        if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
            return utType.conforms(to: .heic) || utType.conforms(to: .heif)
        }

        return false
    }

    /// Expands dropped URLs (individual files or folders) into candidate file URLs.
    public static func collectCandidateFiles(from droppedURLs: [URL]) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []
        var seen = Set<String>()

        func appendUnique(_ url: URL) {
            let standardized = url.standardizedFileURL
            if seen.insert(standardized.path).inserted {
                results.append(standardized)
            }
        }

        for rawURL in droppedURLs {
            let url = rawURL.standardizedFileURL
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
                appendUnique(url)
                continue
            }

            if isDir.boolValue {
                guard let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .contentTypeKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }

                for case let childURL as URL in enumerator {
                    let isRegular = (try? childURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                    if isRegular {
                        appendUnique(childURL)
                    }
                }
            } else {
                appendUnique(url)
            }
        }

        return results
    }

    /// Converts all HEIC/HEIF files found in `droppedURLs`, saving `.jpg` files in each source file's folder.
    public func convertBatch(
        urls droppedURLs: [URL],
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> BatchConversionSummary {
        let candidates = Self.collectCandidateFiles(from: droppedURLs)
        let heicFiles = candidates.filter { Self.isSupportedHEICFile($0) }
        let skippedCount = candidates.count - heicFiles.count

        guard !heicFiles.isEmpty else {
            return BatchConversionSummary(
                converted: [],
                skippedNonHEICCount: skippedCount,
                failures: []
            )
        }

        // Group by parent directory so we ask for sandbox access at most once per directory.
        let groupedByDirectory = Dictionary(grouping: heicFiles) {
            $0.deletingLastPathComponent().standardizedFileURL
        }

        var accessTokens: [URL: DirectoryAccessToken] = [:]
        var deniedDirectories = Set<URL>()

        for directory in groupedByDirectory.keys.sorted(by: { $0.path < $1.path }) {
            if let token = await accessProvider.acquireWriteAccess(for: directory) {
                accessTokens[directory] = token
            } else {
                deniedDirectories.insert(directory)
            }
        }

        defer {
            for token in accessTokens.values {
                token.release()
            }
        }

        let accessibleFiles = heicFiles.filter {
            !deniedDirectories.contains($0.deletingLastPathComponent().standardizedFileURL)
        }

        if accessibleFiles.isEmpty && !deniedDirectories.isEmpty {
            return BatchConversionSummary(
                converted: [],
                skippedNonHEICCount: skippedCount,
                failures: [],
                accessCancelled: true
            )
        }

        // Pre-allocate collision-safe destination URLs serially to avoid filename races
        // when converting multiple files concurrently (e.g., photo.heic + photo.heif).
        var workItems: [(source: URL, destination: URL)] = []
        var reservedPaths = Set<String>()
        for sourceURL in accessibleFiles {
            let destURL = Self.uniqueJPEGDestinationURL(for: sourceURL, reservedPaths: &reservedPaths)
            workItems.append((source: sourceURL, destination: destURL))
        }

        let totalCount = workItems.count
        let quality = self.jpegQuality

        // Bounded concurrency (up to 4 concurrent conversions) keeps memory low on large photo drops.
        let maxConcurrency = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount))
        var converted: [ConversionItemResult] = []
        var failures: [ConversionFailure] = []
        var completed = 0

        await withTaskGroup(of: Result<ConversionItemResult, ConversionFailure>.self) { group in
            var nextIndex = 0

            func enqueueNext() {
                guard nextIndex < workItems.count else { return }
                let item = workItems[nextIndex]
                nextIndex += 1
                group.addTask {
                    do {
                        try Self.convertSingleFile(
                            from: item.source,
                            to: item.destination,
                            quality: quality
                        )
                        return .success(ConversionItemResult(
                            sourceURL: item.source,
                            destinationURL: item.destination
                        ))
                    } catch {
                        return .failure(ConversionFailure(
                            sourceURL: item.source,
                            message: error.localizedDescription
                        ))
                    }
                }
            }

            for _ in 0..<min(maxConcurrency, workItems.count) {
                enqueueNext()
            }

            for await result in group {
                completed += 1
                switch result {
                case .success(let item):
                    converted.append(item)
                case .failure(let failure):
                    failures.append(failure)
                }
                onProgress?(completed, totalCount)
                enqueueNext()
            }
        }

        // Record any files whose directories were denied when other directories succeeded.
        for directory in deniedDirectories {
            for file in groupedByDirectory[directory] ?? [] {
                failures.append(ConversionFailure(
                    sourceURL: file,
                    message: ConversionError.directoryAccessDenied(directory).localizedDescription
                ))
            }
        }

        return BatchConversionSummary(
            converted: converted,
            skippedNonHEICCount: skippedCount,
            failures: failures,
            accessCancelled: false
        )
    }

    /// Computes a collision-free `.jpg` URL in the same directory as `sourceURL`.
    public static func uniqueJPEGDestinationURL(
        for sourceURL: URL,
        reservedPaths: inout Set<String>,
        fileManager: FileManager = .default
    ) -> URL {
        let directory = sourceURL.deletingLastPathComponent()
        let baseName = sourceURL.deletingPathExtension().lastPathComponent

        var candidate = directory.appendingPathComponent("\(baseName).jpg")
        var counter = 1

        while fileManager.fileExists(atPath: candidate.path) || reservedPaths.contains(candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) (\(counter)).jpg")
            counter += 1
        }

        reservedPaths.insert(candidate.path)
        return candidate
    }

    /// Performs the ImageIO HEIC -> JPEG conversion, preserving EXIF, orientation, and ICC color profile.
    public static func convertSingleFile(
        from sourceURL: URL,
        to destinationURL: URL,
        quality: Double = 0.9
    ) throws {
        guard isSupportedHEICFile(sourceURL) else {
            throw ConversionError.unsupportedFormat(sourceURL)
        }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let imageSource = CGImageSourceCreateWithURL(sourceURL as CFURL, sourceOptions as CFDictionary) else {
            throw ConversionError.failedToReadSource(sourceURL)
        }

        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ConversionError.failedToCreateDestination(destinationURL)
        }

        let encodeOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]

        // Primary ImageIO fast-path: copies pixel image + EXIF/GPS/orientation/ICC color profile directly.
        CGImageDestinationAddImageFromSource(destination, imageSource, 0, encodeOptions as CFDictionary)

        if CGImageDestinationFinalize(destination) {
            return
        }

        // Fallback path: decode CGImage explicitly and attach source metadata properties.
        try? FileManager.default.removeItem(at: destinationURL)

        guard let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            throw ConversionError.failedToReadSource(sourceURL)
        }

        guard let fallbackDestination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ConversionError.failedToCreateDestination(destinationURL)
        }

        var mergedProperties: [CFString: Any] = [:]
        if let sourceProperties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any] {
            mergedProperties = sourceProperties
        }
        mergedProperties[kCGImageDestinationLossyCompressionQuality] = quality

        CGImageDestinationAddImage(fallbackDestination, cgImage, mergedProperties as CFDictionary)

        guard CGImageDestinationFinalize(fallbackDestination) else {
            try? FileManager.default.removeItem(at: destinationURL)
            throw ConversionError.failedToEncodeJPEG(sourceURL)
        }
    }
}
