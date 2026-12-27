import CoreLocation
import XCTest

/// Runs Maestro flow commands (YAML already converted to JSON by the Flutter interface).
@MainActor
struct FlowRunner {
    var appId: String?
    let script = FlowScript()
    let log: (String) -> Void

    /// A flow: `appId`, `env`, `onFlowStart`, `commands`, `onFlowComplete`.
    func runFlow(_ flow: [String: Any]) async throws {
        var runner = self
        try await script.with(flow["env"] as? [String: Any] ?? [:]) {
            if let id = flow["appId"] as? String { runner.appId = try script.text(id) }
            let complete = flow["onFlowComplete"] as? [Any] ?? []
            do {
                try await runner.run(flow["onFlowStart"] as? [Any] ?? [])
                try await runner.run(flow["commands"] as? [Any] ?? [])
            } catch {
                if !(error is CancellationError) { try? await runner.run(complete) }
                throw error
            }
            try await runner.run(complete)
        }
    }

    func run(_ steps: [Any]) async throws {
        for step in steps {
            try Task.checkCancellation()
            let name: String
            var value: Any = NSNull()
            if let s = step as? String {
                name = s
            } else if let d = step as? [String: Any], d.count == 1, let first = d.first {
                (name, value) = (first.key, first.value)
            } else {
                throw PhoneError("Ungültiger Flow-Schritt: \(step)")
            }
            do {
                value = try resolve(value)
                let args = value as? [String: Any] ?? [:]
                log(describe(name, value, args))
                try await perform(name, args, (value as? String) ?? (value as? NSNumber)?.stringValue, value)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard isOn((value as? [String: Any])?["optional"]) else { throw PhoneError("\(name): \(error.localizedDescription)") }
                log("übersprungen (optional): \(error.localizedDescription)")
            }
        }
    }

    /// Evaluates `${...}` now, except in parts that have to be evaluated later or again.
    private func resolve(_ value: Any) throws -> Any {
        switch value {
        case let s as String: return try script.text(s)
        case let list as [Any]: return try list.map(resolve)
        case let dict as [String: Any]:
            let later: Set = ["commands", "onFlowStart", "onFlowComplete", "env", "when", "while", "source"]
            return try dict.reduce(into: [String: Any]()) { $0[$1.key] = later.contains($1.key) ? $1.value : try resolve($1.value) }
        default: return value
        }
    }

    private func describe(_ name: String, _ value: Any, _ args: [String: Any]) -> String {
        if let label = args["label"] { return "\(label)" }
        if args.isEmpty { return value is NSNull ? name : "\(name): \(value)" }
        let hint = args["text"] ?? args["id"] ?? args["file"] ?? args["direction"] ?? args["appId"] ?? args["point"] ?? args["path"]
        return hint.map { "\(name): \($0)" } ?? name
    }

    private func perform(_ name: String, _ args: [String: Any], _ text: String?, _ value: Any) async throws {
        func string(_ key: String) throws -> String {
            guard let s = text ?? args[key].map({ "\($0)" }) else { throw PhoneError("Angabe \(key) fehlt") }
            return s
        }
        func seconds(_ key: String, _ standard: Double) -> Double { (number(args[key]) ?? standard) / 1000 }

        switch name {
        // Apps
        case "launchApp":
            for key in ["clearState", "clearKeychain"] where isOn(args[key]) {
                throw PhoneError("\(key) geht nicht: iOS lässt niemanden Daten anderer Apps löschen")
            }
            if args["permissions"] != nil { log("permissions übersprungen: iOS fragt selbst nach, tippe die Abfrage im Flow an") }
            let arguments = (args["arguments"] as? [String: Any] ?? [:]).flatMap { ["-\($0.key)", "\($0.value)"] }
            try await Phone.launch(app(text ?? args["appId"] as? String), restart: args["stopApp"].map(isOn) ?? true, arguments: arguments)
        case "stopApp", "killApp": try await Commands.run("close_app", ["bundle_id": app(text ?? args["appId"] as? String)])
        case "openLink": try Phone.open(string("link"))

        // Touch
        case "tapOn":
            let p = try await target(value)
            let before = isOn(args["retryTapIfNoChange"]) ? Phone.thumbnail() : nil
            for i in 0..<max(1, Int(number(args["repeat"]) ?? 1)) {
                if i > 0 { try await sleep(seconds("delay", 100)) }
                try await Phone.press(p)
            }
            if let before {
                try await Phone.settle(timeout: 2)
                if Phone.looksSame(Phone.thumbnail(), before) { try await Phone.press(p) }
            }
        case "doubleTapOn":
            let p = try await target(value)
            try await Phone.press(p, duration: 0.05)
            try await sleep(seconds("delay", 40))
            try await Phone.press(p, duration: 0.05)
        case "longPressOn": try await Phone.press(target(value), duration: 1.5)
        case "swipe": try await swipe(args, duration: seconds("duration", 400))
        case "scroll": try await Phone.swipe("up")
        case "scrollUntilVisible": try await scroll(to: args, timeout: seconds("timeout", 20000))
        case "back":
            let s = try Phone.size()
            try await Phone.drag(from: CGPoint(x: 1, y: s.height / 2), to: CGPoint(x: s.width * 0.8, y: s.height / 2))

        // Text
        case "inputText": try await Phone.type(string("text"))
        case "inputRandomText": try await Phone.type(random("abcdefghijklmnopqrstuvwxyz", number(value, "length")))
        case "inputRandomNumber": try await Phone.type(random("0123456789", number(value, "length")))
        case "inputRandomEmail": try await Phone.type(random("abcdefghijklmnopqrstuvwxyz", 10) + "@example.com")
        case "inputRandomPersonName":
            try await Phone.type("\(["Anna", "Ben", "Clara", "David", "Emma", "Felix"].randomElement()!) \(["Becker", "Fischer", "Klein", "Schulz", "Wagner"].randomElement()!)")
        case "inputRandomCityName": try await Phone.type(["Berlin", "Hamburg", "Köln", "Leipzig", "Wien", "Zürich"].randomElement()!)
        case "inputRandomCountryName": try await Phone.type(["Deutschland", "Italien", "Japan", "Kanada", "Norwegen"].randomElement()!)
        case "inputRandomColorName": try await Phone.type(["Blau", "Gelb", "Grün", "Rot", "Violett"].randomElement()!)
        case "eraseText":
            try await Commands.run("erase_text", ["count": number(text) ?? number(args["charactersToErase"]) ?? 50])
        case "copyTextFrom":
            let hit = try await wait(for: value, timeout: 17)
            script.copiedText = hit.text.components(separatedBy: " | ").first ?? ""
        case "setClipboard": script.copiedText = try string("text")
        case "pasteText": try await Phone.type(script.copiedText)
        case "pressKey":
            let key = try string("key").lowercased()
            if ["home", "lock", "power", "volume up", "volume down"].contains(key) { try await Phone.button(key == "power" ? "lock" : key) }
            else { try await Phone.key(key) }
        case "hideKeyboard":
            // Maestro does the same on iOS: a small scroll dismisses most keyboards.
            let s = try Phone.size()
            try await Phone.drag(from: CGPoint(x: s.width / 2, y: s.height / 2), to: CGPoint(x: s.width / 2, y: s.height * 0.47))

        // Checks and waiting
        case "assertVisible": _ = try await wait(for: value, timeout: isOn(args["optional"]) ? 7 : 17)
        case "assertNotVisible": try await waitGone(value, timeout: 7)
        case "assertTrue":
            let condition = try string("condition")
            guard try script.isTrue(condition) else { throw PhoneError("Bedingung ist nicht wahr: \(condition)") }
        case "extendedWaitUntil":
            guard args["visible"] != nil || args["notVisible"] != nil else { throw PhoneError("visible oder notVisible fehlt") }
            if let v = args["visible"] { _ = try await wait(for: v, timeout: seconds("timeout", 17000)) }
            if let v = args["notVisible"] { try await waitGone(v, timeout: seconds("timeout", 17000)) }
        case "waitForAnimationToEnd": try await Phone.settle(timeout: seconds("timeout", 15000))
        case "takeScreenshot": try await FlowFiles.saveScreenshot(string("path"), crop: crop(args))
        case "assertScreenshot":
            try await FlowFiles.compareScreenshot(string("path"), crop: crop(args), threshold: number(args["thresholdPercentage"]) ?? 95)

        // Device
        case "setLocation":
            guard let lat = number(args["latitude"]), let lon = number(args["longitude"]) else { throw PhoneError("latitude und longitude fehlen") }
            try Phone.locate(lat, lon)
        case "travel": try await travel(args["points"] as? [Any] ?? [], speed: number(args["speed"]) ?? 5)
        case "setOrientation":
            let all: [String: UIDeviceOrientation] = ["PORTRAIT": .portrait, "LANDSCAPE_LEFT": .landscapeLeft,
                                                      "LANDSCAPE_RIGHT": .landscapeRight, "UPSIDE_DOWN": .portraitUpsideDown]
            guard let orientation = all[try string("orientation").uppercased()] else { throw PhoneError("Erlaubt: \(all.keys.sorted())") }
            XCUIDevice.shared.orientation = orientation
        case "setDarkMode":
            let mode = (text ?? "\(args["darkMode"] ?? args["value"] ?? args["enabled"] ?? "enabled")").lowercased()
            guard ["enabled", "disabled", "true", "false"].contains(mode) else { throw PhoneError("Erlaubt: enabled, disabled") }
            XCUIDevice.shared.appearance = ["enabled", "true"].contains(mode) ? .dark : .light
        case "toggleDarkMode": XCUIDevice.shared.appearance = XCUIDevice.shared.appearance == .dark ? .light : .dark
        case "assertDarkMode": guard XCUIDevice.shared.appearance == .dark else { throw PhoneError("Der Dunkelmodus ist aus") }
        case "assertLightMode": guard XCUIDevice.shared.appearance != .dark else { throw PhoneError("Der Dunkelmodus ist an") }
        case "addMedia": try await FlowFiles.addMedia((value as? [Any] ?? args["files"] as? [Any] ?? []).map { "\($0)" })

        // Logic
        case "repeat":
            let times = (number(text) ?? number(args["times"])).map { Int($0) }
            guard times != nil || args["while"] != nil else { throw PhoneError("times oder while fehlt") }
            var i = 0
            while i < (times ?? .max), try await holds(args["while"]) {
                try await run(args["commands"] as? [Any] ?? [])
                i += 1
            }
        case "retry":
            var left = min(max(Int(number(args["maxRetries"]) ?? 1), 0), 3)
            while true {
                do {
                    try await runFlow(args)
                    break
                } catch {
                    guard left > 0, !(error is CancellationError) else { throw error }
                    left -= 1
                    log("neuer Versuch: \(error.localizedDescription)")
                }
            }
        case "runFlow":
            if try await holds(args["when"]) { try await runFlow(args) } else { log("Bedingung nicht erfüllt, übersprungen") }
        case "runScript":
            guard try await holds(args["when"]) else { return log("Bedingung nicht erfüllt, übersprungen") }
            try await script.with(args["env"] as? [String: Any] ?? [:]) { try script.runFile(args["source"] as? String ?? "") }
        case "evalScript": break // resolve() has already evaluated it
        default: throw PhoneError("wird nicht unterstützt")
        }
        if !name.hasPrefix("assert"), !["evalScript", "runScript", "runFlow", "repeat", "retry"].contains(name) {
            try await Phone.settle(timeout: number(args["waitToSettleTimeoutMs"]).map { $0 / 1000 } ?? 2)
        }
    }

    // MARK: Values

    private func number(_ value: Any?) -> Double? { Commands.finite(value.flatMap { Double("\($0)") }) }
    private func number(_ value: Any, _ key: String) -> Double? { number(value) ?? number((value as? [String: Any])?[key]) }
    private func isOn(_ value: Any?) -> Bool { value as? Bool ?? (value as? String == "true") }
    private func random(_ letters: String, _ length: Double?) -> String {
        String((0..<max(1, min(Int(length ?? 8), 500))).map { _ in letters.randomElement()! })
    }
    private func sleep(_ seconds: Double) async throws { try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1e9)) }

    private func app(_ id: String?) throws -> String {
        guard let id = id ?? appId else { throw PhoneError("appId fehlt") }
        return id
    }

    private func holds(_ value: Any?) async throws -> Bool {
        guard let condition = value as? [String: Any] else { return true }
        for (key, value) in condition {
            let ok: Bool
            switch key {
            case "visible": ok = try await find(resolve(value)) != nil
            case "notVisible": ok = try await find(resolve(value)) == nil
            case "true": ok = try script.isTrue("\(value)")
            case "platform": ok = "\(value)".lowercased() == "ios"
            case "label", "optional": ok = true
            default: throw PhoneError("Bedingung \(key) wird nicht unterstützt")
            }
            if !ok { return false }
        }
        return true
    }

    // MARK: Movement

    private func swipe(_ args: [String: Any], duration: Double) async throws {
        if let start = args["start"] as? String, let end = args["end"] as? String {
            let screen = CGRect(origin: .zero, size: try Phone.size())
            return try await Phone.drag(from: point(start, in: screen), to: point(end, in: screen), duration: duration)
        }
        guard let direction = (args["direction"] as? String)?.lowercased() else { throw PhoneError("direction oder start und end fehlen") }
        guard let from = args["from"] else { return try await Phone.swipe(direction, duration: duration) }
        let moves: [String: (Double, Double)] = ["up": (0, -0.4), "down": (0, 0.4), "left": (-0.6, 0), "right": (0.6, 0)]
        guard let move = moves[direction] else { throw PhoneError("Unbekannte Richtung: \(direction)") }
        let s = try Phone.size(), start = try await target(from)
        let end = CGPoint(x: min(max(start.x + s.width * move.0, 2), s.width - 2), y: min(max(start.y + s.height * move.1, 2), s.height - 2))
        try await Phone.drag(from: start, to: end, duration: duration)
    }

    private func scroll(to args: [String: Any], timeout: Double) async throws {
        let opposite = ["down": "up", "up": "down", "left": "right", "right": "left"]
        let direction = (args["direction"] as? String ?? "down").lowercased()
        guard let finger = opposite[direction] else { throw PhoneError("Unbekannte Richtung: \(direction)") }
        let end = Date().addingTimeInterval(timeout)
        while true {
            try Task.checkCancellation()
            if let hit = try await find(args["element"] ?? NSNull()) {
                let s = try Phone.size(), distance = hit.frame.midY - s.height / 2
                if isOn(args["centerElement"]), abs(distance) > s.height * 0.1 {
                    let middle = CGPoint(x: s.width / 2, y: s.height / 2 + distance / 2)
                    try await Phone.drag(from: middle, to: CGPoint(x: middle.x, y: middle.y - distance), duration: 0.5, rest: 0.2)
                }
                return
            }
            guard Date() < end else { throw PhoneError("Element nach Scrollen nicht gefunden") }
            try await Phone.swipe(finger)
            try await Phone.settle(timeout: 1.5)
        }
    }

    private func travel(_ points: [Any], speed: Double) async throws {
        let route = try points.map { value -> CLLocation in
            let parts = "\(value)".split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 2 else { throw PhoneError("Ungültiger Punkt: \(value)") }
            return CLLocation(latitude: parts[0], longitude: parts[1])
        }
        guard let first = route.first, speed > 0 else { throw PhoneError("points fehlt oder speed ist nicht größer als 0") }
        try Phone.locate(first.coordinate.latitude, first.coordinate.longitude)
        for (a, b) in zip(route, route.dropFirst()) {
            let steps = max(1, Int(a.distance(from: b) / speed))
            for i in 1...steps {
                try await sleep(1)
                let f = Double(i) / Double(steps)
                try Phone.locate(a.coordinate.latitude + (b.coordinate.latitude - a.coordinate.latitude) * f,
                                 a.coordinate.longitude + (b.coordinate.longitude - a.coordinate.longitude) * f)
            }
        }
    }

    // MARK: Elements

    /// "x,y" in points or percent of `area`.
    private func point(_ value: String, in area: CGRect) throws -> CGPoint {
        let parts = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        func part(_ s: String, _ full: CGFloat) -> CGFloat? {
            s.hasSuffix("%") ? number(s.dropLast()).map { full * $0 / 100 } : number(s).map { CGFloat($0) }
        }
        guard parts.count == 2, let x = part(parts[0], area.width), let y = part(parts[1], area.height) else {
            throw PhoneError("Ungültiger Punkt: \(value)")
        }
        return CGPoint(x: area.minX + x, y: area.minY + y)
    }

    private func target(_ selector: Any) async throws -> CGPoint {
        let args = selector as? [String: Any] ?? [:]
        let inside = args["point"] as? String
        if let inside, args["text"] == nil, args["id"] == nil { return try point(inside, in: CGRect(origin: .zero, size: Phone.size())) }
        let frame = try await wait(for: selector, timeout: isOn(args["optional"]) ? 7 : 17).frame
        return try inside.map { try point($0, in: frame) } ?? CGPoint(x: frame.midX, y: frame.midY)
    }

    private func crop(_ args: [String: Any]) async throws -> CGRect? {
        guard let selector = args["cropOn"] else { return nil }
        return try await wait(for: selector, timeout: 17).frame
    }

    private func find(_ selector: Any) async throws -> ScreenElement? { try ElementQuery.query(selector, in: await Phone.elements()).first }

    private func wait(for selector: Any, timeout: TimeInterval) async throws -> ScreenElement {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            try Task.checkCancellation()
            if let hit = try await find(selector) { return hit }
            try await sleep(0.3)
        } while Date() < end
        throw PhoneError("Element nicht gefunden: \(selector)")
    }

    private func waitGone(_ selector: Any, timeout: TimeInterval) async throws {
        let end = Date().addingTimeInterval(timeout)
        while try await find(selector) != nil {
            guard Date() < end else { throw PhoneError("Element ist noch sichtbar: \(selector)") }
            try await sleep(0.3)
        }
    }
}
