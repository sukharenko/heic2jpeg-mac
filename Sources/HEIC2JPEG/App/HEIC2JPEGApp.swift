import SwiftUI

@main
struct HEIC2JPEGApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Menu bar & auxiliary windows are managed directly by AppDelegate.
        Settings {
            EmptyView()
        }
    }
}
