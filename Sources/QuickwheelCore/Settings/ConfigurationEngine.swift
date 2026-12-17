import Foundation

/// The result of checking a configuration document against the current
/// settings, before anything is applied.
struct ConfigurationEvaluation {
    var document: QuickwheelConfigurationDocument?
    /// The configuration the document produces; `nil` when it has errors.
    var settings: QuickwheelSettings?
    var changes: [ConfigurationChange] = []
    var issues: [ConfigurationIssue] = []

    var errors: [ConfigurationIssue] { issues.filter { $0.severity == .error } }
    var warnings: [ConfigurationIssue] { issues.filter { $0.severity == .warning } }
}

enum ConfigurationEngine {
    static func evaluate(_ data: Data, current: QuickwheelSettings) -> ConfigurationEvaluation {
        var evaluation = ConfigurationEvaluation(issues: ConfigurationValidator.structuralIssues(in: data))
        guard evaluation.errors.isEmpty else { return evaluation }

        let document: QuickwheelConfigurationDocument
        do {
            document = try QuickwheelConfigurationCodec.decodeDocument(from: data)
        } catch let error as ConfigurationDecodingError {
            evaluation.issues.append(.error(error.path, error.message))
            return evaluation
        } catch {
            evaluation.issues.append(.error("", error.localizedDescription))
            return evaluation
        }

        let resolved = document.resolvedSettings(currentSettings: current)
        evaluation.document = document
        evaluation.changes = ConfigurationChange.differences(from: current, to: resolved)
        evaluation.issues += ConfigurationValidator.semanticIssues(for: evaluation.changes, in: resolved)
        if evaluation.errors.isEmpty {
            evaluation.settings = resolved
        }
        return evaluation
    }
}
