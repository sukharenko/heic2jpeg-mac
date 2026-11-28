import AppKit
import SwiftUI

/// Floating borderless non-activating panel anchored to the chosen screen edge.
/// - Idle: strictly 10pt wide so it never blocks normal clicks on neighboring windows.
/// - Dragging files onto/near the edge: expands smoothly into a dropzone card.
@MainActor
public final class DropzonePanelController: NSObject {
    private let settings: SettingsStore
    private let converter: HEICConverter
    private let viewModel: DropzoneViewModel

    private var panel: DropzonePanel?
    private var dropContainerView: DropTargetContainerView?

    private var isWindowExpanded = false
    private var isDragInsideTarget = false
    private var isConverting = false

    private var collapseFrameTask: Task<Void, Never>?
    private var feedbackDismissTask: Task<Void, Never>?
    private var screenObserver: NSObjectProtocol?

    private var dragGlobalMonitor: Any?
    private var mouseUpGlobalMonitor: Any?
    private var lastIdleDragPasteboardChangeCount: Int

    public init(settings: SettingsStore, converter: HEICConverter) {
        self.settings = settings
        self.converter = converter
        self.viewModel = DropzoneViewModel(position: settings.position)
        self.lastIdleDragPasteboardChangeCount = NSPasteboard(name: .drag).changeCount
        super.init()

        setupPanel()
        setupObservers()
        setupGlobalDragMonitors()
    }

    public func show() {
        updatePanelFrame(expanded: isWindowExpanded, animate: false)
        panel?.orderFrontRegardless()
    }

    public func updatePosition(_ position: DropzonePosition) {
        viewModel.position = position
        updatePanelFrame(expanded: isWindowExpanded, animate: false)
    }

    public func tearDown() {
        collapseFrameTask?.cancel()
        feedbackDismissTask?.cancel()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let dragGlobalMonitor {
            NSEvent.removeMonitor(dragGlobalMonitor)
        }
        if let mouseUpGlobalMonitor {
            NSEvent.removeMonitor(mouseUpGlobalMonitor)
        }
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: - Panel Setup

    private func setupPanel() {
        let screenFrame = primaryVisibleFrame()
        let initialFrame = DropzoneGeometry.collapsedFrame(for: settings.position, in: screenFrame)

        let panel = DropzonePanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        let container = DropTargetContainerView(frame: CGRect(origin: .zero, size: initialFrame.size))
        container.autoresizingMask = [.width, .height]
        container.onDragEntered = { [weak self] urls in
            self?.handleDragEntered(urls: urls)
        }
        container.onDragExited = { [weak self] in
            self?.handleDragExited()
        }
        container.onPerformDrop = { [weak self] urls in
            self?.handleDrop(urls: urls) ?? false
        }

        let hostingView = NSHostingView(rootView: DropzoneView(viewModel: viewModel))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        container.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: container.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        panel.contentView = container
        self.panel = panel
        self.dropContainerView = container
    }

    private func setupObservers() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updatePanelFrame(expanded: self.isWindowExpanded, animate: false)
            }
        }
    }

    /// Lightweight global drag proximity detector (does not require Accessibility permissions).
    /// Expands the 10pt edge strip slightly before the pointer hits the edge when dragging files from Finder.
    private func setupGlobalDragMonitors() {
        dragGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleGlobalLeftMouseDragged()
            }
        }

        mouseUpGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleGlobalLeftMouseUp()
            }
        }
    }

    // MARK: - Drag Lifecycle

    private func handleGlobalLeftMouseDragged() {
        guard !isConverting else { return }

        let dragPB = NSPasteboard(name: .drag)
        guard dragPB.changeCount != lastIdleDragPasteboardChangeCount else {
            return
        }
        guard dragPB.types?.contains(.fileURL) == true else {
            return
        }

        let mouseLocation = NSEvent.mouseLocation
        let visibleFrame = primaryVisibleFrame()
        let triggerFrame = DropzoneGeometry.proximityTriggerFrame(
            for: settings.position,
            in: visibleFrame
        )

        if triggerFrame.contains(mouseLocation) {
            if !isWindowExpanded {
                let urls = Self.extractFileURLs(from: dragPB)
                expandForDrag(urls: urls)
            }
        } else if isWindowExpanded && !isDragInsideTarget {
            let expandedFrame = DropzoneGeometry.expandedFrame(
                for: settings.position,
                in: visibleFrame
            ).insetBy(dx: -16, dy: -16)

            if !expandedFrame.contains(mouseLocation) {
                collapseToIdle()
            }
        }
    }

    private func handleGlobalLeftMouseUp() {
        lastIdleDragPasteboardChangeCount = NSPasteboard(name: .drag).changeCount
        guard !isConverting else { return }
        if !isDragInsideTarget, case .dragHover = viewModel.phase {
            collapseToIdle()
        }
    }

    private func handleDragEntered(urls: [URL]) {
        isDragInsideTarget = true
        feedbackDismissTask?.cancel()
        collapseFrameTask?.cancel()
        guard !isConverting else { return }
        expandForDrag(urls: urls)
    }

    private func handleDragExited() {
        isDragInsideTarget = false
        guard !isConverting else { return }
        if case .dragHover = viewModel.phase {
            collapseToIdle()
        }
    }

    private func handleDrop(urls: [URL]) -> Bool {
        isDragInsideTarget = false
        lastIdleDragPasteboardChangeCount = NSPasteboard(name: .drag).changeCount

        guard !urls.isEmpty, !isConverting else { return false }

        feedbackDismissTask?.cancel()
        collapseFrameTask?.cancel()
        expandWindowBoundsIfNeeded()

        isConverting = true
        let initialCandidates = HEICConverter.collectCandidateFiles(from: urls)
        let heicCount = initialCandidates.filter { HEICConverter.isSupportedHEICFile($0) }.count

        if heicCount == 0 {
            isConverting = false
            viewModel.phase = .unsupportedOnly
            scheduleCollapseAfterFeedback(delaySeconds: 1.9)
            return true
        }

        viewModel.phase = .converting(completed: 0, total: heicCount)

        Task { [weak self] in
            guard let self else { return }
            let summary = await self.converter.convertBatch(urls: urls) { [weak self] completed, total in
                Task { @MainActor [weak self] in
                    guard let self, self.isConverting else { return }
                    self.viewModel.phase = .converting(completed: completed, total: total)
                }
            }
            self.finishConversion(summary: summary)
        }

        return true
    }

    private func finishConversion(summary: BatchConversionSummary) {
        isConverting = false

        if summary.accessCancelled {
            viewModel.phase = .accessCancelled
            scheduleCollapseAfterFeedback(delaySeconds: 2.0)
            return
        }

        if summary.convertedCount > 0 {
            viewModel.phase = .completed(
                converted: summary.convertedCount,
                skipped: summary.skippedNonHEICCount,
                failed: summary.failureCount
            )
            scheduleCollapseAfterFeedback(delaySeconds: summary.failureCount > 0 ? 2.5 : 1.7)
            return
        }

        if let firstFailure = summary.failures.first {
            viewModel.phase = .error(firstFailure.message)
            scheduleCollapseAfterFeedback(delaySeconds: 2.6)
            return
        }

        viewModel.phase = .unsupportedOnly
        scheduleCollapseAfterFeedback(delaySeconds: 1.9)
    }

    // MARK: - Expand / Collapse Geometry

    private func expandForDrag(urls: [URL]) {
        feedbackDismissTask?.cancel()
        collapseFrameTask?.cancel()
        expandWindowBoundsIfNeeded()

        let hasSupported: Bool
        if urls.isEmpty {
            // Some Finder drags expose file promises/types before reading full URLs; assume supported until drop.
            hasSupported = true
        } else {
            hasSupported = urls.contains { url in
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    return true
                }
                return HEICConverter.isSupportedHEICFile(url)
            }
        }

        viewModel.phase = .dragHover(fileCount: max(1, urls.count), hasSupportedFiles: hasSupported)
    }

    private func expandWindowBoundsIfNeeded() {
        if !isWindowExpanded {
            isWindowExpanded = true
            updatePanelFrame(expanded: true, animate: false)
        }
        panel?.orderFrontRegardless()
    }

    private func collapseToIdle() {
        collapseFrameTask?.cancel()
        viewModel.phase = .idle

        collapseFrameTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            guard self.viewModel.phase == .idle else { return }
            self.isWindowExpanded = false
            self.updatePanelFrame(expanded: false, animate: false)
        }
    }

    private func scheduleCollapseAfterFeedback(delaySeconds: Double) {
        feedbackDismissTask?.cancel()
        feedbackDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delaySeconds * 1000)))
            guard let self, !Task.isCancelled else { return }
            guard !self.isDragInsideTarget, !self.isConverting else { return }
            self.collapseToIdle()
        }
    }

    private func updatePanelFrame(expanded: Bool, animate: Bool) {
        guard let panel else { return }
        let visibleFrame = primaryVisibleFrame()
        let frame = expanded
            ? DropzoneGeometry.expandedFrame(for: settings.position, in: visibleFrame)
            : DropzoneGeometry.collapsedFrame(for: settings.position, in: visibleFrame)
        panel.setFrame(frame, display: true, animate: animate)
    }

    private func primaryVisibleFrame() -> CGRect {
        (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    static func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        return pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }
}

// MARK: - Custom Non-Activating Panel & Drag Target NSView

private final class DropzonePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class DropTargetContainerView: NSView {
    var onDragEntered: (([URL]) -> Void)?
    var onDragExited: (() -> Void)?
    var onPerformDrop: (([URL]) -> Bool)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let urls = DropzonePanelController.extractFileURLs(from: sender.draggingPasteboard)
        onDragEntered?(urls)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onDragExited?()
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = DropzonePanelController.extractFileURLs(from: sender.draggingPasteboard)
        return onPerformDrop?(urls) ?? false
    }
}
