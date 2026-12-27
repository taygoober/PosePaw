import SwiftUI

@main
struct PosePawApp: App {
    var body: some Scene {
        WindowGroup {
            Dashboard().preferredColorScheme(.dark).tint(.lilac)
        }
    }
}

extension Color {
    static let canvas = Color(red: 0.065, green: 0.068, blue: 0.095)
    static let surface = Color(red: 0.117, green: 0.123, blue: 0.16)
    static let lilac = Color(red: 0.77, green: 0.70, blue: 1)
    static let lime = Color(red: 0.80, green: 0.97, blue: 0.48)
}

struct Dashboard: View {
    @StateObject private var remote = Remote()
    @StateObject private var shoot = Shoot()
    @Environment(\.scenePhase) private var phase
    @State private var pairing = false
    @State private var confirmBurst = false
    @AppStorage("mode") private var mode: Mode = .timer
    @AppStorage("delay") private var delay = 15
    @AppStorage("lead") private var lead = 2
    @AppStorage("frames") private var frames = 5
    @AppStorage("spacing") private var spacing = 5
    @AppStorage("sets") private var sets = 3
    @AppStorage("rest") private var rest = 12
    @AppStorage("length") private var length = 2
    @AppStorage("hold") private var hold = false
    @AppStorage("audio") private var audio = true
    @AppStorage("afOn") private var afOn = false

    private var plan: Plan {
        Plan(mode: mode, delay: delay, lead: lead, frames: frames, spacing: spacing,
             sets: sets, rest: rest, burstMS: length * 500, holdFocus: hold, afOn: afOn && !remote.wifi)
    }

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            if shoot.active {
                SessionView(shoot: shoot, remote: remote)
            } else {
                VStack(spacing: 0) {
                    header
                    ScrollView {
                        VStack(spacing: 18) {
                            modes
                            hero
                            controls
                            options
                        }.padding(.horizontal, 18).padding(.bottom, 16)
                    }
                    footer
                }.frame(maxWidth: 620)
            }
        }
        .sheet(isPresented: $pairing) {
            CameraSheet(remote: remote, afOn: $afOn) {
                pairing = false
                shoot.start(Plan(focusTest: true, afOn: plan.afOn), on: remote, preview: false, audio: audio)
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-checkWiFi") { pairing = true }
        }
        #endif
        .confirmationDialog("Set the camera to Continuous Shooting. This holds the shutter for \(seconds(length)) seconds. The camera controls the frame rate.",
                            isPresented: $confirmBurst, titleVisibility: .visible) {
            Button("Start timed burst") { start() }
        }
        .onChange(of: phase) { _, state in
            if state != .active { shoot.stop("Interrupted • Keep PosePaw open while shooting.") }
        }
        .onChange(of: remote.ready) { _, connected in
            if !connected && !shoot.demo { shoot.stop("Disconnected • Check the camera and reconnect.") }
        }
    }

    private func start(preview: Bool = false) {
        shoot.start(plan, on: remote, preview: preview, audio: audio)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "pawprint.fill").foregroundStyle(Color.lilac)
            Text("PosePaw").fontDesign(.rounded).fontWeight(.heavy)
            Spacer()
            Button { pairing = true } label: {
                HStack(spacing: 7) {
                    Circle().fill(remote.ready ? Color.lime : .secondary).frame(width: 8, height: 8)
                    Text(remote.ready ? remote.name : "Camera").lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2)
                }.font(.subheadline.bold()).padding(.horizontal, 13).frame(height: 40)
                    .background(Color.surface, in: Capsule())
            }.foregroundStyle(.white)
        }.font(.title2).padding(.horizontal, 20).padding(.vertical, 12)
    }

    private var modes: some View {
        HStack(spacing: 4) {
            ForEach(Mode.allCases) { item in
                Button {
                    mode = item
                    shoot.summary = ""
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: item.icon).font(.title3).frame(height: 24)
                        Text(item.rawValue).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity).padding(.vertical, 9)
                        .foregroundStyle(mode == item ? Color.canvas : .secondary)
                        .background(mode == item ? Color.lilac : .clear, in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                }.accessibilityAddTraits(mode == item ? .isSelected : [])
            }
        }.padding(4).background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    private var hero: some View {
        VStack(spacing: 10) {
            if remote.wifi && remote.ready {
                Viewfinder(feed: remote.feed)
            } else {
                Dial(number: String(plan.firstWait), caption: "SEC TO FIRST SHOT", fraction: 1, color: .lilac)
                    .frame(width: 196, height: 196)
                    .accessibilityLabel("First shot after \(plan.firstWait) seconds")
            }
            Text(description).font(.headline.weight(.semibold)).fontDesign(.rounded)
            Text(mode == .burst ? "Camera drive  ·  Continuous Shooting" : "Camera drive  ·  Single Shooting")
                .foregroundStyle(.secondary).font(.footnote)
        }.multilineTextAlignment(.center)
    }

    private var description: String {
        switch mode {
        case .timer: return "One shot  ·  Focus at \(plan.firstWait - lead)s"
        case .series: return "\(frames) shots  ·  Every \(plan.gap)s"
        case .poses: return "\(sets) poses × \(frames) shots  ·  \(plan.count) total"
        case .burst: return "\(seconds(length))s burst  ·  Camera sets fps"
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            Adjust(title: "Start delay", value: $delay, range: lead+1...180, unit: "s")
            Divider()
            Adjust(title: "Focus lead", value: $lead, range: 1...5, unit: "s")
            if mode.multiple {
                Divider()
                Adjust(title: mode == .poses ? "Shots per pose" : "Shots", value: $frames, range: 2...30)
                Divider()
                Adjust(title: "Shot interval", value: $spacing, range: lead+1...60, unit: "s")
                if mode == .poses {
                    Divider()
                    Adjust(title: "Poses", value: $sets, range: 2...15)
                    Divider()
                    Adjust(title: "Pose break", value: $rest, range: lead+1...120, unit: "s")
                }
            }
            if mode == .burst {
                Divider()
                Adjust(title: "Shutter hold", value: $length, range: 1...10, unit: "s", halves: true)
            }
        }.padding(.horizontal, 16).background(Color.surface, in: RoundedRectangle(cornerRadius: 22))
            .onChange(of: lead) { _, n in
                delay = max(delay, n+1)
                spacing = max(spacing, n+1)
                rest = max(rest, n+1)
            }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(plan.afOn ? "AF-ON" : "Half-press") starts \(lead)s before the shutter. This time is included in the delay.")
                .font(.footnote).foregroundStyle(.secondary)
            if mode.multiple {
                Toggle("Hold focus between shots", isOn: $hold)
                Text(hold ? "Keep focusing through each set. Focus releases during pose breaks." :
                        "Release and refocus for each shot, even if you move between poses.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Toggle(isOn: $audio) { Label("Spoken countdown", systemImage: audio ? "speaker.wave.2" : "speaker.slash") }
            Button { pairing = true } label: { Label("Camera setup & focus test", systemImage: "viewfinder") }
                .frame(minHeight: 44)
        }.padding(.horizontal, 6)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if !shoot.summary.isEmpty {
                Text(shoot.summary).font(.footnote.bold()).multilineTextAlignment(.center)
                    .foregroundStyle(shoot.problem ? Color.orange : Color.lime)
            }
            Button {
                if !remote.ready { pairing = true }
                else if mode == .burst { confirmBurst = true }
                else { start() }
            } label: {
                Label(remote.ready ? "Start \(mode.rawValue.lowercased())" : "Connect camera",
                      systemImage: remote.ready ? "play.fill" : "camera.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 56)
                    .background(Color.lime, in: Capsule()).foregroundStyle(Color.canvas)
            }
            Button { start(preview: true) } label: {
                Text("Rehearse without camera").font(.subheadline.weight(.medium)).frame(minHeight: 36)
            }
        }.padding(.horizontal, 20).padding(.top, 10).background(Color.canvas)
    }
}

func seconds(_ halves: Int) -> String {
    halves.isMultiple(of: 2) ? String(halves / 2) : "\(halves / 2).5"
}

struct Adjust: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit = ""
    var halves = false
    var body: some View {
        HStack(spacing: 0) {
            Text(title).font(.subheadline.weight(.medium))
            Spacer()
            control(-1)
            Text((halves ? seconds(value) : String(value)) + unit)
                .font(.headline.monospacedDigit()).frame(minWidth: 56)
            control(1)
        }.frame(minHeight: 56)
    }
    private func control(_ step: Int) -> some View {
        Button { value += step } label: {
            Image(systemName: step < 0 ? "minus" : "plus").font(.body.bold())
                .frame(width: 34, height: 34).background(Color.white.opacity(0.07), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.disabled(!range.contains(value + step)).buttonRepeatBehavior(.enabled)
            .accessibilityLabel((step < 0 ? "Decrease " : "Increase ") + title)
    }
}
