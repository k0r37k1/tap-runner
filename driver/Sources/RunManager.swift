import FlyingFox
import XCTest

/// The one running flow. The user interface polls its state.
@MainActor
final class RunManager {
    static let shared = RunManager()

    private var task: Task<Void, Never>?
    private var status = "idle"
    private var title = ""
    private var lines: [String] = []
    private var result: String?

    var state: [String: Any] {
        ["status": status, "title": title, "log": lines, "result": result ?? NSNull()]
    }

    func log(_ line: String) { lines.append(line) }

    func start(_ title: String, _ work: @escaping @MainActor (RunManager) async throws -> String) throws {
        guard task == nil else { throw PhoneError("Es läuft schon ein Flow. Stoppe ihn zuerst.") }
        (self.title, status, lines, result) = (title, "running", [], nil)
        task = Task {
            do {
                result = try await work(self)
                status = "done"
            } catch where error is CancellationError || Task.isCancelled {
                (status, result) = ("stopped", "Gestoppt.")
            } catch {
                (status, result) = ("failed", error.localizedDescription)
            }
            XCUIDevice.shared.location = nil // a flow's fake location ends with it
            task = nil
            Phone.showTapRunner()
        }
    }

    func stop() { task?.cancel() }
}

/// The driver's HTTP routes.
@MainActor
struct TapRunnerHandler: HTTPHandler {
    static let paths = ["GET /run", "POST /run/flow", "POST /run/stop", "GET /observe", "POST /command", "POST /quit"]

    func handleRequest(_ request: HTTPRequest) async throws -> HTTPResponse {
        do {
            let data = try await request.bodyData
            let body = data.isEmpty ? [:] : try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            return try Self.respond(await handle(request.path, body))
        } catch {
            return AppError(type: .precondition, message: error.localizedDescription).httpResponse
        }
    }

    private func handle(_ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        let run = RunManager.shared
        switch path {
        case "/run/flow":
            guard body["commands"] is [Any] else { throw PhoneError("commands fehlt") }
            try run.start(body["name"] as? String ?? "Flow") { run in
                try await Awake.wake()
                try await FlowRunner(log: run.log).runFlow(body)
                return "Flow erfolgreich."
            }
        case "/run/stop": run.stop()
        case "/observe":
            return ["app": Phone.isTapRunnerInFront ? "Tap Runner" : Phone.foregroundApp().bundleID ?? "", "elements": try await Phone.elements().map(\.json),
                    "screenshot": try Phone.screenshot().base64EncodedString()]
        case "/command":
            guard run.state["status"] as? String != "running" else { throw PhoneError("Es läuft schon ein Flow. Stoppe ihn zuerst.") }
            if body["name"] as? String != "press_button" { try await Awake.wake() }
            TapRunner.lastIssue = nil
            try await Commands.run(Commands.string(body, "name"), body["args"] as? [String: Any] ?? [:])
            try await Phone.settle()
            if let issue = TapRunner.lastIssue { throw PhoneError(issue) }
        case "/quit": Self.quit()
        default: break
        }
        return run.state.merging(["locked": Awake.isLocked]) { $1 }
    }

    /// Ends the app, and with it every connection, right after the answer is sent.
    static func quit() {
        print("QUIT")
        StopAction.remove()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
    }

    nonisolated private static func respond(_ object: [String: Any]) throws -> HTTPResponse {
        HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json"],
                     body: try JSONSerialization.data(withJSONObject: object))
    }
}

/// Every app on the phone can reach the port, so each request needs the token. Besides the phone itself only peers
/// in the network of a tunnel interface are served: that is Apple's encrypted link to the Mac, never plain Wi-Fi.
struct TokenHandler: HTTPHandler {
    let token: String
    let next: HTTPHandler

    func handleRequest(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard case let .ip6(ip, _) = request.remoteAddress,
              ip == "::1" || ip == "::ffff:127.0.0.1" || Self.tunnelNetworks().contains(Self.network(ip))
        else { return HTTPResponse(statusCode: .forbidden) }
        guard request.headers[HTTPHeader("X-Tap-Runner-Token")] == token else { return HTTPResponse(statusCode: .unauthorized) }
        return try await next.handleRequest(request)
    }

    /// The first 64 bits, nil if `ip` is not an IPv6 address.
    static func network(_ ip: String) -> [UInt8]? {
        var address = in6_addr()
        guard inet_pton(AF_INET6, ip, &address) == 1 else { return nil }
        return withUnsafeBytes(of: &address) { Array($0.prefix(8)) }
    }

    private static func tunnelNetworks() -> [[UInt8]?] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        return sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap { item in
            guard let item = item?.pointee, String(cString: item.ifa_name).hasPrefix("utun"),
                  let address = item.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET6) else { return nil }
            var ip = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
            let bytes = withUnsafeBytes(of: &ip) { Array($0.prefix(8)) }
            return bytes[0] == 0xfd ? bytes : nil
        }
    }
}
