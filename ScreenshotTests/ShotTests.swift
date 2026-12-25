import StoreKitTest
import XCTest

final class ShotTests: XCTestCase {
    private var app: XCUIApplication!

    func testScreens() throws {
        continueAfterFailure = true
        let store = try SKTestSession(configurationFileNamed: "Shots")
        store.disableDialogs = true
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW"]
        app.launch()
        allowAlarms()
        sleep(5)
        save("1-list")

        tap("起床")
        save("2-edit")
        tap("鬧鐘鈴聲")
        save("3-tones")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        tap("取消")

        tap("上課")
        save("4-group")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)

        app.tabBars.buttons["設定"].tap()
        sleep(1)
        save("5-settings")
        tap("支持 StrawTrueAlarm")
        sleep(5)
        save("6-support")
    }

    private func allowAlarms() {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        guard alert.waitForExistence(timeout: 20) else { return }
        alert.buttons.element(boundBy: alert.buttons.count - 1).tap()
    }

    private func tap(_ text: String) {
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "missing \(text)")
        button.tap()
        sleep(2)
    }

    private func save(_ name: String) {
        let url = URL(fileURLWithPath: "/tmp/shots/\(name).png")
        XCTAssertNoThrow(try XCUIScreen.main.screenshot().pngRepresentation.write(to: url))
    }
}
