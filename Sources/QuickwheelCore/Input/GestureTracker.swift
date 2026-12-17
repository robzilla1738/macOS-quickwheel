import CoreGraphics
import Foundation

/// Per-gesture pointer state: the sticky selection plus enough history to
/// resolve very fast flicks whose drag events never reached the dead zone.
struct GestureTracker {
    /// A release this soon after mouse-down counts as a flick: if the pointer
    /// already sprang back inside the dead zone, the furthest excursion wins.
    static let flickWindow: TimeInterval = 0.3

    let center: CGPoint
    let resolver: DirectionResolver
    let startTime: TimeInterval
    private(set) var direction: WheelDirection?
    private(set) var dragVector = CGVector(dx: 0, dy: 0)
    private var peakVector = CGVector(dx: 0, dy: 0)

    init(center: CGPoint, deadZoneRadius: CGFloat, startTime: TimeInterval) {
        self.center = center
        resolver = DirectionResolver(deadZoneRadius: deadZoneRadius)
        self.startTime = startTime
    }

    /// Records a pointer sample. Returns true when the selected direction changed.
    @discardableResult
    mutating func update(to point: CGPoint) -> Bool {
        dragVector = vector(to: point)
        if hypot(dragVector.dx, dragVector.dy) > hypot(peakVector.dx, peakVector.dy) {
            peakVector = dragVector
        }

        let resolved = resolver.direction(for: dragVector, previous: direction)
        guard resolved != direction else { return false }
        direction = resolved
        return true
    }

    /// The direction to fire for a release at `point`, or nil to cancel.
    func releaseDirection(at point: CGPoint, time: TimeInterval) -> WheelDirection? {
        if let resolved = resolver.direction(for: vector(to: point), previous: direction) {
            return resolved
        }

        guard time - startTime <= Self.flickWindow else { return nil }
        return resolver.direction(for: peakVector)
    }

    private func vector(to point: CGPoint) -> CGVector {
        CGVector(dx: point.x - center.x, dy: point.y - center.y)
    }
}
