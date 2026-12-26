import Flutter
import FlyingFox
import XCTest

/// Tap Runner itself: a UI test that never ends. iOS lets only such a process control other apps,
/// so the Flutter interface runs inside it instead of in a second app.
final class TapRunner: XCTestCase {
    @MainActor private static var window: UIWindow?
    @MainActor static var lastIssue: String?

    /// XCTest would end the run on any problem, such as an app that does not open. Only the current command should fail.
    override func record(_ issue: XCTIssue) {
        print("ISSUE \(issue.compactDescription)")
        Task { @MainActor in Self.lastIssue = issue.compactDescription }
    }

    @MainActor
    func testServe() async throws {
        // Only a tap on the icon switches Tap Runner on, never a start from the Mac through Xcode.
        try XCTSkipIf(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)
        continueAfterFailure = true
        let bundle = Bundle(for: Self.self)
        guard let url = bundle.url(forResource: "token", withExtension: "txt") else { throw PhoneError("token.txt fehlt") }
        let token = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.count >= 32 else { throw PhoneError("token.txt ist zu kurz") }

        let server = HTTPServer(address: .inet6(port: 22087), timeout: 100)
        for path in TapRunnerHandler.paths {
            await server.appendRoute(HTTPRoute(path), to: TokenHandler(token: token, next: TapRunnerHandler()))
        }
        try await Self.showInterface(bundle, token)
        StopAction.install()
        Awake.keepAwake()
        // XCTest sends its app to the background first; come back so that the owner sees that it runs.
        Task { @MainActor in
            for _ in 0..<50 where UIApplication.shared.applicationState != .background { try await Task.sleep(nanoseconds: 100_000_000) }
            Phone.showTapRunner()
        }
        try await server.run()
    }

    @MainActor
    private static func showInterface(_ bundle: Bundle, _ token: String) async throws {
        var scene: UIWindowScene?
        for _ in 0..<50 where scene == nil {
            scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            if scene == nil { try await Task.sleep(nanoseconds: 100_000_000) }
        }
        guard let scene, let app = bundle.privateFrameworksURL.flatMap({ Bundle(url: $0.appendingPathComponent("App.framework")) })
        else { throw PhoneError("Oberfläche konnte nicht geladen werden") }
        let engine = FlutterEngine(name: "main", project: FlutterDartProject(precompiledDartBundle: app))
        engine.run(withEntrypoint: nil, libraryURI: nil, initialRoute: nil, entrypointArgs: [token, NSHomeDirectory() + "/Documents"])
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.rootViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
        window.makeKeyAndVisible()
        Self.window = window
    }
}

/// Long press on the app icon shows Stop, but only while Tap Runner runs: on an ended app it would start it.
@MainActor
enum StopAction {
    static func install() {
        // XCTest owns the scene delegate and does not implement this method of UIWindowSceneDelegate.
        let action: @convention(block) (AnyObject, UIWindowScene, UIApplicationShortcutItem, @escaping (Bool) -> Void) -> Void = { _, _, _, done in
            TapRunnerHandler.quit()
            done(true)
        }
        guard let delegate = NSClassFromString("_XCTRunnerAppDelegate"),
              class_addMethod(delegate, NSSelectorFromString("windowScene:performActionForShortcutItem:completionHandler:"),
                              imp_implementationWithBlock(action), "v@:@@@?")
        else { return print("STOP Aktion am App-Symbol nicht verfügbar") }
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(type: "app.taprunner.stop", localizedTitle: "Stop", localizedSubtitle: "Verbindung beenden",
                                      icon: UIApplicationShortcutIcon(systemImageName: "stop.fill"))
        ]
    }

    static func remove() { UIApplication.shared.shortcutItems = [] }
}
