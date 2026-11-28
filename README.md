# HEIC2JPEG

A minimal macOS menu bar utility with one job: drag HEIC / HEIF photos from Finder to a subtle screen-edge dropzone and save them as `.jpg` files in the same folder.

## Download

- **[Download HEIC2JPEG.dmg (Latest)](https://github.com/sukharenko/heic2jpeg-mac/releases/latest/download/HEIC2JPEG.dmg)** — open and drag **HEIC2JPEG** into **Applications**
- **[Download HEIC2JPEG.pkg (Latest)](https://github.com/sukharenko/heic2jpeg-mac/releases/latest/download/HEIC2JPEG.pkg)** — standard macOS installer into `/Applications`
- Browse all versions on the [Releases page](https://github.com/sukharenko/heic2jpeg-mac/releases)

> **Note for unsigned open-source builds:** Because public GitHub releases are built without a paid Apple Developer certificate, macOS Gatekeeper may ask for confirmation on first launch. Open the app via **Right-click → Open** (or **System Settings → Privacy & Security → Open Anyway**), or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/HEIC2JPEG.app
> ```

## Features

- **Menu bar only** — lives cleanly in the top menu bar (`Settings…`, `About`, `Quit`) with no Dock icon.
- **Unobtrusive 10px edge handle** — peeks out just 10pt from your chosen screen edge when idle and expands smoothly when you drag files toward or onto it.
- **6 screen positions** — pick **Left** or **Right** edge and **Top**, **Middle**, or **Bottom** in Settings, with an interactive live preview.
- **Launch at Login** — native macOS autostart toggle via `SMAppService` (macOS System Settings → Login Items).
- **Batch conversion** — drop one file, many files, or a folder of photos. Converted `.jpg` files are placed right next to the originals (with collision-safe naming if a `.jpg` already exists).
- **Native ImageIO engine** — fast, zero third-party dependencies, preserves EXIF, orientation, and color profiles.
- **Mac App Store ready** — runs inside macOS App Sandbox using security-scoped folder bookmarks (asks once per root folder, never requires Accessibility permissions).

## Installing Permanently on Your Mac

1. Build and install directly into `/Applications`:
   ```bash
   ./scripts/package.sh --install
   ```
   Or open the generated `dist/HEIC2JPEG.dmg` and drag **HEIC2JPEG** into **Applications** (or run `dist/HEIC2JPEG.pkg`).
2. Launch **HEIC2JPEG** from `/Applications`.
3. Click the menu bar icon → **Settings…** and enable **Launch at Login**.

## Packaging DMG & PKG Releases

Run the local packaging script (no third-party tools or signing secrets required):

```bash
./scripts/package.sh
```

This creates:
- `dist/HEIC2JPEG.dmg` — drag-and-drop disk image with an `Applications` shortcut
- `dist/HEIC2JPEG.pkg` — standard macOS installer package targeting `/Applications`
- `dist/checksums.txt` — SHA-256 checksums

For GitHub repositories, attach these files to **GitHub Releases** instead of committing binaries into git history. A GitHub Actions workflow is already included at `.github/workflows/release.yml` — pushing a version tag automatically runs tests, builds the `.dmg` and `.pkg`, and publishes them to Releases:

```bash
git tag v1.0.0
git push origin v1.0.0
```

## Building Locally

Requirements: macOS 14.0+ and Xcode 16+.

1. Open `HEIC2JPEG.xcodeproj` in Xcode and press **Run (`⌘R`)**, or build from the terminal:
   ```bash
   xcodebuild -project HEIC2JPEG.xcodeproj -scheme HEIC2JPEG -configuration Debug build
   ```
2. Run unit tests:
   ```bash
   xcodebuild -project HEIC2JPEG.xcodeproj -scheme HEIC2JPEG test
   ```

If you modify `project.yml`, regenerate the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen):
```bash
xcodegen generate
```

## Signing & Mac App Store Distribution

No Apple Developer Team IDs, certificates, provisioning profiles, or API keys are committed to this repository.

To configure your own signing identity locally (for notarization or Mac App Store submission):

1. Copy the template config:
   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```
2. Fill in your `DEVELOPMENT_TEAM` and `APP_BUNDLE_IDENTIFIER` inside `Config/Local.xcconfig` (this file is listed in `.gitignore`).

## License

MIT — see [LICENSE](LICENSE).
