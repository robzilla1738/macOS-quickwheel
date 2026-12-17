import SwiftUI

/// Shared spacing, radius, and size tokens for the settings window.
enum Metrics {
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
    }

    enum Radius {
        /// Fields, buttons, recorder.
        static let control: CGFloat = 6
        /// Segments nested inside a control.
        static let segment: CGFloat = 5
        /// Keycaps and small chips.
        static let keycap: CGFloat = 4
        /// Wheel slot tiles.
        static let tile: CGFloat = 14
    }

    /// Height of a regular-size macOS control.
    static let controlHeight: CGFloat = 22
}

extension Color {
    static let hairline = Color(nsColor: .separatorColor)
    static let controlFill = Color(nsColor: .controlBackgroundColor)
    static let hoverFill = Color.primary.opacity(0.06)
    static let warning = Color(nsColor: .systemOrange)
}
