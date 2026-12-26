import Foundation

/// Maestro's element selectors on a list of screen elements.
enum ElementQuery {
    private static let options: Set<String> = [
        "optional", "repeat", "delay", "label", "retryTapIfNoChange", "waitUntilVisible", "waitToSettleTimeoutMs", "point", "tolerance",
    ]

    static func query(_ selector: Any, in all: [ScreenElement]) throws -> [ScreenElement] {
        let args = selector as? [String: Any] ?? ["text": "\(selector)"]
        var hits = all
        var filtered = false
        for (key, value) in args where !options.contains(key) && key != "index" {
            filtered = true
            let text = "\(value)"
            let wanted = (value as? Bool) ?? (text == "true")
            switch key {
            case "text": hits = hits.filter { $0.text.components(separatedBy: " | ").contains { matches($0, text) } }
            case "id": hits = hits.filter { matches($0.id, text) }
            case "enabled": hits = hits.filter { $0.enabled == wanted }
            case "selected": hits = hits.filter { $0.selected == wanted }
            case "focused": hits = hits.filter { $0.focused == wanted }
            case "checked": hits = hits.filter { $0.checked == wanted }
            case "width", "height":
                guard let size = Double(text) else { throw PhoneError("\(key) braucht eine Zahl") }
                let tolerance = args["tolerance"].flatMap { Double("\($0)") } ?? 0
                hits = hits.filter { abs((key == "width" ? $0.frame.width : $0.frame.height) - size) <= tolerance }
            case "traits":
                for trait in text.split(separator: " ") {
                    switch trait {
                    case "text": hits = hits.filter { !$0.text.isEmpty }
                    case "long-text": hits = hits.filter { $0.text.count > 200 }
                    case "square": hits = hits.filter { abs(1 - $0.frame.width / $0.frame.height) < 0.03 }
                    default: throw PhoneError("Unbekannte Eigenschaft: \(trait)")
                    }
                }
            case "childOf":
                let parents = Set(try query(value, in: all).map(\.node))
                hits = hits.filter { !parents.isDisjoint(with: $0.ancestors) }
            case "containsChild":
                let parents = Set(try query(value, in: all).compactMap(\.ancestors.last))
                hits = hits.filter { parents.contains($0.node) }
            case "containsDescendants":
                for child in value as? [Any] ?? [value] {
                    let parents = Set(try query(child, in: all).flatMap(\.ancestors))
                    hits = hits.filter { parents.contains($0.node) }
                }
            case "below", "above", "leftOf", "rightOf": break
            default: throw PhoneError("Auswahl \(key) wird nicht unterstützt")
            }
        }
        guard filtered else { throw PhoneError("Auswahl braucht zum Beispiel text oder id") }
        // Containers often repeat their child's label; the deepest hit is the real control.
        let containers = Set(hits.flatMap(\.ancestors))
        hits.removeAll { containers.contains($0.node) }

        let relations: [(String, (CGRect, CGRect) -> Bool)] = [
            ("below", { $0.minY > $1.minY }), ("above", { $0.minY < $1.minY }),
            ("leftOf", { $0.minX < $1.minX }), ("rightOf", { $0.minX > $1.minX }),
        ]
        for (key, holds) in relations {
            guard let value = args[key] else { continue }
            guard let anchor = try query(value, in: all).first?.frame else { return [] }
            func distance(_ e: ScreenElement) -> CGFloat { hypot(e.frame.midX - anchor.midX, e.frame.midY - anchor.midY) }
            hits = hits.filter { holds($0.frame, anchor) }.sorted { distance($0) < distance($1) }
        }
        if let value = args["index"] {
            guard let number = Commands.finite(Double("\(value)")) else { throw PhoneError("index braucht eine Zahl") }
            let sorted = hits.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            let index = Int(number) < 0 ? sorted.count + Int(number) : Int(number)
            return sorted.indices.contains(index) ? [sorted[index]] : []
        }
        return hits
    }

    /// Maestro semantics: equal, or the pattern matches the whole text as a regular expression.
    static func matches(_ value: String, _ pattern: String) -> Bool {
        if value.caseInsensitiveCompare(pattern) == .orderedSame { return true }
        guard let regex = try? NSRegularExpression(pattern: "^(?:\(pattern))$", options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return false }
        return regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
    }
}
