import XCTest

/// Lock state, waking and staying awake. Only the owner can unlock: Face ID and passcode cannot be bypassed.
@MainActor
enum Awake {
    static var isLocked: Bool {
        var token: Int32 = 0
        var state: UInt64 = 0
        guard notify_register_check("com.apple.springboard.lockstate", &token) == NOTIFY_STATUS_OK else { return false }
        defer { notify_cancel(token) }
        notify_get_state(token, &state)
        return state != 0
    }

    /// Lights the screen and opens the unlock view, then gives the owner `timeout` seconds for Face ID or passcode.
    static func wake(timeout: TimeInterval = 30) async throws {
        guard isLocked else { return }
        for _ in 0..<2 {
            XCUIDevice.shared.press(.home)
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        let end = Date().addingTimeInterval(timeout)
        while isLocked {
            guard Date() < end else { throw PhoneError("Das iPhone ist gesperrt. Bitte mit Face ID oder Code entsperren.") }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    /// Stops automatic locking until this process ends. Locking by hand still works.
    static func keepAwake() {
        UIApplication.shared.isIdleTimerDisabled = true // only counts while Tap Runner is in front
        Task { @MainActor in
            while true {
                try await Task.sleep(nanoseconds: 12_000_000_000)
                guard !isLocked, !Phone.isTapRunnerInFront, Date().timeIntervalSince(Phone.lastTouch) > 10 else { continue }
                do { try await Phone.touchOutside() } catch { print("AWAKE \(error.localizedDescription)") }
            }
        }
    }
}
