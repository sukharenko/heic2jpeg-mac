import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var settingsStore: SettingsStore?
    private var launchAtLoginModel: LaunchAtLoginModel?
    private var bookmarkStore: FolderBookmarkStore?
    private var dropzoneController: DropzonePanelController?

    private var settingsWindow: NSWindow?
    private var aboutWindow: NSWindow?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the app strictly as a menu bar utility (no Dock icon).
        NSApp.setActivationPolicy(.accessory)

        let settings = SettingsStore()
        let launchAtLogin = LaunchAtLoginModel()
        let bookmarks = FolderBookmarkStore()
        let converter = HEICConverter(jpegQuality: 0.9, accessProvider: bookmarks)
        let controller = DropzonePanelController(settings: settings, converter: converter)

        settings.onPositionChanged = { [weak controller] newPosition in
            controller?.updatePosition(newPosition)
        }

        self.settingsStore = settings
        self.launchAtLoginModel = launchAtLogin
        self.bookmarkStore = bookmarks
        self.dropzoneController = controller

        setupMenuBarItem()
        controller.show()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        dropzoneController?.tearDown()
    }

    // MARK: - Menu Bar Item

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "photo.on.rectangle.angled",
                accessibilityDescription: "HEIC2JPEG"
            )
            image?.isTemplate = true
            button.image = image
            button.toolTip = "HEIC2JPEG — Drop HEIC files onto the screen edge"
        }

        let menu = NSMenu()

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(
            title: "About HEIC2JPEG",
            action: #selector(openAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit HEIC2JPEG",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    // MARK: - Actions

    @objc private func openSettings() {
        guard let settingsStore, let launchAtLoginModel else { return }

        launchAtLoginModel.refresh()

        if let existing = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hostingController = NSHostingController(
            rootView: SettingsView(settings: settingsStore, launchAtLogin: launchAtLoginModel)
        )
        let window = NSWindow(contentViewController: hostingController)
        window.title = "HEIC2JPEG Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()

        self.settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func openAbout() {
        if let existing = aboutWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let hostingController = NSHostingController(rootView: AboutView())
        let window = NSWindow(contentViewController: hostingController)
        window.title = "About HEIC2JPEG"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()

        self.aboutWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
