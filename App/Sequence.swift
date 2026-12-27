import Foundation

enum Mode: String, CaseIterable, Identifiable {
    case timer = "Timer", series = "Series", poses = "Pose sets", burst = "Burst"
    var id: String { rawValue }
    var multiple: Bool { self == .series || self == .poses }
    var icon: String {
        switch self {
        case .timer: return "timer"
        case .series: return "square.stack.3d.up"
        case .poses: return "figure.arms.open"
        case .burst: return "bolt.fill"
        }
    }
}

enum RemoteKey: UInt8 {
    case focusDown = 0x07, focusUp = 0x06, shutterDown = 0x09, shutterUp = 0x08
    func packet(afOn: Bool = false) -> Data {
        switch (afOn, self) {
        case (true, .focusDown): return Data([0x01, 0x15])
        case (true, .focusUp): return Data([0x01, 0x14])
        default: return Data([0x01, rawValue])
        }
    }
}

enum Action: Equatable {
    case countdown(shot: Int, remaining: Int, total: Int)
    case press(RemoteKey)
    case exposing(shot: Int, milliseconds: Int)
}

struct Event: Equatable {
    let ms: Int
    let action: Action
}

struct Plan {
    var mode: Mode = .timer
    var delay = 15
    var lead = 2
    var frames = 5
    var spacing = 5
    var sets = 3
    var rest = 12
    var burstMS = 1000
    var holdFocus = false
    var focusTest = false
    var afOn = false

    var perSet: Int { mode.multiple ? frames : 1 }
    var count: Int { focusTest ? 1 : perSet * (mode == .poses ? sets : 1) }
    var exposure: Int { mode == .burst ? burstMS : 180 }
    var firstWait: Int { max(delay, lead) }
    var gap: Int { max(spacing, lead + 1) }
    var breakTime: Int { max(rest, lead + 1) }
    var duration: Int {
        let breaks = mode == .poses ? sets - 1 : 0
        return firstWait + (count - 1 - breaks) * gap + breaks * breakTime
    }

    // Times refer to target shutter presses. A pose break replaces the normal gap.
    func events() -> [Event] {
        var result: [Event] = []
        func add(_ ms: Int, _ action: Action) { result.append(Event(ms: ms, action: action)) }
        if focusTest {
            add(0, .press(.focusDown))
            for n in (1...4).reversed() { add((4-n)*1000, .countdown(shot: 1, remaining: n, total: 4)) }
            add(4000, .press(.focusUp))
            return result
        }
        var target = 0
        for index in 0..<count {
            let startSet = index % perSet == 0
            let endSet = (index + 1) % perSet == 0
            let wait = index == 0 ? firstWait : (startSet ? breakTime : gap)
            target += wait * 1000
            // The first tick in later intervals follows release of the previous shot.
            for left in (1...wait).reversed() {
                let t = target - left * 1000
                if left == lead && (startSet || !holdFocus) { add(t, .press(.focusDown)) }
                add(t + (index > 0 && left == wait ? exposure : 0),
                    .countdown(shot: index + 1, remaining: left, total: wait))
            }
            add(target, .press(.shutterDown))
            add(target, .exposing(shot: index + 1, milliseconds: exposure))
            add(target + exposure, .press(.shutterUp))
            if endSet || !holdFocus { add(target + exposure, .press(.focusUp)) }
        }
        return result
    }
}

struct LateEvent: LocalizedError {
    var errorDescription: String? { "Timing interrupted. Check the camera before restarting." }
}

@MainActor
enum Sequencer {
    // All operations use one monotonic origin. Never send a backlog of late presses.
    static func run(_ plan: Plan,
                    wait: (Int) async throws -> Void,
                    send: (RemoteKey) async throws -> Void,
                    display: (Action) -> Void) async throws {
        var down = Set<RemoteKey>()
        do {
            for event in plan.events() {
                try Task.checkCancellation()
                try await wait(event.ms)
                try Task.checkCancellation()
                if case .press(let key) = event.action {
                    // Track before writing in case a write succeeds but its reply is lost.
                    if key == .focusDown || key == .shutterDown { down.insert(key) }
                    try await send(key)
                    if key == .focusUp { down.remove(.focusDown) }
                    if key == .shutterUp { down.remove(.shutterDown) }
                }
                display(event.action)
            }
        } catch {
            if down.contains(.shutterDown) { try? await send(.shutterUp) }
            if down.contains(.focusDown) { try? await send(.focusUp) }
            throw error
        }
    }
}
