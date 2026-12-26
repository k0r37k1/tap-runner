import JavaScriptCore

/// Variables and JavaScript of one flow run: `${...}`, evalScript, runScript, `output`, `maestro` and `http`.
/// shortcut: an endless loop in a script blocks the app, add a time limit if that ever happens.
@MainActor
final class FlowScript {
    private let js = JSContext()!

    init() {
        let http: @convention(block) ([String: Any]) -> [String: Any] = Self.request
        js.setObject(http, forKeyedSubscript: "__http" as NSString)
        let log: @convention(block) (String) -> Void = { print("JS \($0)") }
        js.setObject(log, forKeyedSubscript: "__log" as NSString)
        js.evaluateScript("""
        var output = {}, maestro = {copiedText: '', platform: 'ios'}, console = {log: (...a) => __log(a.join(' '))};
        function json(text) { return JSON.parse(text); }
        var http = {request: (url, o = {}) => {
          const call = {url: String(url), method: o.method || 'GET', headers: o.headers || {}};
          if (o.body !== undefined && o.body !== null) call.body = String(o.body);
          const r = __http(call);
          if (r.error) throw new Error(r.error);
          return r;
        }};
        for (const m of ['get', 'post', 'put', 'delete']) http[m] = (url, o = {}) => http.request(url, {...o, method: m.toUpperCase()});
        """)
    }

    var copiedText: String {
        get { js.evaluateScript("maestro.copiedText").toString() }
        set { js.objectForKeyedSubscript("maestro").setObject(newValue, forKeyedSubscript: "copiedText" as NSString) }
    }

    @discardableResult
    func evaluate(_ source: String) throws -> String {
        js.exception = nil
        let value = js.evaluateScript(source)
        if let error = js.exception {
            js.exception = nil
            throw PhoneError("JavaScript: \(error)")
        }
        return value?.toString() ?? ""
    }

    /// A script file. Its own variables stay local; results go into `output`.
    func runFile(_ source: String) throws { try evaluate("(function(){\n\(source)\n})()") }

    /// Replaces every `${expression}`; `\${` stays a literal `${`.
    func text(_ source: String) throws -> String {
        let regex = try NSRegularExpression(pattern: #"(?<!\\)\$\{([^$]*)\}"#)
        var result = "", position = source.startIndex
        for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            guard let whole = Range(match.range, in: source), let inner = Range(match.range(at: 1), in: source) else { continue }
            result += try source[position..<whole.lowerBound] + evaluate(String(source[inner]))
            position = whole.upperBound
        }
        return (result + source[position...]).replacingOccurrences(of: "\\${", with: "${")
    }

    func isTrue(_ source: String) throws -> Bool {
        !["", "false", "undefined", "null", "0", "NaN"].contains(try text(source).trimmingCharacters(in: .whitespaces))
    }

    /// Variables that exist only while `body` runs.
    func with(_ env: [String: Any], _ body: () async throws -> Void) async throws {
        var before: [(NSString, JSValue?)] = []
        defer { for (key, value) in before { js.setObject(value, forKeyedSubscript: key) } }
        for (key, value) in env {
            let new = try text("\(value)")
            before.append((key as NSString, js.objectForKeyedSubscript(key)))
            js.setObject(new, forKeyedSubscript: key as NSString)
        }
        try await body()
    }

    nonisolated private static func request(_ call: [String: Any]) -> [String: Any] {
        let url = call["url"] as? String ?? ""
        guard let target = URL(string: url), ["http", "https"].contains(target.scheme?.lowercased()) else { return ["error": "Ungültige URL: \(url)"] }
        var request = URLRequest(url: target, timeoutInterval: 30)
        request.httpMethod = call["method"] as? String
        request.httpBody = (call["body"] as? String)?.data(using: .utf8)
        for (key, value) in call["headers"] as? [String: Any] ?? [:] { request.setValue("\(value)", forHTTPHeaderField: key) }
        var result: [String: Any] = ["error": "Zeitüberschreitung: \(url)"]
        let done = DispatchSemaphore(value: 0)
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let response = response as? HTTPURLResponse {
                result = ["ok": (200..<300).contains(response.statusCode), "status": response.statusCode,
                          "body": String(decoding: data ?? Data(), as: UTF8.self), "headers": response.allHeaderFields]
            } else {
                result = ["error": error?.localizedDescription ?? "Keine Antwort"]
            }
            done.signal()
        }
        task.resume()
        // URLSession's own timeout restarts with every received byte; this one is final.
        guard done.wait(timeout: .now() + 60) == .success else {
            task.cancel()
            return ["error": "Zeitüberschreitung: \(url)"]
        }
        return result
    }
}
