import AppKit
import Foundation

/// Represents an active security-scoped (or direct) write permission to a directory.
public final class DirectoryAccessToken: @unchecked Sendable {
    private let releaseHandler: () -> Void
    private var isReleased = false
    private let lock = NSLock()

    public let directoryURL: URL

    public init(directoryURL: URL, onRelease: @escaping () -> Void = {}) {
        self.directoryURL = directoryURL
        self.releaseHandler = onRelease
    }

    public func release() {
        lock.lock()
        defer { lock.unlock() }
        guard !isReleased else { return }
        isReleased = true
        releaseHandler()
    }

    deinit {
        release()
    }
}

public protocol DirectoryAccessProviding: Sendable {
    /// Ensures the process has write permission to create sibling `.jpg` files in `directoryURL`.
    /// Returns a token that must be kept alive while writing, or `nil` if the user declined access.
    func acquireWriteAccess(for directoryURL: URL) async -> DirectoryAccessToken?
}

/// Direct-write provider used in tests or non-sandboxed contexts.
public struct DirectDirectoryAccessProvider: DirectoryAccessProviding {
    public init() {}

    public func acquireWriteAccess(for directoryURL: URL) async -> DirectoryAccessToken? {
        DirectoryAccessToken(directoryURL: directoryURL)
    }
}

/// Manages App Sandbox security-scoped bookmarks so the app can write converted `.jpg` files
/// into the source folder with at most a one-time user confirmation per root folder.
@MainActor
public final class FolderBookmarkStore: DirectoryAccessProviding {
    private let defaults: UserDefaults
    private let storageKey = "HEIC2JPEG.SecurityScopedFolderBookmarks.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func acquireWriteAccess(for directoryURL: URL) async -> DirectoryAccessToken? {
        let canonicalTarget = directoryURL.standardizedFileURL.resolvingSymlinksInPath()

        // 1. Reuse an existing security-scoped bookmark covering this folder or any ancestor.
        if let token = resolveExistingBookmark(covering: canonicalTarget) {
            return token
        }

        // 2. Test whether direct write access is already permitted (non-sandboxed builds,
        //    temporary directories, or container paths).
        if Self.canWriteDirectly(to: canonicalTarget) {
            return DirectoryAccessToken(directoryURL: canonicalTarget)
        }

        // 3. Inside App Sandbox, request one-time folder write access via NSOpenPanel.
        return requestUserFolderAccess(for: canonicalTarget)
    }

    public func clearAllBookmarks() {
        defaults.removeObject(forKey: storageKey)
    }

    // MARK: - Bookmark persistence

    private func loadBookmarks() -> [String: Data] {
        defaults.dictionary(forKey: storageKey) as? [String: Data] ?? [:]
    }

    private func saveBookmark(data: Data, for directoryURL: URL) {
        var bookmarks = loadBookmarks()
        bookmarks[directoryURL.standardizedFileURL.path] = data
        defaults.set(bookmarks, forKey: storageKey)
    }

    private func resolveExistingBookmark(covering targetURL: URL) -> DirectoryAccessToken? {
        let bookmarks = loadBookmarks()
        guard !bookmarks.isEmpty else { return nil }

        // Prefer the most specific (deepest path) matching ancestor bookmark.
        let targetPath = targetURL.path
        let candidates = bookmarks.keys
            .filter { Self.path($0, containsOrEquals: targetPath) }
            .sorted { $0.count > $1.count }

        for key in candidates {
            guard let data = bookmarks[key] else { continue }
            var isStale = false
            guard let resolvedURL = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else {
                continue
            }

            guard resolvedURL.startAccessingSecurityScopedResource() else {
                continue
            }

            if isStale,
               let refreshed = try? resolvedURL.bookmarkData(
                   options: [.withSecurityScope],
                   includingResourceValuesForKeys: nil,
                   relativeTo: nil
               ) {
                saveBookmark(data: refreshed, for: resolvedURL)
            }

            if Self.canWriteDirectly(to: targetURL) {
                return DirectoryAccessToken(directoryURL: targetURL) {
                    resolvedURL.stopAccessingSecurityScopedResource()
                }
            } else {
                resolvedURL.stopAccessingSecurityScopedResource()
            }
        }

        return nil
    }

    private func requestUserFolderAccess(for targetURL: URL) -> DirectoryAccessToken? {
        let panel = NSOpenPanel()
        panel.title = "Folder Write Permission"
        panel.message = "Allow HEIC2JPEG to save converted JPG files in “\(targetURL.lastPathComponent)”?\nYou will only be asked once for this folder (or choose a parent folder to cover subfolders)."
        panel.prompt = "Allow Saving Here"
        panel.directoryURL = targetURL
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        guard response == .OK, let grantedURL = panel.url else {
            return nil
        }

        let canonicalGranted = grantedURL.standardizedFileURL.resolvingSymlinksInPath()
        guard Self.path(canonicalGranted.path, containsOrEquals: targetURL.path) else {
            // User selected an unrelated folder that doesn't cover the source directory.
            return nil
        }

        if let bookmarkData = try? canonicalGranted.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            saveBookmark(data: bookmarkData, for: canonicalGranted)
        }

        let started = canonicalGranted.startAccessingSecurityScopedResource()
        return DirectoryAccessToken(directoryURL: targetURL) {
            if started {
                canonicalGranted.stopAccessingSecurityScopedResource()
            }
        }
    }

    // MARK: - Helpers

    private static func path(_ ancestor: String, containsOrEquals target: String) -> Bool {
        if ancestor == target { return true }
        let normalizedAncestor = ancestor.hasSuffix("/") ? ancestor : ancestor + "/"
        return target.hasPrefix(normalizedAncestor)
    }

    /// Authoritative probe for actual sandbox write permission inside `directoryURL`.
    private static func canWriteDirectly(to directoryURL: URL) -> Bool {
        let probeURL = directoryURL.appendingPathComponent(".heic2jpeg-probe-\(UUID().uuidString)")
        let fd = open(probeURL.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else { return false }
        close(fd)
        unlink(probeURL.path)
        return true
    }
}
