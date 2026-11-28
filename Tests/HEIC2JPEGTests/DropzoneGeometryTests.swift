import CoreGraphics
import XCTest
@testable import HEIC2JPEG

final class DropzoneGeometryTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 40, width: 1512, height: 900)

    func testCollapsedFrameIs10ptWideAndFlushToChosenEdge() {
        for vertical in VerticalPosition.allCases {
            let leftFrame = DropzoneGeometry.collapsedFrame(
                for: DropzonePosition(edge: .left, vertical: vertical),
                in: screen
            )
            XCTAssertEqual(leftFrame.width, 10)
            XCTAssertEqual(leftFrame.minX, screen.minX)

            let rightFrame = DropzoneGeometry.collapsedFrame(
                for: DropzonePosition(edge: .right, vertical: vertical),
                in: screen
            )
            XCTAssertEqual(rightFrame.width, 10)
            XCTAssertEqual(rightFrame.maxX, screen.maxX)
        }
    }

    func testVerticalOrderingTopAboveMiddleAboveBottom() {
        let top = DropzoneGeometry.collapsedFrame(
            for: DropzonePosition(edge: .right, vertical: .top),
            in: screen
        )
        let middle = DropzoneGeometry.collapsedFrame(
            for: DropzonePosition(edge: .right, vertical: .middle),
            in: screen
        )
        let bottom = DropzoneGeometry.collapsedFrame(
            for: DropzonePosition(edge: .right, vertical: .bottom),
            in: screen
        )

        XCTAssertGreaterThan(top.midY, middle.midY)
        XCTAssertGreaterThan(middle.midY, bottom.midY)
        XCTAssertEqual(middle.midY, screen.midY, accuracy: 0.5)
    }

    func testExpandedFrameAlwaysContainsCollapsedFrameAndStaysInsideScreen() {
        for edge in ScreenEdge.allCases {
            for vertical in VerticalPosition.allCases {
                let pos = DropzonePosition(edge: edge, vertical: vertical)
                let collapsed = DropzoneGeometry.collapsedFrame(for: pos, in: screen)
                let expanded = DropzoneGeometry.expandedFrame(for: pos, in: screen)

                XCTAssertTrue(
                    expanded.contains(collapsed),
                    "Expanded frame must fully contain collapsed frame for \(pos)"
                )
                XCTAssertTrue(
                    screen.contains(expanded),
                    "Expanded frame must stay within visible screen bounds for \(pos)"
                )
            }
        }
    }
}
