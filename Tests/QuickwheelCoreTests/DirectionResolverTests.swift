import XCTest
@testable import QuickwheelCore

final class DirectionResolverTests: XCTestCase {
    func testReturnsNilInsideDeadZone() {
        let resolver = DirectionResolver(deadZoneRadius: 36)

        XCTAssertNil(resolver.direction(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 120, y: 100)))
    }

    func testResolvesCardinalDirections() {
        let resolver = DirectionResolver(deadZoneRadius: 36)
        let center = CGPoint(x: 100, y: 100)

        XCTAssertEqual(resolver.direction(from: center, to: CGPoint(x: 100, y: 160)), .up)
        XCTAssertEqual(resolver.direction(from: center, to: CGPoint(x: 100, y: 40)), .down)
        XCTAssertEqual(resolver.direction(from: center, to: CGPoint(x: 40, y: 100)), .left)
        XCTAssertEqual(resolver.direction(from: center, to: CGPoint(x: 160, y: 100)), .right)
    }

    func testDominantAxisWins() {
        let resolver = DirectionResolver(deadZoneRadius: 10)
        let center = CGPoint(x: 0, y: 0)

        XCTAssertEqual(resolver.direction(from: center, to: CGPoint(x: 40, y: 20)), .right)
        XCTAssertEqual(resolver.direction(from: center, to: CGPoint(x: 20, y: 40)), .up)
    }

    func testSelectionHoldsPastDiagonalUntilHysteresisIsExceeded() {
        let resolver = DirectionResolver(deadZoneRadius: 20)
        let center = CGPoint(x: 0, y: 0)

        // 50° from the right axis is past the 45° boundary but within hysteresis.
        let justPastDiagonal = point(atDegrees: 50, radius: 60)
        XCTAssertEqual(resolver.direction(from: center, to: justPastDiagonal), .up)
        XCTAssertEqual(resolver.direction(from: center, to: justPastDiagonal, previous: .right), .right)

        // 56° clears the 9° hysteresis band, so selection moves on.
        XCTAssertEqual(resolver.direction(from: center, to: point(atDegrees: 56, radius: 60), previous: .right), .up)
    }

    func testOppositeDirectionSwitchesImmediately() {
        let resolver = DirectionResolver(deadZoneRadius: 20)

        XCTAssertEqual(resolver.direction(for: CGVector(dx: -60, dy: 0), previous: .right), .left)
        XCTAssertEqual(resolver.direction(for: CGVector(dx: 0, dy: -60), previous: .up), .down)
    }

    func testDeadZoneExitUsesRadialHysteresis() {
        let resolver = DirectionResolver(deadZoneRadius: 36)
        let insideEdge = CGVector(dx: 36 - DirectionResolver.radialHysteresis / 2, dy: 0)
        let wellInside = CGVector(dx: 36 - DirectionResolver.radialHysteresis - 1, dy: 0)

        XCTAssertNil(resolver.direction(for: insideEdge))
        XCTAssertEqual(resolver.direction(for: insideEdge, previous: .right), .right)
        XCTAssertNil(resolver.direction(for: wellInside, previous: .right))
    }

    func testFastFlickResolvesFromReleaseWithoutAnyDragSamples() {
        let tracker = GestureTracker(center: .zero, deadZoneRadius: 36, startTime: 10)

        XCTAssertEqual(tracker.releaseDirection(at: CGPoint(x: 0, y: 80), time: 10.05), .up)
    }

    func testQuickFlickThatSpringsBackStillFires() {
        var tracker = GestureTracker(center: .zero, deadZoneRadius: 36, startTime: 10)
        tracker.update(to: CGPoint(x: 24, y: 2))
        tracker.update(to: CGPoint(x: 70, y: 6))
        tracker.update(to: CGPoint(x: 12, y: 1))

        XCTAssertEqual(tracker.releaseDirection(at: CGPoint(x: 8, y: 0), time: 10.2), .right)
    }

    func testSlowReturnToCenterCancels() {
        var tracker = GestureTracker(center: .zero, deadZoneRadius: 36, startTime: 10)
        tracker.update(to: CGPoint(x: 70, y: 6))
        tracker.update(to: CGPoint(x: 4, y: 0))

        XCTAssertNil(tracker.releaseDirection(at: CGPoint(x: 4, y: 0), time: 11))
    }

    func testQuickReleaseThatNeverLeftDeadZoneCancels() {
        var tracker = GestureTracker(center: .zero, deadZoneRadius: 36, startTime: 10)
        tracker.update(to: CGPoint(x: 10, y: 10))

        XCTAssertNil(tracker.releaseDirection(at: CGPoint(x: 6, y: 4), time: 10.1))
    }

    func testTrackerReportsOnlyRealSelectionChanges() {
        var tracker = GestureTracker(center: .zero, deadZoneRadius: 20, startTime: 0)

        XCTAssertFalse(tracker.update(to: CGPoint(x: 10, y: 0)))
        XCTAssertTrue(tracker.update(to: CGPoint(x: 40, y: 0)))
        XCTAssertFalse(tracker.update(to: CGPoint(x: 60, y: 4)))
        XCTAssertEqual(tracker.direction, .right)
        XCTAssertEqual(tracker.dragVector, CGVector(dx: 60, dy: 4))
        XCTAssertTrue(tracker.update(to: CGPoint(x: 0, y: -60)))
        XCTAssertEqual(tracker.direction, .down)
    }

    func testConvertsQuartzMouseLocationToAppKitCoordinates() {
        let convertedPoint = MouseCoordinateConverter.appKitPoint(
            fromQuartzPoint: CGPoint(x: 88.95703125, y: 425.06640625),
            screenFrames: [CGRect(x: 0, y: 0, width: 1728, height: 1117)]
        )

        XCTAssertEqual(convertedPoint.x, 88.95703125, accuracy: 0.001)
        XCTAssertEqual(convertedPoint.y, 691.93359375, accuracy: 0.001)
    }

    func testConversionFlipsAgainstPrimaryScreenNotDesktopUnion() {
        // A taller secondary display extending above the primary must not
        // shift the converted point (regression: overlay opened above clicks).
        let primaryFrame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let tallerSecondaryFrame = CGRect(x: 1728, y: -100, width: 3440, height: 1440)

        let convertedPoint = MouseCoordinateConverter.appKitPoint(
            fromQuartzPoint: CGPoint(x: 400, y: 500),
            screenFrames: [primaryFrame, tallerSecondaryFrame]
        )

        XCTAssertEqual(convertedPoint.y, 1117 - 500, accuracy: 0.001)

        // Same result regardless of screen ordering.
        let reorderedPoint = MouseCoordinateConverter.appKitPoint(
            fromQuartzPoint: CGPoint(x: 400, y: 500),
            screenFrames: [tallerSecondaryFrame, primaryFrame]
        )

        XCTAssertEqual(reorderedPoint.y, 1117 - 500, accuracy: 0.001)
    }

    private func point(atDegrees degrees: CGFloat, radius: CGFloat) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: cos(radians) * radius, y: sin(radians) * radius)
    }
}
