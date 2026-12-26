import XCTest

/// One command vocabulary for the AI, flows and direct HTTP calls.
@MainActor
enum Commands {
    static func number(_ args: [String: Any], _ key: String) -> Double? { finite((args[key] as? NSNumber)?.doubleValue) }

    /// Int() ends the app on NaN and huge numbers. NaN is what a script gets from an unset variable.
    nonisolated static func finite(_ value: Double?) -> Double? { value.flatMap { abs($0) < 1e9 ? $0 : nil } }

    static func string(_ args: [String: Any], _ key: String) throws -> String {
        guard let value = args[key] as? String else { throw PhoneError("Angabe \(key) fehlt") }
        return value
    }

    static func point(_ args: [String: Any], _ x: String = "x", _ y: String = "y") throws -> CGPoint {
        guard let px = number(args, x), let py = number(args, y) else { throw PhoneError("Angaben \(x) und \(y) fehlen") }
        return CGPoint(x: px, y: py)
    }

    static func run(_ name: String, _ args: [String: Any]) async throws {
        switch name {
        case "tap": try await Phone.press(point(args))
        case "double_tap":
            let p = try point(args)
            try await Phone.press(p, duration: 0.05)
            try await Phone.press(p, duration: 0.05)
        case "long_press": try await Phone.press(point(args), duration: min(number(args, "seconds") ?? 1, 10))
        case "swipe": try await Phone.swipe(string(args, "direction"))
        case "drag":
            try await Phone.drag(from: point(args), to: point(args, "to_x", "to_y"),
                                 hold: min(number(args, "hold_seconds") ?? 0, 5), duration: 0.5, rest: 0.2)
        case "pinch": try await Phone.pinch(at: point(args), scale: number(args, "scale") ?? 2)
        case "type_text":
            try await Phone.type(string(args, "text"))
            if args["submit"] as? Bool == true { try await Phone.key("enter") }
        case "erase_text":
            let count = min(max(Int(number(args, "count") ?? 50), 1), 500)
            try await Phone.type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count))
        case "press_key": try await Phone.key(string(args, "key"))
        case "press_button": try await Phone.button(string(args, "button"))
        case "launch_app": try await Phone.launch(string(args, "bundle_id"), restart: args["restart"] as? Bool ?? false)
        case "close_app":
            let id = try string(args, "bundle_id")
            guard id != Bundle.main.bundleIdentifier else { throw PhoneError("Tap Runner kann sich nicht selbst beenden") }
            XCUIApplication(bundleIdentifier: id).terminate()
        case "open_url": try Phone.open(string(args, "url"))
        case "wake": try await Awake.wake()
        case "wait": try await Task.sleep(nanoseconds: UInt64(min(max(number(args, "seconds") ?? 1, 0), 30) * 1e9))
        default: throw PhoneError("Unbekannter Befehl: \(name)")
        }
    }
}
