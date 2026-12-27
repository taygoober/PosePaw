import SwiftUI
import AVFoundation

@MainActor
final class Shoot: ObservableObject {
    @Published var active = false
    @Published var stopping = false
    @Published var demo = false
    @Published var remaining = 0
    @Published var total = 1
    @Published var index = 1
    @Published var focusing = false
    @Published var exposing = false
    @Published var summary = ""
    @Published var problem = false
    private(set) var plan = Plan()
    private var job: Task<Void, Never>?
    private let voice = AVSpeechSynthesizer()
    private var spoken = false
    private var interrupted: String?

    private func say(_ text: String) {
        guard spoken else { return }
        voice.stopSpeaking(at: .immediate)
        let line = AVSpeechUtterance(string: text)
        line.voice = AVSpeechSynthesisVoice(language: "en-US")
        line.rate = 0.53
        voice.speak(line)
    }

    func stop(_ message: String = "Stopped") {
        guard active && !stopping else { return }
        interrupted = message
        stopping = true
        voice.stopSpeaking(at: .immediate)
        job?.cancel()
    }

    func start(_ request: Plan, on link: Remote, preview: Bool, audio: Bool) {
        guard !active, preview || link.ready else { return }
        plan = request
        demo = preview
        spoken = audio
        active = true
        stopping = false
        interrupted = nil
        problem = false
        summary = ""
        index = 1
        focusing = false
        exposing = false
        total = request.focusTest ? 4 : request.firstWait
        remaining = total
        let idle = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        let signals = link.shutterSignals
        if spoken {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            if total > 4 { say(preview ? "Rehearsal" : "Get ready") }
        }
        job = Task {
            defer {
                UIApplication.shared.isIdleTimerDisabled = idle
                active = false
                stopping = false
                job = nil
            }
            let start = ContinuousClock.now
            do {
                try await Sequencer.run(request, wait: { ms in
                    let due = start.advanced(by: .milliseconds(ms))
                    try await Task.sleep(until: due, clock: .continuous)
                    if due.duration(to: .now) > .milliseconds(750) { throw LateEvent() }
                }, send: { key in
                    if !preview { try await link.send(key, afOn: request.afOn) }
                }, display: { event in
                    switch event {
                    case let .countdown(shot, left, length):
                        self.remaining = left
                        self.total = length
                        self.index = shot
                        self.exposing = false
                        if !request.focusTest {
                            if left <= 3 { self.say(String(left)) }
                            else if shot > 1 && left == length && (shot - 1) % request.perSet == 0 {
                                self.say("Change pose")
                            }
                        }
                    case .press(.focusDown): self.focusing = true
                    case .press(.focusUp): self.focusing = false
                    case .press: break
                    case .exposing:
                        self.exposing = true
                        self.remaining = 0
                    }
                })
                try Task.checkCancellation()
                if preview { summary = "Rehearsal complete • No camera commands sent" }
                else if request.focusTest { summary = "Focus test finished • Check the camera display" }
                else {
                    let observed = link.shutterSignals - signals
                    let sent = request.mode == .burst ? "Burst sent" : "\(request.count) shutter \(request.count == 1 ? "press" : "presses") sent"
                    summary = sent + (link.reporting ? " • \(observed) shutter signals" : " • Check playback")
                }
                say("Done")
            } catch {
                summary = interrupted ?? error.localizedDescription
                problem = summary != "Stopped"
                if problem { say("Check camera") }
            }
        }
    }
}
