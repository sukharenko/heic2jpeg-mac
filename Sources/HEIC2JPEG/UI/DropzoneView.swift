import Observation
import SwiftUI

public enum DropzonePhase: Equatable {
    case idle
    case dragHover(fileCount: Int, hasSupportedFiles: Bool)
    case converting(completed: Int, total: Int)
    case completed(converted: Int, skipped: Int, failed: Int)
    case unsupportedOnly
    case accessCancelled
    case error(String)

    public var isExpanded: Bool {
        self != .idle
    }
}

@MainActor
@Observable
public final class DropzoneViewModel {
    public var position: DropzonePosition
    public var phase: DropzonePhase = .idle

    public init(position: DropzonePosition = DropzonePosition()) {
        self.position = position
    }
}

public struct DropzoneView: View {
    public let viewModel: DropzoneViewModel

    public init(viewModel: DropzoneViewModel) {
        self.viewModel = viewModel
    }

    private var isLeftEdge: Bool {
        viewModel.position.edge == .left
    }

    private var isExpanded: Bool {
        viewModel.phase.isExpanded
    }

    private var alignment: Alignment {
        switch (viewModel.position.edge, viewModel.position.vertical) {
        case (.left, .top): .topLeading
        case (.left, .middle): .leading
        case (.left, .bottom): .bottomLeading
        case (.right, .top): .topTrailing
        case (.right, .middle): .trailing
        case (.right, .bottom): .bottomTrailing
        }
    }

    public var body: some View {
        ZStack(alignment: alignment) {
            Color.clear
            if isExpanded {
                expandedCard
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: isLeftEdge ? .leading : .trailing)
                                .combined(with: .opacity),
                            removal: .move(edge: isLeftEdge ? .leading : .trailing)
                                .combined(with: .opacity)
                        )
                    )
            } else {
                collapsedHandle
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: viewModel.phase)
    }

    // MARK: - Collapsed 10pt edge handle

    private var collapsedHandle: some View {
        let shape = edgeFlushShape(innerRadius: 7)
        return ZStack {
            Capsule()
                .fill(Color.primary.opacity(0.45))
                .frame(width: 3, height: 34)
        }
        .frame(
            width: DropzoneGeometry.collapsedWidth,
            height: DropzoneGeometry.collapsedHeight
        )
        .modifier(EdgeSurfaceStyle(shape: shape, prominentBorder: false))
    }

    // MARK: - Expanded dropzone card

    private var expandedCard: some View {
        let shape = edgeFlushShape(innerRadius: 22)
        return VStack(spacing: 10) {
            phaseContent
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .frame(width: 184, height: 184)
        .modifier(EdgeSurfaceStyle(shape: shape, prominentBorder: isActiveValidDrag))
        .overlay {
            if isActiveValidDrag {
                shape
                    .strokeBorder(
                        Color.accentColor.opacity(0.85),
                        style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                    )
                    .padding(6)
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 14, x: isLeftEdge ? 4 : -4, y: 6)
    }

    private var isActiveValidDrag: Bool {
        if case .dragHover(_, let supported) = viewModel.phase {
            return supported
        }
        return false
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch viewModel.phase {
        case .idle:
            EmptyView()

        case .dragHover(let count, let hasSupported):
            if hasSupported {
                Image(systemName: "photo.badge.arrow.down")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .symbolRenderingMode(.hierarchical)

                Text(count > 1 ? "Drop \(count) files" : "Drop HEIC")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("Convert to JPG")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(.orange)

                Text("HEIC / HEIF only")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("Unsupported file type")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

        case .converting(let completed, let total):
            ProgressView()
                .controlSize(.large)
                .padding(.bottom, 2)

            Text(total > 1 ? "Converting \(completed)/\(total)" : "Converting…")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .monospacedDigit()

            Text("Saving JPG")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

        case .completed(let converted, let skipped, let failed):
            Image(systemName: failed == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(failed == 0 ? .green : .orange)

            Text(converted == 1 ? "JPG Saved" : "\(converted) JPGs Saved")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)

            if let subtitle = completionSubtitle(skipped: skipped, failed: failed) {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

        case .unsupportedOnly:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.orange)

            Text("HEIC / HEIF only")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text("No HEIC images found")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

        case .accessCancelled:
            Image(systemName: "lock.slash")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.secondary)

            Text("Permission Needed")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text("Folder write cancelled")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

        case .error(let message):
            Image(systemName: "xmark.octagon.fill")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.red)

            Text("Conversion Failed")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text(message)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
    }

    private func completionSubtitle(skipped: Int, failed: Int) -> String? {
        var parts: [String] = []
        if skipped > 0 { parts.append("\(skipped) skipped") }
        if failed > 0 { parts.append("\(failed) failed") }
        return parts.isEmpty ? "In source folder" : parts.joined(separator: " · ")
    }

    private func edgeFlushShape(innerRadius: CGFloat) -> UnevenRoundedRectangle {
        if isLeftEdge {
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: innerRadius,
                topTrailingRadius: innerRadius,
                style: .continuous
            )
        } else {
            UnevenRoundedRectangle(
                topLeadingRadius: innerRadius,
                bottomLeadingRadius: innerRadius,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
                style: .continuous
            )
        }
    }
}

private struct EdgeSurfaceStyle<S: InsettableShape>: ViewModifier {
    let shape: S
    let prominentBorder: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            content
                .glassEffect(.regular, in: shape)
        } else {
            fallbackSurface(content)
        }
        #else
        fallbackSurface(content)
        #endif
    }

    private func fallbackSurface(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    prominentBorder ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.18),
                    lineWidth: 0.75
                )
            }
    }
}
