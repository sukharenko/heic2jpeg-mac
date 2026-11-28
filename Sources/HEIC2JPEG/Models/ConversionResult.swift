import Foundation

public enum ConversionError: LocalizedError, Sendable {
    case unsupportedFormat(URL)
    case failedToReadSource(URL)
    case failedToCreateDestination(URL)
    case failedToEncodeJPEG(URL)
    case directoryAccessDenied(URL)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let url):
            "Unsupported file format: \(url.lastPathComponent)"
        case .failedToReadSource(let url):
            "Could not read \(url.lastPathComponent)"
        case .failedToCreateDestination(let url):
            "Could not create \(url.lastPathComponent)"
        case .failedToEncodeJPEG(let url):
            "Failed to encode JPEG for \(url.lastPathComponent)"
        case .directoryAccessDenied(let url):
            "Write access was not granted for “\(url.lastPathComponent)”"
        }
    }
}

public struct ConversionItemResult: Sendable {
    public let sourceURL: URL
    public let destinationURL: URL

    public init(sourceURL: URL, destinationURL: URL) {
        self.sourceURL = sourceURL
        self.destinationURL = destinationURL
    }
}

public struct ConversionFailure: LocalizedError, Sendable {
    public let sourceURL: URL
    public let message: String

    public init(sourceURL: URL, message: String) {
        self.sourceURL = sourceURL
        self.message = message
    }

    public var errorDescription: String? { message }
}

public struct BatchConversionSummary: Sendable {
    public let converted: [ConversionItemResult]
    public let skippedNonHEICCount: Int
    public let failures: [ConversionFailure]
    public let accessCancelled: Bool

    public init(
        converted: [ConversionItemResult],
        skippedNonHEICCount: Int,
        failures: [ConversionFailure],
        accessCancelled: Bool = false
    ) {
        self.converted = converted
        self.skippedNonHEICCount = skippedNonHEICCount
        self.failures = failures
        self.accessCancelled = accessCancelled
    }

    public var convertedCount: Int { converted.count }
    public var failureCount: Int { failures.count }
}
