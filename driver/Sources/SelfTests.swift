import XCTest

/// On-device checks: xcodebuild test ... -scheme SelfTests (the scheme TapRunner skips them)
final class SelfTests: XCTestCase {
    /// Started from its icon, the app runs every test it contains. These are only for xcodebuild.
    override func setUpWithError() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)
    }

    private func element(_ text: String, _ frame: CGRect, node: Int, ancestors: [Int] = [], type: String = "text") -> ScreenElement {
        ScreenElement(text: text, id: "", type: type, frame: frame, enabled: true, node: node, ancestors: ancestors)
    }

    func testSelectors() throws {
        let all = [
            element("WLAN", CGRect(x: 0, y: 0, width: 300, height: 40), node: 1, type: "cell"),
            element("WLAN", CGRect(x: 10, y: 10, width: 80, height: 20), node: 2, ancestors: [1]),
            element("An", CGRect(x: 200, y: 10, width: 40, height: 40), node: 3, ancestors: [1]),
            element("Preis (neu", CGRect(x: 10, y: 60, width: 80, height: 20), node: 4),
            element("An", CGRect(x: 200, y: 60, width: 40, height: 20), node: 5),
        ]
        func nodes(_ selector: Any) throws -> [Int] { try ElementQuery.query(selector, in: all).map(\.node) }
        XCTAssertEqual(try nodes("wlan"), [2])
        XCTAssertEqual(try nodes("Preis (neu"), [4])
        XCTAssertEqual(try nodes("WLA"), [])
        XCTAssertEqual(try nodes(["text": "A.", "index": -1]), [5])
        XCTAssertEqual(try nodes(["text": "An", "below": "WLAN"]), [5])
        XCTAssertEqual(try nodes(["text": "An", "childOf": ["text": "WLAN", "containsChild": "An"]]), [3])
        XCTAssertEqual(try nodes(["containsDescendants": ["WLAN", "An"]]), [1])
        XCTAssertEqual(try nodes(["traits": "square"]), [3])
        XCTAssertThrowsError(try nodes(["css": "a"]))
        XCTAssertThrowsError(try nodes(["index": 0]))
    }

    @MainActor
    func testScript() async throws {
        let script = FlowScript()
        try await script.with(["NAME": "Ada"]) {
            XCTAssertEqual(try script.text("Hallo ${NAME}, ${1 + 1} \\${x}"), "Hallo Ada, 2 ${x}")
        }
        XCTAssertThrowsError(try script.text("${gibtEsNicht.x}"))
        try script.runFile("const a = 2; output.wert = a * 2")
        try script.runFile("const a = 3; output.wert += a")
        XCTAssertEqual(try script.text("${output.wert}"), "7")
        XCTAssertTrue(try script.isTrue("${output.wert == 7}"))
        XCTAssertFalse(try script.isTrue("${output.fehlt}"))
        XCTAssertThrowsError(try script.evaluate("http.get('file:///etc/hosts')"))
        XCTAssertThrowsError(try FlowFiles.url("../../x"))
        do {
            try await FlowRunner { _ in }.run([["repeat": ["times": "${output.fehlt + 1}", "commands": []]]])
            XCTFail("NaN ist keine Anzahl")
        } catch { XCTAssertTrue(error.localizedDescription.contains("times")) }
        do {
            try await FlowFiles.addMedia(["../../x.png"])
            XCTFail("addMedia darf den Flow-Ordner nicht verlassen")
        } catch {}
    }

    /// Harmless: only navigates in Settings and writes one picture into Tap Runner's folder.
    @MainActor
    func testFlowOnDevice() async throws {
        var log: [String] = []
        defer {
            print("FLOWLOG \(log)")
            try? FileManager.default.removeItem(at: FlowFiles.folder.appendingPathComponent("selbsttest"))
        }
        try await FlowRunner { log.append($0) }.runFlow([
            "appId": "com.apple.${APP}", "env": ["APP": "Preferences", "ZIEL": "Allgemein|General"],
            "onFlowStart": ["launchApp"], "onFlowComplete": [["evalScript": ["script": "${output.ende = 1}"]], ["pressKey": "home"]],
            "commands": [
                ["scrollUntilVisible": ["element": ["text": "${ZIEL}"], "centerElement": true]],
                ["tapOn": ["text": "${ZIEL}"]],
                ["assertVisible": "Info|About"],
                ["copyTextFrom": "Info|About"],
                ["assertTrue": "${maestro.copiedText.length > 3}"],
                ["assertVisible": ["text": "Softwareupdate|Software Update", "below": "Info|About"]],
                ["takeScreenshot": "selbsttest/allgemein"],
                ["assertScreenshot": ["path": "selbsttest/allgemein", "thresholdPercentage": 90]],
                ["repeat": ["times": "${1 + 1}", "commands": [["evalScript": ["script": "${output.n = (output.n || 0) + 1}"]]]]],
                ["assertTrue": "${output.n == 2}"],
                ["retry": ["maxRetries": 2, "commands": [
                    ["evalScript": ["script": "${output.versuch = (output.versuch || 0) + 1}"]], ["assertTrue": "${output.versuch == 2}"],
                ]]],
                ["runFlow": ["when": ["visible": "gibt es nicht"], "commands": [["assertTrue": "false"]]]],
                ["tapOn": ["text": "gibt es nicht", "optional": true]],
                "back",
                ["assertNotVisible": "Softwareupdate|Software Update"],
            ],
        ])
        XCTAssertTrue(log.contains { $0.hasPrefix("neuer Versuch") })
    }
}
