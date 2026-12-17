import CoreGraphics
import Foundation

/// Maps a pointer offset to a wheel direction.
///
/// Selection is sticky: once a direction is chosen it survives until the
/// pointer crosses the 45° boundary by `angularHysteresis`, and until it falls
/// `radialHysteresis` inside the dead zone. That keeps diagonal drags and
/// pointers resting on the dead-zone edge from flickering between states.
struct DirectionResolver {
    static let angularHysteresis: CGFloat = 9 * .pi / 180
    static let radialHysteresis: CGFloat = 6

    let deadZoneRadius: CGFloat

    func direction(from center: CGPoint, to pointer: CGPoint, previous: WheelDirection? = nil) -> WheelDirection? {
        direction(for: CGVector(dx: pointer.x - center.x, dy: pointer.y - center.y), previous: previous)
    }

    /// `vector` uses AppKit orientation: positive `dy` points up.
    func direction(for vector: CGVector, previous: WheelDirection? = nil) -> WheelDirection? {
        let distance = hypot(vector.dx, vector.dy)
        let threshold = previous == nil ? deadZoneRadius : max(deadZoneRadius - Self.radialHysteresis, 0)

        guard distance >= threshold, distance > 0 else {
            return nil
        }

        if let previous, Self.angle(between: vector, and: previous) < .pi / 4 + Self.angularHysteresis {
            return previous
        }

        if abs(vector.dx) > abs(vector.dy) {
            return vector.dx < 0 ? .left : .right
        }

        return vector.dy < 0 ? .down : .up
    }

    private static func angle(between vector: CGVector, and direction: WheelDirection) -> CGFloat {
        let unit = direction.unitVector
        let cosine = (vector.dx * unit.dx + vector.dy * unit.dy) / hypot(vector.dx, vector.dy)
        return acos(min(max(cosine, -1), 1))
    }
}

extension WheelDirection {
    /// Unit vector in AppKit orientation (positive `dy` is up).
    var unitVector: CGVector {
        switch self {
        case .up: CGVector(dx: 0, dy: 1)
        case .down: CGVector(dx: 0, dy: -1)
        case .left: CGVector(dx: -1, dy: 0)
        case .right: CGVector(dx: 1, dy: 0)
        }
    }

    var isHorizontal: Bool {
        self == .left || self == .right
    }
}
