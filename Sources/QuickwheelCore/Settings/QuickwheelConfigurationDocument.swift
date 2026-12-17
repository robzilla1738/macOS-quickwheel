import Foundation

enum QuickwheelConfigurationImportMode: String, Codable, CaseIterable {
    case replace
    case merge
}

/// One slot entry in a merge patch: a slot to write, or `null` to clear it.
enum SlotPatch: Equatable {
    case set(QuickwheelSlot)
    case clear
}

/// Changes for one layer. In merge mode only the given name and slots change;
/// in replace mode the patch describes the whole layer.
struct LayerPatch: Equatable {
    var name: String?
    var slots: [WheelDirection: SlotPatch] = [:]

    func apply(to layer: inout WheelLayer, replacing: Bool) {
        if replacing {
            let id = layer.id
            layer = WheelLayer()
            layer.id = id
        }

        if let name {
            layer.name = name
        }

        for (direction, patch) in slots {
            switch patch {
            case .set(let slot):
                layer.setSlot(slot, for: direction)
            case .clear:
                layer.setSlot(QuickwheelSlot(), for: direction)
            }
        }
    }
}

/// Global settings in a merge patch. Every field is optional so a patch only
/// changes what it names.
struct SettingsPatch: Equatable {
    var isEnabled: Bool?
    var triggerModifier: TriggerModifier?
    var menuBarSymbolName: String?
    var centerSymbolName: String?
    var deadZoneRadius: Double?
    var overlaySize: Double?
    var showOverlayLabels: Bool?

    func apply(to settings: inout QuickwheelSettings) {
        if let isEnabled { settings.isEnabled = isEnabled }
        if let triggerModifier { settings.triggerModifier = triggerModifier }
        if let menuBarSymbolName { settings.menuBarSymbolName = menuBarSymbolName }
        if let centerSymbolName { settings.centerSymbolName = centerSymbolName }
        if let deadZoneRadius { settings.deadZoneRadius = deadZoneRadius }
        if let overlaySize { settings.overlaySize = overlaySize }
        if let showOverlayLabels { settings.showOverlayLabels = showOverlayLabels }
    }
}

/// A Quickwheel configuration document as written by people, tools and agents.
///
/// - `mode: "replace"` with `settings` replaces the whole configuration.
/// - `mode: "merge"` (the default) changes only what the document names:
///   global keys in `settings`, slots in `slots` (Layer 1), and layers in
///   `layers` (an array by position, objects with a `layer` number, or an
///   object keyed `"1"`–`"9"`). A slot set to `null` is cleared.
struct QuickwheelConfigurationDocument: Equatable {
    static let currentSchemaVersion = 3

    var schemaVersion = currentSchemaVersion
    var name: String?
    var source: String?
    var mode = QuickwheelConfigurationImportMode.merge
    /// Full settings, used as the base in replace mode.
    var replacementSettings: QuickwheelSettings?
    /// Global settings changes, used in merge mode.
    var settingsPatch = SettingsPatch()
    /// Layer changes keyed by zero-based layer index.
    var layerPatches: [Int: LayerPatch] = [:]

    func resolvedSettings(currentSettings: QuickwheelSettings) -> QuickwheelSettings {
        var resolved: QuickwheelSettings
        switch mode {
        case .replace:
            resolved = replacementSettings ?? QuickwheelSettings(layers: [])
        case .merge:
            resolved = currentSettings
            settingsPatch.apply(to: &resolved)
        }

        resolved.clampEditableValues()
        for (index, patch) in layerPatches where resolved.layers.indices.contains(index) {
            patch.apply(to: &resolved.layers[index], replacing: mode == .replace)
        }
        resolved.clampEditableValues()
        return resolved
    }
}

extension QuickwheelConfigurationDocument: Decodable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, name, source, mode, settings, slots, layers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        name = try container.decodeIfPresent(String.self, forKey: .name)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        mode = try container.decodeIfPresent(QuickwheelConfigurationImportMode.self, forKey: .mode) ?? .merge

        if container.contains(.settings) {
            if mode == .replace {
                replacementSettings = try container.decode(QuickwheelSettings.self, forKey: .settings)
            } else {
                let settingsDecoder = try container.superDecoder(forKey: .settings)
                settingsPatch = try Self.decodeSettingsPatch(from: settingsDecoder)
                try mergeLayerPatches(Self.decodeEmbeddedLayers(from: settingsDecoder))
            }
        }

        if container.contains(.layers) {
            try mergeLayerPatches(Self.decodeLayers(from: container.superDecoder(forKey: .layers)))
        }

        if container.contains(.slots) {
            let slotsPatch = try Self.decodeLayerPatch(from: container.superDecoder(forKey: .slots))
            try mergeLayerPatches([0: slotsPatch])
        }
    }

    private mutating func mergeLayerPatches(_ patches: [Int: LayerPatch]) throws {
        for (index, patch) in patches {
            var merged = layerPatches[index] ?? LayerPatch()
            if let name = patch.name { merged.name = name }
            merged.slots.merge(patch.slots) { _, new in new }
            layerPatches[index] = merged
        }
    }

    private static func decodeSettingsPatch(from decoder: Decoder) throws -> SettingsPatch {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        func value<T: Decodable>(_ key: String) throws -> T? {
            try container.decodeIfPresent(T.self, forKey: DynamicCodingKey(key))
        }
        return SettingsPatch(
            isEnabled: try value("isEnabled"),
            triggerModifier: try value("triggerModifier"),
            menuBarSymbolName: try value("menuBarSymbolName"),
            centerSymbolName: try value("centerSymbolName"),
            deadZoneRadius: try value("deadZoneRadius"),
            overlaySize: try value("overlaySize"),
            showOverlayLabels: try value("showOverlayLabels")
        )
    }

    /// Layers nested in `settings` (and legacy flat up/down/left/right, which
    /// map to Layer 1).
    private static func decodeEmbeddedLayers(from decoder: Decoder) throws -> [Int: LayerPatch] {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        var patches: [Int: LayerPatch] = [:]
        if container.contains(DynamicCodingKey("layers")) {
            patches = try decodeLayers(from: container.superDecoder(forKey: DynamicCodingKey("layers")))
        }

        let legacy = try decodeSlots(from: container)
        if !legacy.isEmpty {
            var first = patches[0] ?? LayerPatch()
            first.slots.merge(legacy) { _, new in new }
            patches[0] = first
        }
        return patches
    }

    private static func decodeLayers(from decoder: Decoder) throws -> [Int: LayerPatch] {
        var patches: [Int: LayerPatch] = [:]

        if var array = try? decoder.unkeyedContainer() {
            var position = 0
            while !array.isAtEnd {
                let layerDecoder = try array.superDecoder()
                let keyed = try layerDecoder.container(keyedBy: DynamicCodingKey.self)
                let number = try keyed.decodeIfPresent(Int.self, forKey: DynamicCodingKey("layer")) ?? position + 1
                patches[try layerIndex(number, codingPath: layerDecoder.codingPath)] = try decodeLayerPatch(from: layerDecoder)
                position += 1
            }
            return patches
        }

        let keyed = try decoder.container(keyedBy: DynamicCodingKey.self)
        for key in keyed.allKeys {
            guard let number = Int(key.stringValue) else {
                throw DecodingError.dataCorruptedError(
                    forKey: key,
                    in: keyed,
                    debugDescription: "Layer keys must be numbers 1–\(QuickwheelSettings.layerCount)."
                )
            }
            let layerDecoder = try keyed.superDecoder(forKey: key)
            patches[try layerIndex(number, codingPath: layerDecoder.codingPath)] = try decodeLayerPatch(from: layerDecoder)
        }
        return patches
    }

    private static func layerIndex(_ number: Int, codingPath: [CodingKey]) throws -> Int {
        guard (1...QuickwheelSettings.layerCount).contains(number) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: codingPath,
                debugDescription: "Layer \(number) does not exist; use 1–\(QuickwheelSettings.layerCount)."
            ))
        }
        return number - 1
    }

    private static func decodeLayerPatch(from decoder: Decoder) throws -> LayerPatch {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        return LayerPatch(
            name: try container.decodeIfPresent(String.self, forKey: DynamicCodingKey("name")),
            slots: try decodeSlots(from: container)
        )
    }

    private static func decodeSlots(
        from container: KeyedDecodingContainer<DynamicCodingKey>
    ) throws -> [WheelDirection: SlotPatch] {
        var slots: [WheelDirection: SlotPatch] = [:]
        for direction in WheelDirection.allCases {
            let key = DynamicCodingKey(direction.rawValue)
            guard container.contains(key) else { continue }
            slots[direction] = try container.decodeNil(forKey: key)
                ? .clear
                : .set(container.decode(QuickwheelSlot.self, forKey: key))
        }
        return slots
    }
}

struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init(_ string: String) {
        stringValue = string
        intValue = nil
    }

    init?(stringValue: String) {
        self.init(stringValue)
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

/// The canonical full-configuration document Quickwheel writes for export and
/// for the live `active.quickwheel.json` mirror.
private struct EncodedConfigurationDocument: Encodable {
    let schemaVersion = QuickwheelConfigurationDocument.currentSchemaVersion
    let name: String
    let mode = QuickwheelConfigurationImportMode.replace
    let settings: QuickwheelSettings
}

enum QuickwheelConfigurationCodec {
    static func decodeDocument(from data: Data) throws -> QuickwheelConfigurationDocument {
        do {
            if isBareSettings(data) {
                var settings = try JSONDecoder().decode(QuickwheelSettings.self, from: data)
                settings.clampEditableValues()
                return QuickwheelConfigurationDocument(mode: .replace, replacementSettings: settings)
            }
            return try JSONDecoder().decode(QuickwheelConfigurationDocument.self, from: data)
        } catch let error as DecodingError {
            throw ConfigurationDecodingError(error)
        }
    }

    static func decodeSettings(from data: Data, currentSettings: QuickwheelSettings) throws -> QuickwheelSettings {
        try decodeDocument(from: data).resolvedSettings(currentSettings: currentSettings)
    }

    static func encodeDocument(settings: QuickwheelSettings, name: String = "Quickwheel Configuration") throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(EncodedConfigurationDocument(name: name, settings: settings))
    }

    /// Older exports were a bare settings object with no document keys.
    private static func isBareSettings(_ data: Data) -> Bool {
        guard let dictionary = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        let documentKeys: Set = ["schemaVersion", "mode", "settings", "slots", "name", "source"]
        let settingsKeys: Set = ["isEnabled", "triggerModifier", "deadZoneRadius", "overlaySize", "up", "down", "left", "right"]
        let keys = Set(dictionary.keys)
        return keys.isDisjoint(with: documentKeys) && !keys.isDisjoint(with: settingsKeys)
    }
}

/// A decoding failure rewritten as `path: problem` so people and agents can
/// see exactly which field to fix.
struct ConfigurationDecodingError: LocalizedError, Equatable {
    let path: String
    let message: String

    init(path: String, message: String) {
        self.path = path
        self.message = message
    }

    init(_ error: DecodingError) {
        switch error {
        case .typeMismatch(let type, let context):
            self.init(path: context.codingPath.configurationPath, message: "expected \(Self.describe(type))")
        case .valueNotFound(let type, let context):
            self.init(path: context.codingPath.configurationPath, message: "missing \(Self.describe(type))")
        case .keyNotFound(let key, let context):
            self.init(path: (context.codingPath + [key]).configurationPath, message: "required key is missing")
        case .dataCorrupted(let context):
            let message = context.codingPath.isEmpty && context.underlyingError != nil
                ? "not valid JSON"
                : context.debugDescription
            self.init(path: context.codingPath.configurationPath, message: message)
        @unknown default:
            self.init(path: "", message: error.localizedDescription)
        }
    }

    var errorDescription: String? {
        path.isEmpty ? message : "\(path): \(message)"
    }

    private static func describe(_ type: Any.Type) -> String {
        switch type {
        case is String.Type: "a string"
        case is Bool.Type: "true or false"
        case is Int.Type: "a whole number"
        case is Double.Type: "a number"
        default: "a \(type)".replacingOccurrences(of: "Swift.", with: "")
        }
    }
}

extension Array where Element == CodingKey {
    /// `layers[1].up.steps[0].kind` style path, skipping decoder plumbing keys.
    var configurationPath: String {
        reduce(into: "") { path, key in
            if let index = key.intValue {
                path += "[\(index)]"
            } else if key.stringValue != "super" {
                path += path.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
    }
}

enum QuickwheelConfigurationFiles {
    /// Set for development and tests: the app then keeps its files and its
    /// settings away from the person's real configuration.
    private static var overridePath: String? {
        guard let override = ProcessInfo.processInfo.environment["QUICKWHEEL_CONFIG_DIR"], !override.isEmpty else { return nil }
        return (override as NSString).expandingTildeInPath
    }

    static var directoryURL: URL {
        if let overridePath {
            return URL(fileURLWithPath: overridePath, isDirectory: true)
        }
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return baseURL.appendingPathComponent("Quickwheel", isDirectory: true)
    }

    /// Standard defaults normally; a suite of its own per overridden folder.
    static var settingsDefaults: UserDefaults {
        guard let overridePath else { return .standard }
        // FNV-1a: stable across launches, unlike `hashValue`.
        let hash = overridePath.utf8.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        return UserDefaults(suiteName: "com.robertcourson.quickwheel.isolated.\(String(hash, radix: 36))") ?? .standard
    }

    static var activeConfigurationURL: URL { directoryURL.appendingPathComponent("active.quickwheel.json") }
    static var inboxURL: URL { directoryURL.appendingPathComponent("inbox", isDirectory: true) }
    static var outboxURL: URL { directoryURL.appendingPathComponent("outbox", isDirectory: true) }
    static var historyURL: URL { directoryURL.appendingPathComponent("history.json") }
    /// The process serving this folder, so the command line talks to the right instance.
    static var processIDURL: URL { directoryURL.appendingPathComponent(".quickwheel.pid") }
    static var agentGuideURL: URL { directoryURL.appendingPathComponent("AGENTS.md") }
    static var readmeURL: URL { directoryURL.appendingPathComponent("README.md") }
    static var schemaURL: URL { directoryURL.appendingPathComponent("quickwheel-config.schema.json") }

    /// Creates the folder layout and refreshes the guide and schema so they
    /// always match the running version.
    static func ensureDirectory() throws {
        let fileManager = FileManager.default
        for url in [directoryURL, inboxURL, outboxURL] {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }

        try writeIfChanged(AgentGuide.markdown, to: agentGuideURL)
        try writeIfChanged(AgentGuide.schema, to: schemaURL)
        if fileManager.fileExists(atPath: readmeURL.path) {
            try fileManager.removeItem(at: readmeURL)
        }
    }

    private static func writeIfChanged(_ contents: String, to url: URL) throws {
        let data = Data(contents.utf8)
        guard (try? Data(contentsOf: url)) != data else { return }
        try data.write(to: url, options: [.atomic])
    }
}
