import Foundation
import Observation

@MainActor
@Observable
public final class SettingsStore {
    private enum Keys {
        static let edge = "HEIC2JPEG.DropzoneEdge"
        static let vertical = "HEIC2JPEG.DropzoneVertical"
    }

    private let defaults: UserDefaults

    public var edge: ScreenEdge {
        didSet {
            defaults.set(edge.rawValue, forKey: Keys.edge)
            onPositionChanged?(position)
        }
    }

    public var vertical: VerticalPosition {
        didSet {
            defaults.set(vertical.rawValue, forKey: Keys.vertical)
            onPositionChanged?(position)
        }
    }

    public var position: DropzonePosition {
        get { DropzonePosition(edge: edge, vertical: vertical) }
        set {
            edge = newValue.edge
            vertical = newValue.vertical
        }
    }

    public var onPositionChanged: ((DropzonePosition) -> Void)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedEdge = defaults.string(forKey: Keys.edge).flatMap(ScreenEdge.init(rawValue:))
        let savedVertical = defaults.string(forKey: Keys.vertical).flatMap(VerticalPosition.init(rawValue:))
        self.edge = savedEdge ?? .right
        self.vertical = savedVertical ?? .middle
    }
}
