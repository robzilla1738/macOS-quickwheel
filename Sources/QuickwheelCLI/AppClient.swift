import AppKit
import Foundation

typealias JSONObject = [String: Any]

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Talks to the running Quickwheel app through its configuration folder:
/// requests go to `inbox/`, answers come back in `outbox/`.
struct AppClient {
    static let bundleIdentifier = "com.robertcourson.quickwheel"

    let directory: URL = {
        if let override = ProcessInfo.processInfo.environment["QUICKWHEEL_CONFIG_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Quickwheel", isDirectory: true)
    }()

    var inbox: URL { directory.appendingPathComponent("inbox", isDirectory: true) }
    var outbox: URL { directory.appendingPathComponent("outbox", isDirectory: true) }
    var activeConfiguration: URL { directory.appendingPathComponent("active.quickwheel.json") }

    /// Sends a request and waits for Quickwheel's answer, launching the app
    /// in the background when it is not running.
    func send(_ request: JSONObject, timeout: TimeInterval = 10) throws -> JSONObject {
        try ensureAppRunning()

        var request = request
        let id = UUID().uuidString
        request["id"] = id

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
        let staging = inbox.appendingPathComponent(".\(id).tmp")
        let target = inbox.appendingPathComponent("\(id).json")
        try JSONSerialization.data(withJSONObject: request, options: [.sortedKeys]).write(to: staging)
        try fileManager.moveItem(at: staging, to: target)

        let result = outbox.appendingPathComponent("\(id).json")
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let data = try? Data(contentsOf: result),
               let response = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject {
                try? fileManager.removeItem(at: result)
                return response
            }
            Thread.sleep(forTimeInterval: 0.04)
        }

        try? fileManager.removeItem(at: target)
        throw CLIError("Quickwheel did not answer within \(Int(timeout)) seconds. Is it running?")
    }

    /// The live configuration document Quickwheel mirrors to disk.
    func currentConfiguration() throws -> JSONObject {
        if !FileManager.default.fileExists(atPath: activeConfiguration.path) {
            try ensureAppRunning()
            let deadline = Date().addingTimeInterval(5)
            while !FileManager.default.fileExists(atPath: activeConfiguration.path), Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
        let data = try Data(contentsOf: activeConfiguration)
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject else {
            throw CLIError("\(activeConfiguration.path) is not valid JSON.")
        }
        return object
    }

    func readFolderFile(_ name: String) throws -> String {
        let url = directory.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path) {
            try ensureAppRunning()
            Thread.sleep(forTimeInterval: 0.5)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    var isAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier).isEmpty
    }

    func ensureAppRunning() throws {
        guard !isAppRunning else { return }
        guard let appURL = Self.appURL else {
            throw CLIError("Quickwheel.app is not installed. Download it from https://github.com/robzilla1738/macOS-quickwheel/releases/latest")
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        if let override = ProcessInfo.processInfo.environment["QUICKWHEEL_CONFIG_DIR"] {
            configuration.environment = ["QUICKWHEEL_CONFIG_DIR": override]
        }
        let semaphore = DispatchSemaphore(value: 0)
        var launchError: Error?
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            launchError = error
            semaphore.signal()
        }
        semaphore.wait()
        if let launchError {
            throw CLIError("Could not launch Quickwheel: \(launchError.localizedDescription)")
        }

        // Give the app a moment to start watching its inbox.
        let deadline = Date().addingTimeInterval(5)
        while !isAppRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        Thread.sleep(forTimeInterval: 0.4)
    }

    /// The enclosing app when this tool ships inside Quickwheel.app, else the
    /// installed copy (or `QUICKWHEEL_APP_PATH` during development).
    static var appURL: URL? {
        if let override = ProcessInfo.processInfo.environment["QUICKWHEEL_APP_PATH"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            if bundle.pathExtension == "app" {
                return bundle
            }
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }
}
