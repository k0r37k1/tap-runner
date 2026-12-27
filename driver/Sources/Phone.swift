import CoreLocation
import UIKit
import XCTest

struct PhoneError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct ScreenElement {
    let text: String
    let id: String
    let type: String
    let frame: CGRect
    let enabled: Bool
    var selected = false, focused = false, checked = false
    /// Position in the view tree: own number and the numbers of all parents, outermost first.
    var node = 0
    var ancestors: [Int] = []

    var json: [String: Any] {
        ["text": text, "id": id, "type": type, "enabled": enabled,
         "x": Int(frame.midX), "y": Int(frame.midY), "width": Int(frame.width), "height": Int(frame.height)]
    }
}

/// Everything that can be done to the phone. Coordinates are screen points in the current orientation.
@MainActor
enum Phone {
    static let springboard = XCUIApplication(bundleIdentifier: RunningApp.springboardBundleId)

    static func foregroundApp() -> XCUIApplication { RunningApp.getForegroundApp() ?? springboard }

    /// iOS opens the app. XCUITest's activate() would block the main thread, and with it every answer, for minutes.
    private static func show(_ bundleId: String?) {
        _ = workspace?.perform(NSSelectorFromString("openApplicationWithBundleID:"), with: bundleId)
    }

    static func showTapRunner() { show(Bundle.main.bundleIdentifier) }

    private static var workspace: NSObject? {
        (NSClassFromString("LSApplicationWorkspace") as? NSObject.Type)?
            .perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject
    }

    static var isTapRunnerInFront: Bool { UIApplication.shared.applicationState == .active }

    static func size() throws -> CGSize {
        if isTapRunnerInFront { return UIScreen.main.bounds.size }
        let (width, height, _) = try ScreenSizeHelper.actualScreenSize()
        return CGSize(width: CGFloat(width), height: CGFloat(height))
    }

    // MARK: Reading the screen

    private static let typeNames: [Int: String] = [
        9: "button", 39: "link", 40: "switch", 41: "toggle", 43: "image", 48: "text", 49: "field",
        50: "secureField", 45: "searchField", 52: "textView", 75: "cell",
    ]

    static func elements() async throws -> [ScreenElement] {
        if isTapRunnerInFront { return [] }
        let root = try await ScreenReader().getAppViewHierarchy(
            foregroundApp: foregroundApp(), excludeKeyboardElements: false)
        let screen = CGRect(origin: .zero, size: try size())
        var seen = Set<String>()
        var out: [ScreenElement] = []
        var count = 0
        func walk(_ node: AXElement, _ ancestors: [Int]) {
            count += 1
            let number = count
            let frame = CGRect(x: node.frame["X"] ?? 0, y: node.frame["Y"] ?? 0,
                               width: node.frame["Width"] ?? 0, height: node.frame["Height"] ?? 0)
            var parts: [String] = []
            for part in [node.label, node.title ?? "", node.value ?? "", node.placeholderValue ?? ""]
            where !part.isEmpty && !parts.contains(part) { parts.append(part) }
            let text = parts.joined(separator: " | ")
            let type = typeNames[node.elementType] ?? "other"
            let visible = frame.width > 0 && frame.height > 0 && screen.contains(CGPoint(x: frame.midX, y: frame.midY))
            if visible, !text.isEmpty || !node.identifier.isEmpty || type != "other",
               seen.insert("\(text)|\(node.identifier)|\(frame)").inserted {
                out.append(ScreenElement(text: text, id: node.identifier, type: type, frame: frame, enabled: node.enabled,
                                         selected: node.selected, focused: node.hasFocus,
                                         checked: [12, 40, 41].contains(node.elementType) && node.value == "1",
                                         node: number, ancestors: ancestors))
            }
            (node.children ?? []).forEach { walk($0, ancestors + [number]) }
        }
        walk(root, [])
        return out
    }

    /// JPEG at one pixel per point, so image coordinates are tap coordinates.
    static func screenshot() throws -> Data {
        guard let data = render(try size()).jpegData(compressionQuality: 0.7) else {
            throw PhoneError("Screenshot fehlgeschlagen")
        }
        return data
    }

    static func render(_ size: CGSize) -> UIImage {
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func thumbnail() -> UIImage { render(CGSize(width: 48, height: 104)) }

    /// Faint flicker does not count: widgets on the Home Screen never stand completely still.
    static func looksSame(_ a: UIImage, _ b: UIImage) -> Bool { (try? FlowFiles.similarity(a, b)) == 100 }

    /// Waits until two consecutive thumbnails match, at most `timeout` seconds.
    static func settle(timeout: TimeInterval = 3) async throws {
        let end = Date().addingTimeInterval(timeout)
        var last: UIImage?
        while Date() < end {
            let now = thumbnail()
            if let last, looksSame(now, last) { return }
            last = now
            try await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    // MARK: Touch

    private static func device(_ point: CGPoint) -> CGPoint {
        if isTapRunnerInFront { return point }
        let (width, height) = ScreenSizeHelper.physicalScreenSize()
        return ScreenSizeHelper.orientationAwarePoint(width: width, height: height, point: point)
    }

    private(set) static var lastTouch = Date.distantPast

    /// Reaches no app, but iOS counts it as use of the phone.
    static func touchOutside() async throws {
        var path = PointerEventPath.pathForTouch(at: CGPoint(x: -50, y: -50))
        path.offset += 0.02
        path.liftUp()
        try await send([path])
    }

    private static func send(_ paths: [PointerEventPath]) async throws {
        lastTouch = Date()
        let record = EventRecord(orientation: ScreenSizeHelper.currentInterfaceOrientation(),
                                 style: paths.count > 1 ? .multiFinger : .singeFinger)
        paths.forEach { _ = record.add($0) }
        try await RunnerDaemonProxy().synthesize(eventRecord: record)
    }

    static func press(_ point: CGPoint, duration: TimeInterval = 0.1) async throws {
        guard CGRect(origin: .zero, size: try size()).contains(point) else {
            throw PhoneError("Punkt \(Int(point.x)),\(Int(point.y)) liegt außerhalb des Bildschirms")
        }
        var path = PointerEventPath.pathForTouch(at: device(point))
        path.offset += duration
        path.liftUp()
        try await send([path])
    }

    /// Hold at `from`, move to `to`, rest there, lift. `hold` picks items up, `rest` stops the fling.
    static func drag(from: CGPoint, to: CGPoint, hold: TimeInterval = 0, duration: TimeInterval = 0.3,
                     rest: TimeInterval = 0) async throws {
        try await send([movingPath(from: from, to: to, hold: hold, duration: duration, rest: rest)])
    }

    private static func movingPath(from: CGPoint, to: CGPoint, hold: TimeInterval, duration: TimeInterval,
                                   rest: TimeInterval) -> PointerEventPath {
        var path = PointerEventPath.pathForTouch(at: device(from))
        if hold > 0 {
            path.offset += hold
            path.moveTo(point: device(from))
        }
        path.offset += duration
        path.moveTo(point: device(to))
        path.offset += rest
        path.liftUp()
        return path
    }

    /// scale > 1 zooms in, scale < 1 zooms out.
    static func pinch(at center: CGPoint, scale: Double) async throws {
        guard scale > 0 else { throw PhoneError("scale muss größer als 0 sein") }
        let far = 140.0
        let near = max(20, far / max(scale, 1 / scale))
        let (start, end) = scale > 1 ? (near, far) : (far, near)
        try await send([-1.0, 1.0].map { side in
            movingPath(from: CGPoint(x: center.x + side * start / 2, y: center.y),
                       to: CGPoint(x: center.x + side * end / 2, y: center.y), hold: 0, duration: 0.5, rest: 0.1)
        })
    }

    static func swipe(_ direction: String, duration: TimeInterval = 0.25) async throws {
        let s = try size()
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: s.width * x, y: s.height * y) }
        switch direction.lowercased() {
        case "up": try await drag(from: p(0.5, 0.7), to: p(0.5, 0.25), duration: duration, rest: 0.05)
        case "down": try await drag(from: p(0.5, 0.3), to: p(0.5, 0.75), duration: duration, rest: 0.05)
        case "left": try await drag(from: p(0.85, 0.5), to: p(0.15, 0.5), duration: duration, rest: 0.05)
        case "right": try await drag(from: p(0.15, 0.5), to: p(0.85, 0.5), duration: duration, rest: 0.05)
        default: throw PhoneError("Unbekannte Richtung: \(direction)")
        }
    }

    // MARK: Text, keys, buttons

    static func type(_ text: String) async throws {
        guard !text.isEmpty else { return }
        await TextInputHelper.waitUntilKeyboardIsPresented()
        try await TextInputHelper.inputText(text)
    }

    static func key(_ name: String) async throws {
        let keys: [String: XCUIKeyboardKey] = [
            "enter": .return, "return": .return, "backspace": .delete, "delete": .delete,
            "tab": .tab, "space": .space, "escape": .escape,
        ]
        guard let key = keys[name.lowercased()] else { throw PhoneError("Unbekannte Taste: \(name)") }
        try await TextInputHelper.inputText(key.rawValue)
    }

    static func button(_ name: String) async throws {
        let s = try size()
        switch name.lowercased() {
        case "home": XCUIDevice.shared.press(.home)
        case "lock": XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        #if !targetEnvironment(simulator)
        case "volume_up", "volume up": XCUIDevice.shared.press(.volumeUp)
        case "volume_down", "volume down": XCUIDevice.shared.press(.volumeDown)
        #endif
        case "app_switcher":
            try await drag(from: CGPoint(x: s.width / 2, y: s.height - 2), to: CGPoint(x: s.width / 2, y: s.height * 0.6),
                           duration: 0.4, rest: 0.8)
        case "control_center":
            try await drag(from: CGPoint(x: s.width - 20, y: 2), to: CGPoint(x: s.width - 20, y: s.height * 0.5))
        case "notifications":
            try await drag(from: CGPoint(x: s.width * 0.2, y: 2), to: CGPoint(x: s.width * 0.2, y: s.height * 0.7))
        default: throw PhoneError("Unbekannte Taste: \(name)")
        }
    }

    // MARK: Apps

    static func launch(_ bundleId: String, restart: Bool = false, arguments: [String] = []) async throws {
        if bundleId == Bundle.main.bundleIdentifier { return showTapRunner() }
        let app = XCUIApplication(bundleIdentifier: bundleId)
        if arguments.isEmpty {
            if restart { app.terminate() }
            show(bundleId)
        } else {
            app.launchArguments = arguments
            app.launch()
        }
        let end = Date().addingTimeInterval(10)
        while app.state != .runningForeground {
            guard Date() < end else { throw PhoneError("App \(bundleId) ließ sich nicht öffnen. Ist sie installiert?") }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    static func locate(_ latitude: Double, _ longitude: Double) throws {
        let location = CLLocation(latitude: latitude, longitude: longitude)
        guard CLLocationCoordinate2DIsValid(location.coordinate) else { throw PhoneError("Ungültiger Standort: \(latitude), \(longitude)") }
        XCUIDevice.shared.location = XCUILocation(location: location)
    }

    static func open(_ url: String) throws {
        guard let link = URL(string: url), link.scheme != nil else { throw PhoneError("Ungültiger Link: \(url)") }
        XCUIDevice.shared.system.open(link)
    }
}
