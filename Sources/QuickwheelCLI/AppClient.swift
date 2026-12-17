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

    /// Sends a request and waits for Quickwheel's answer. The request goes
    /// first and the app is launched only if nothing answers: sandboxed agents
    /// can't see other processes or launch apps, but can still reach a
    /// running Quickwheel through its folder.
    func send(_ request: JSONObject, timeout: TimeInterval = 10) throws -> JSONObject {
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
        if let response = waitForResponse(at: result, seconds: isAppRunning ? timeout : 1.5) {
            return response
        }

        do {
            try launchApp()
        } catch {
            if let response = waitForResponse(at: result, seconds: 0.5) { return response }
            try? fileManager.removeItem(at: target)
            throw error
        }
        if let response = waitForResponse(at: result, seconds: timeout) {
            return response
        }
        try? fileManager.removeItem(at: target)
        throw CLIError("Quickwheel did not answer within \(Int(timeout)) seconds. Open Quickwheel and try again.")
    }

    private func waitForResponse(at url: URL, seconds: TimeInterval) -> JSONObject? {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if let data = try? Data(contentsOf: url),
               let response = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject {
                try? FileManager.default.removeItem(at: url)
                return response
            }
            Thread.sleep(forTimeInterval: 0.04)
        } while Date() < deadline
        return nil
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

    /// True when a Quickwheel instance is serving this folder. Another
    /// instance (say, the person's own while testing with a scratch folder)
    /// doesn't count.
    var isAppRunning: Bool {
        let pidURL = directory.appendingPathComponent(".quickwheel.pid")
        guard
            let text = try? String(contentsOf: pidURL, encoding: .utf8),
            let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
            let app = NSRunningApplication(processIdentifier: pid)
        else {
            return false
        }
        return app.bundleIdentifier == Self.bundleIdentifier && !app.isTerminated
    }

    func ensureAppRunning() throws {
        guard !isAppRunning else { return }
        try launchApp()
    }

    private func launchApp() throws {
        guard let appURL = Self.appURL else {
            throw CLIError("Quickwheel.app is not installed. Download it from https://github.com/robzilla1738/macOS-quickwheel/releases/latest")
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        if let override = ProcessInfo.processInfo.environment["QUICKWHEEL_CONFIG_DIR"] {
            configuration.environment = ["QUICKWHEEL_CONFIG_DIR": override]
            // A separate folder gets its own instance, even when one is running already.
            configuration.createsNewApplicationInstance = true
        }
        let semaphore = DispatchSemaphore(value: 0)
        var launchError: Error?
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            launchError = error
            semaphore.signal()
        }
        semaphore.wait()
        if let launchError {
            throw CLIError(
                "Quickwheel isn't running and couldn't be started from here (\(launchError.localizedDescription)). "
                    + "Sandboxed agents can't launch apps: open Quickwheel, then run this again."
            )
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
