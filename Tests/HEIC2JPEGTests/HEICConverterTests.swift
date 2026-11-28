import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import HEIC2JPEG

final class HEICConverterTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HEIC2JPEGTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        try super.tearDownWithError()
    }

    func testSingleHEICConversionCreatesValidJPEGInSameFolder() async throws {
        let heicURL = tempDirectory.appendingPathComponent("vacation.HEIC")
        try createSampleHEIC(at: heicURL, width: 120, height: 80, includeExifModel: "TestCam 16 Pro")

        let converter = HEICConverter(jpegQuality: 0.9, accessProvider: DirectDirectoryAccessProvider())
        let summary = await converter.convertBatch(urls: [heicURL])

        XCTAssertEqual(summary.convertedCount, 1)
        XCTAssertEqual(summary.skippedNonHEICCount, 0)
        XCTAssertEqual(summary.failureCount, 0)
        XCTAssertFalse(summary.accessCancelled)

        let expectedJPG = tempDirectory.appendingPathComponent("vacation.jpg")
        XCTAssertEqual(summary.converted.first?.destinationURL.standardizedFileURL, expectedJPG.standardizedFileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedJPG.path))

        // Verify valid JPEG magic bytes (FF D8 FF)
        let data = try Data(contentsOf: expectedJPG)
        XCTAssertGreaterThan(data.count, 32)
        XCTAssertEqual(data[0], 0xFF)
        XCTAssertEqual(data[1], 0xD8)
        XCTAssertEqual(data[2], 0xFF)

        // Verify decoded JPEG dimensions & preserved EXIF metadata
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(expectedJPG as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 120)
        XCTAssertEqual(props[kCGImagePropertyPixelHeight] as? Int, 80)

        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        XCTAssertEqual(tiff?[kCGImagePropertyTIFFModel] as? String, "TestCam 16 Pro")
    }

    func testBatchConversionHandlesMultipleFilesAndSkipsNonHEIC() async throws {
        let heic1 = tempDirectory.appendingPathComponent("img_1.heic")
        let heic2 = tempDirectory.appendingPathComponent("img_2.HEIF")
        let txtFile = tempDirectory.appendingPathComponent("notes.txt")

        try createSampleHEIC(at: heic1, width: 64, height: 64)
        try createSampleHEIC(at: heic2, width: 96, height: 48)
        try Data("hello".utf8).write(to: txtFile)

        let converter = HEICConverter(jpegQuality: 0.9, accessProvider: DirectDirectoryAccessProvider())
        let summary = await converter.convertBatch(urls: [heic1, heic2, txtFile])

        XCTAssertEqual(summary.convertedCount, 2)
        XCTAssertEqual(summary.skippedNonHEICCount, 1)
        XCTAssertEqual(summary.failureCount, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("img_1.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("img_2.jpg").path))
    }

    func testCollisionAvoidanceDoesNotOverwriteExistingJPEG() async throws {
        let heicURL = tempDirectory.appendingPathComponent("photo.heic")
        let existingJPG = tempDirectory.appendingPathComponent("photo.jpg")
        let sentinel = Data("existing-user-jpg".utf8)

        try createSampleHEIC(at: heicURL, width: 40, height: 40)
        try sentinel.write(to: existingJPG)

        let converter = HEICConverter(jpegQuality: 0.9, accessProvider: DirectDirectoryAccessProvider())
        let summary = await converter.convertBatch(urls: [heicURL])

        XCTAssertEqual(summary.convertedCount, 1)
        let createdURL = try XCTUnwrap(summary.converted.first?.destinationURL)
        XCTAssertEqual(createdURL.lastPathComponent, "photo (1).jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: createdURL.path))
        XCTAssertEqual(try Data(contentsOf: existingJPG), sentinel)
    }

    func testFolderDropExpandsAndConvertsContainedHEICFiles() async throws {
        let subFolder = tempDirectory.appendingPathComponent("Album", isDirectory: true)
        try FileManager.default.createDirectory(at: subFolder, withIntermediateDirectories: true)

        let photoA = subFolder.appendingPathComponent("a.heic")
        let photoB = subFolder.appendingPathComponent("b.heic")
        try createSampleHEIC(at: photoA, width: 32, height: 32)
        try createSampleHEIC(at: photoB, width: 32, height: 32)

        let converter = HEICConverter(jpegQuality: 0.85, accessProvider: DirectDirectoryAccessProvider())
        let summary = await converter.convertBatch(urls: [subFolder])

        XCTAssertEqual(summary.convertedCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: subFolder.appendingPathComponent("a.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: subFolder.appendingPathComponent("b.jpg").path))
    }

    // MARK: - Helpers

    private func createSampleHEIC(
        at url: URL,
        width: Int,
        height: Int,
        includeExifModel: String? = nil
    ) throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ))

        context.setFillColor(red: 0.18, green: 0.52, blue: 0.88, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = try XCTUnwrap(context.makeImage())

        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.heic.identifier as CFString,
            1,
            nil
        ))

        var properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.9
        ]
        if let model = includeExifModel {
            properties[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFModel: model
            ]
        }

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "Failed to generate test HEIC fixture")
    }
}
