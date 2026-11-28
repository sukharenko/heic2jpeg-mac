import CoreGraphics
import Foundation

public enum ScreenEdge: String, CaseIterable, Identifiable, Codable, Sendable {
    case left
    case right

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        }
    }
}

public enum VerticalPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case top
    case middle
    case bottom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .top: "Top"
        case .middle: "Middle"
        case .bottom: "Bottom"
        }
    }
}

public struct DropzonePosition: Equatable, Codable, Sendable {
    public var edge: ScreenEdge
    public var vertical: VerticalPosition

    public init(edge: ScreenEdge = .right, vertical: VerticalPosition = .middle) {
        self.edge = edge
        self.vertical = vertical
    }
}

public struct DropzoneGeometry: Sendable {
    public static let collapsedWidth: CGFloat = 10
    public static let collapsedHeight: CGFloat = 116
    public static let expandedWidth: CGFloat = 204
    public static let expandedHeight: CGFloat = 204
    public static let verticalEdgeInset: CGFloat = 28
    public static let dragProximityMargin: CGFloat = 56

    /// Returns the collapsed 10pt edge-tab frame in AppKit screen coordinates (bottom-left origin).
    public static func collapsedFrame(
        for position: DropzonePosition,
        in visibleFrame: CGRect
    ) -> CGRect {
        let x: CGFloat = switch position.edge {
        case .left:
            visibleFrame.minX
        case .right:
            visibleFrame.maxX - collapsedWidth
        }

        let y = originY(
            for: position.vertical,
            height: collapsedHeight,
            in: visibleFrame
        )

        return CGRect(x: x, y: y, width: collapsedWidth, height: collapsedHeight)
    }

    /// Returns the expanded dropzone panel frame, anchored flush to the same screen edge
    /// and aligned to the same vertical anchor as `collapsedFrame` so transitions never jump.
    public static func expandedFrame(
        for position: DropzonePosition,
        in visibleFrame: CGRect
    ) -> CGRect {
        let x: CGFloat = switch position.edge {
        case .left:
            visibleFrame.minX
        case .right:
            visibleFrame.maxX - expandedWidth
        }

        let collapsed = collapsedFrame(for: position, in: visibleFrame)
        let idealY: CGFloat = switch position.vertical {
        case .top:
            collapsed.maxY - expandedHeight
        case .middle:
            collapsed.midY - expandedHeight / 2
        case .bottom:
            collapsed.minY
        }

        let minY = visibleFrame.minY
        let maxY = max(minY, visibleFrame.maxY - expandedHeight)
        let clampedY = min(max(idealY, minY), maxY)

        return CGRect(x: x, y: clampedY, width: expandedWidth, height: expandedHeight)
    }

    /// Generous proximity hit area used while a file drag is active so the dropzone
    /// slides out smoothly as the user approaches the screen edge.
    public static func proximityTriggerFrame(
        for position: DropzonePosition,
        in visibleFrame: CGRect
    ) -> CGRect {
        let collapsed = collapsedFrame(for: position, in: visibleFrame)
        let width = collapsedWidth + dragProximityMargin
        let x: CGFloat = switch position.edge {
        case .left:
            visibleFrame.minX
        case .right:
            visibleFrame.maxX - width
        }

        let extraVertical: CGFloat = 36
        let minY = max(visibleFrame.minY, collapsed.minY - extraVertical)
        let maxY = min(visibleFrame.maxY, collapsed.maxY + extraVertical)
        return CGRect(x: x, y: minY, width: width, height: max(collapsed.height, maxY - minY))
    }

    private static func originY(
        for vertical: VerticalPosition,
        height: CGFloat,
        in visibleFrame: CGRect
    ) -> CGFloat {
        let inset = min(verticalEdgeInset, max(0, (visibleFrame.height - height) / 4))
        switch vertical {
        case .top:
            return visibleFrame.maxY - height - inset
        case .middle:
            return visibleFrame.midY - height / 2
        case .bottom:
            return visibleFrame.minY + inset
        }
    }
}
