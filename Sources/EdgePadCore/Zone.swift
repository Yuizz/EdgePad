/// A configurable region of the trackpad.
public enum Zone: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight

    public var isCorner: Bool {
        switch self {
        case .left, .right, .top, .bottom: false
        default: true
        }
    }

    /// Corners are too small to slide on.
    public var gestures: [Gesture] {
        isCorner ? [.tap, .doubleTap, .longPress] : [.slide, .tap, .doubleTap, .longPress]
    }

    var isVertical: Bool { self == .left || self == .right }
}

public enum Gesture: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case slide, tap, doubleTap, longPress
}

/// Position in millimeters, origin at the bottom-left corner of the trackpad.
public struct Point: Equatable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct Surface: Equatable, Sendable {
    public var width, height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
}

public struct ZoneLayout: Equatable, Sendable {
    public var band: Double
    public var corner: Double

    public init(band: Double = 7, corner: Double = 13) {
        self.band = band
        self.corner = max(corner, band)
    }

    public func zone(at p: Point, in s: Surface) -> Zone? {
        let right = s.width - p.x, top = s.height - p.y
        if p.x <= corner && top <= corner { return .topLeft }
        if right <= corner && top <= corner { return .topRight }
        if p.x <= corner && p.y <= corner { return .bottomLeft }
        if right <= corner && p.y <= corner { return .bottomRight }
        if p.x <= band { return .left }
        if right <= band { return .right }
        if top <= band { return .top }
        if p.y <= band { return .bottom }
        return nil
    }
}
