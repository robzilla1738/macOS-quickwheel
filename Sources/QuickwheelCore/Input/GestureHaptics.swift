import AppKit

/// Force Touch trackpad feedback for the wheel. Each call is a single cheap
/// request; callers only invoke it when state actually changes.
enum GestureHaptics {
    static func selectionChanged() {
        perform(.alignment)
    }

    static func layerChanged() {
        perform(.levelChange)
    }

    static func fired() {
        perform(.generic)
    }

    private static func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
