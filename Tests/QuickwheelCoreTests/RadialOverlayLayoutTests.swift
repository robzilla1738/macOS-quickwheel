import XCTest
@testable import QuickwheelCore

final class RadialOverlayLayoutTests: XCTestCase {
    private let supportedSizes: [CGFloat] = [144, 184, 222, 260]

    func testOverlayCanvasLeavesEdgeMarginAtSupportedSizes() {
        for wheelSize in supportedSizes {
            let layout = RadialOverlayLayout(wheelSize: wheelSize)
            for labelsVisible in [false, true] {
                XCTAssertGreaterThanOrEqual(
                    layout.edgeMargin(labelsVisible: labelsVisible),
                    RadialOverlayLayout.minimumSafeMargin,
                    "Wheel size \(wheelSize), labels \(labelsVisible): content would clip."
                )
            }
        }
    }

    func testOverlayCanvasIsLargerThanConfiguredWheelSize() {
        for wheelSize in supportedSizes {
            XCTAssertGreaterThan(RadialOverlayLayout(wheelSize: wheelSize).canvasSize, wheelSize)
        }
    }

    func testPuckAtFullTravelNeverOverlapsSelectedSlot() {
        for wheelSize in supportedSizes {
            let layout = RadialOverlayLayout(wheelSize: wheelSize)
            let puckEdge = layout.travelRadius + layout.puckDiameter / 2
            let selectedSlotEdge = layout.slotOffset - layout.slotDiameter * RadialOverlayLayout.selectedScale / 2

            XCTAssertGreaterThan(layout.travelRadius, 10, "Wheel size \(wheelSize) needs visible puck travel.")
            XCTAssertLessThanOrEqual(puckEdge + RadialOverlayLayout.puckGap, selectedSlotEdge + 0.001)
        }
    }

    func testLabelsAndLayerIndicatorClearPulsedSlots() {
        for wheelSize in supportedSizes {
            let layout = RadialOverlayLayout(wheelSize: wheelSize)
            let pulsedHalf = layout.slotDiameter * RadialOverlayLayout.firedScale / 2

            XCTAssertGreaterThan(layout.labelInset, pulsedHalf)
            for direction in WheelDirection.allCases {
                let offset = layout.labelOffset(for: direction)
                let nearEdge = direction.isHorizontal
                    ? abs(offset.width) - RadialOverlayLayout.labelMaxWidth / 2
                    : abs(offset.height) - RadialOverlayLayout.labelHeight / 2
                XCTAssertEqual(nearEdge, layout.labelInset, accuracy: 0.001, "\(direction) label must sit outward.")
            }

            for labelsVisible in [false, true] {
                let indicatorTop = layout.layerIndicatorOffset(labelsVisible: labelsVisible)
                    - RadialOverlayLayout.layerIndicatorHeight / 2
                let occupiedBelowDownSlot = layout.slotOffset
                    + (labelsVisible ? layout.labelInset + RadialOverlayLayout.labelHeight : pulsedHalf)
                XCTAssertGreaterThan(indicatorTop, occupiedBelowDownSlot)
            }
        }
    }

    func testPuckDisplacementTracksThenRubberBands() {
        let travel: CGFloat = 20
        let deadZone: CGFloat = 36
        func length(_ drag: CGFloat) -> CGFloat {
            let vector = RadialOverlayLayout.puckDisplacement(
                for: CGVector(dx: drag, dy: 0),
                deadZoneRadius: deadZone,
                travelRadius: travel
            )
            return hypot(vector.dx, vector.dy)
        }

        XCTAssertEqual(length(0), 0)
        XCTAssertEqual(length(deadZone), travel * 0.8, accuracy: 0.001)
        XCTAssertLessThan(length(deadZone * 2), travel)
        XCTAssertGreaterThan(length(deadZone * 3), travel * 0.99)
        XCTAssertLessThanOrEqual(length(10_000), travel)

        var previous: CGFloat = 0
        for drag in stride(from: CGFloat(1), through: deadZone * 2, by: 1) {
            let current = length(drag)
            XCTAssertGreaterThan(current, previous, "Displacement must grow monotonically.")
            previous = current
        }
    }

    func testPuckDisplacementKeepsDragDirection() {
        let vector = RadialOverlayLayout.puckDisplacement(
            for: CGVector(dx: -30, dy: 40),
            deadZoneRadius: 36,
            travelRadius: 20
        )

        XCTAssertEqual(vector.dx / vector.dy, -30 / 40, accuracy: 0.0001)
        XCTAssertLessThan(vector.dx, 0)
        XCTAssertGreaterThan(vector.dy, 0)
    }
}
