import SwiftUI

struct Dial: View {
    let number: String
    let caption: String
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(RadialGradient(colors: [color.opacity(0.13), .clear], center: .center, startRadius: 0, endRadius: side/2))
                ForEach(0..<60, id: \.self) { i in
                    let major = i.isMultiple(of: 5)
                    Capsule().fill(Double(i) < fraction * 60 ? color : color.opacity(0.16))
                        .frame(width: side * 0.012, height: side * (major ? 0.072 : 0.037))
                        .offset(y: -side * 0.45).rotationEffect(.degrees(Double(i) * 6))
                }
                VStack(spacing: 0) {
                    Image(systemName: "pawprint.fill").font(.system(size: side * 0.085)).foregroundStyle(color)
                    Text(number).font(.system(size: side * 0.35, weight: .heavy, design: .rounded))
                        .monospacedDigit().minimumScaleFactor(0.42).lineLimit(1).frame(width: side * 0.74)
                    Text(caption).font(.system(size: side * 0.047, weight: .bold)).tracking(1).foregroundStyle(color)
                }
            }.frame(width: side, height: side).position(x: geo.size.width/2, y: geo.size.height/2)
        }.aspectRatio(1, contentMode: .fit).accessibilityElement(children: .combine)
    }
}

struct SessionView: View {
    @ObservedObject var shoot: Shoot
    @ObservedObject var remote: Remote
    private var plan: Plan { shoot.plan }
    private var color: Color { shoot.focusing ? .lime : .lilac }
    private var caption: String {
        if plan.focusTest { return "FOCUS TEST" }
        if shoot.exposing { return plan.mode == .burst ? "BURST" : "SHUTTER" }
        return shoot.focusing ? (plan.afOn ? "AF-ON" : "HALF-PRESS") : "GET READY"
    }
    var body: some View {
        VStack(spacing: 16) {
            Text(shoot.demo ? "REHEARSAL  /  NO PHOTOS" : remote.name)
                .font(.subheadline.bold()).tracking(1).foregroundStyle(shoot.demo ? Color.orange : .secondary)
            Spacer(minLength: 0)
            if plan.mode == .poses {
                Text("Pose \((shoot.index - 1) / plan.perSet + 1) of \(plan.sets)").foregroundStyle(Color.lilac)
            }
            Text(plan.focusTest ? "Follow the focus frame" : plan.mode == .burst ? "Timed burst" : "Shot \(shoot.index) of \(plan.count)")
                .font(.title.bold()).fontDesign(.rounded)
            if remote.wifi && remote.ready {
                Viewfinder(feed: remote.feed, controls: false).frame(maxWidth: 520)
                HStack(spacing: 16) {
                    Text(shoot.exposing ? "GO" : String(shoot.remaining))
                        .font(.system(size: 66, weight: .heavy, design: .rounded)).monospacedDigit()
                    Text(caption).font(.headline.bold()).foregroundStyle(color)
                }.minimumScaleFactor(0.65)
            } else {
                Dial(number: shoot.exposing ? "GO" : String(shoot.remaining), caption: caption,
                     fraction: shoot.exposing ? 1 : Double(shoot.remaining)/Double(shoot.total), color: color)
                    .frame(maxWidth: 430)
            }
            if !shoot.demo && shoot.focusing && remote.focus == true {
                Label("Camera reports focus", systemImage: "scope").foregroundStyle(Color.lime)
            } else {
                Text(plan.focusTest ? "No shutter press" : "Keep the app open and unlocked").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button { shoot.stop() } label: {
                Label(shoot.stopping ? "Stopping…" : "Stop", systemImage: "stop.fill")
                    .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 68)
                    .foregroundStyle(.white).background(Color.red.opacity(0.78), in: Capsule())
            }.disabled(shoot.stopping)
        }.padding(24).multilineTextAlignment(.center)
    }
}

struct CameraSheet: View {
    @ObservedObject var remote: Remote
    @Binding var afOn: Bool
    let test: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false
    @State private var liveMode = false
    var body: some View {
        NavigationStack {
            List {
                Picker("Connection", selection: $liveMode) {
                    Text("Bluetooth").tag(false)
                    Text("Wi-Fi live view").tag(true)
                }.pickerStyle(.segmented).disabled(remote.ready || remote.connecting)
                    .onChange(of: liveMode) { _, on in if on { remote.stopScan() } }
                if liveMode || remote.wifi {
                    WiFiSetup(remote: remote, test: test)
                } else {
                    Section {
                        Text(remote.message).foregroundStyle(remote.ready ? Color.lime : .primary)
                        if remote.ready {
                            Label(remote.name, systemImage: "camera.fill")
                            Button("Test focus for 4 seconds", action: test)
                            Button("Disconnect", role: .destructive) { remote.disconnect() }
                        } else if remote.connecting {
                            ProgressView()
                            Button("Cancel connection") { remote.disconnect() }
                        } else {
                            Button { remote.scan() } label: {
                                Label(remote.scanning ? "Scan again" : "Scan for cameras", systemImage: "antenna.radiowaves.left.and.right")
                            }
                            if remote.scanning {
                                ForEach(remote.cameras.filter { showAll || $0.likely }) { camera in
                                    Button { remote.connect(camera) } label: {
                                        HStack {
                                            Text(camera.name)
                                            Spacer()
                                            Text(String(camera.id.uuidString.prefix(5))).font(.caption.monospaced()).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                Toggle("Show other named devices", isOn: $showAll)
                            }
                        }
                    } footer: {
                        Text("Only select your own camera. Sony remote compatibility is experimental. \(remote.ready && !remote.reporting ? "Status feedback unavailable." : "")")
                    }
                    Section("Focus command") {
                        Picker("Focus command", selection: $afOn) {
                            Text("Half-press").tag(false)
                            Text("AF-ON").tag(true)
                        }.pickerStyle(.segmented)
                        Text(afOn ? "Assign Tracking On + AF On to AF-ON on the camera. Turn AF w/ Shutter off for back-button focus. Test first." : "Enable AF w/ Shutter. If the test fails to track, try AF-ON.")
                    }
                    Section("Pair an α7 V") {
                        Text("1. Close Creators’ App and disconnect any other remote.")
                        Text("2. Open Network → Bluetooth. Enable Bluetooth Function and Bluetooth Rmt Ctrl, then open Pairing.")
                        Text("3. Tap Scan for cameras, choose your camera and confirm on both devices. Exit the camera menu.")
                    }
                }
                Section("Set up a portrait") {
                    Text("Use stills and AF-C. Choose Tracking: Spot M and place the spot where your head will be.")
                    Text("Use Single Shooting for Timer, Series and Pose sets. Only Burst needs Continuous Shooting. Turn off the camera’s self-timer.")
                    Text("Run the focus test while moving in front of the camera. Watch the focus frame on the camera display to verify tracking.")
                }
            }.navigationTitle("Camera").toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }.onAppear {
            liveMode = remote.wifi
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-checkWiFi") { liveMode = true }
            #endif
        }
            .onDisappear { remote.stopScan() }
    }
}
