import Foundation

@main
struct Check {
    @MainActor static func main() async throws {
        precondition(RemoteKey.focusDown.packet() == Data([1, 7]) && RemoteKey.shutterDown.packet() == Data([1, 9]))
        precondition(RemoteKey.focusUp.packet() == Data([1, 6]) && RemoteKey.shutterUp.packet() == Data([1, 8]))
        precondition(RemoteKey.focusDown.packet(afOn: true) == Data([1, 0x15]))
        precondition(RemoteKey.focusUp.packet(afOn: true) == Data([1, 0x14]))
        precondition(RemoteKey.shutterDown.packet(afOn: true) == Data([1, 9]))
        for mode in Mode.allCases {
            for hold in [false, true] {
                for lead in 1...5 {
                    let p = Plan(mode: mode, delay: 3, lead: lead, frames: 4, spacing: 3,
                                 sets: 2, rest: 9, burstMS: 1500, holdFocus: hold)
                    var now = 0, focus = false, shutter = false
                    var presses = [Int](), af = [Int]()
                    try await Sequencer.run(p, wait: { t in
                        precondition(t >= now)
                        now = t
                    }, send: { key in
                        switch key {
                        case .focusDown:
                            precondition(!focus && !shutter)
                            focus = true
                            af.append(now)
                        case .focusUp:
                            precondition(focus && !shutter)
                            focus = false
                        case .shutterDown:
                            precondition(focus && !shutter)
                            shutter = true
                            presses.append(now)
                        case .shutterUp:
                            precondition(shutter && now - presses.last! == (mode == .burst ? 1500 : 180))
                            shutter = false
                        }
                    }, display: { _ in })
                    precondition(!focus && !shutter)
                    precondition(presses.count == p.count && presses.last == p.duration * 1000)
                    precondition(af.first == (p.firstWait - lead) * 1000)
                    precondition(af.count == (hold ? (mode == .poses ? 2 : 1) : p.count))
                    if mode == .poses { precondition(presses[4] - presses[3] == 9000) }
                }
            }
        }
        var keys = [RemoteKey]()
        try await Sequencer.run(Plan(focusTest: true), wait: { _ in }, send: { keys.append($0) }, display: { _ in })
        precondition(keys == [.focusDown, .focusUp])
        keys = []
        do {
            try await Sequencer.run(Plan(), wait: { _ in }, send: { key in
                keys.append(key)
                if key == .shutterDown { throw LateEvent() }
            }, display: { _ in })
            fatalError("Expected write failure")
        } catch is LateEvent { precondition(keys == [.focusDown, .shutterDown, .shutterUp, .focusUp]) }
        keys = []
        do {
            try await Sequencer.run(Plan(mode: .burst), wait: { t in
                if t > 15000 { throw CancellationError() }
            }, send: { keys.append($0) }, display: { _ in })
            fatalError("Expected cancellation")
        } catch is CancellationError { precondition(keys == [.focusDown, .shutterDown, .shutterUp, .focusUp]) }
        print("Timing, button order, focus test, failure and cancellation checks passed.")
    }
}
