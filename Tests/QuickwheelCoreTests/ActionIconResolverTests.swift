import XCTest
@testable import QuickwheelCore

final class ActionIconResolverTests: XCTestCase {
    func testAppActionsShowTheAppIconEvenWithASymbol() {
        let action = QuickwheelAction(title: "Finder", iconName: "star", kind: .launchApp, bundleIdentifier: "com.apple.finder")
        XCTAssertNotNil(QuickwheelActionIconResolver.image(for: action))
    }

    func testMissingAppFallsBackToTheSymbol() {
        let action = QuickwheelAction(title: "", iconName: "", kind: .launchApp, bundleIdentifier: "com.example.not-installed")
        XCTAssertNil(QuickwheelActionIconResolver.image(for: action))
    }

    func testChosenSymbolWinsForFilesAndWebLinks() {
        let file = QuickwheelAction(title: "", iconName: "folder", kind: .revealInFinder, filePath: "~")
        let web = QuickwheelAction(title: "", iconName: "", kind: .openURL, urlString: "https://example.com")
        XCTAssertNil(QuickwheelActionIconResolver.image(for: file))
        XCTAssertNil(QuickwheelActionIconResolver.image(for: web))
    }

    func testSavedActionsKeepOnlyTheirOwnFields() throws {
        var action = QuickwheelAction(title: "Rex", iconName: "magnifyingglass", kind: .launchApp, bundleIdentifier: "com.superlogical.rex", shortcutKey: "cmd+f")
        action.urlString = "https://example.com"
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(action)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["id", "kind", "title", "bundleIdentifier"])
    }
}
