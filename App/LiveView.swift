import SwiftUI
import ImageIO

final class LiveFeed: ObservableObject {
    @Published var image: UIImage?

    // Decode away from the timer and keep the original aspect ratio.
    static func next(_ id: Int32) async -> (code: Int32, image: UIImage?) {
        var ptr: UnsafeMutableRawPointer?
        let size = PawFrame(id, &ptr)
        guard size > 0, let ptr else { return (size, nil) }
        let bytes = Data(bytesNoCopy: ptr, count: Int(size), deallocator: .free)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return (0, nil)
        }
        return (size, UIImage(cgImage: image))
    }

    static func failure(_ code: Int32) -> String {
        switch code {
        case -1: return "Enter your camera’s local IPv4 address, without a port."
        case -2: return "Fingerprint mismatch. Verify the address and fingerprint on the camera."
        case -3: return "Login refused. Use Access Authen. Info, not your Wi-Fi password."
        case -4: return "Camera unreachable. Check Wi-Fi, Local Network permission, IP and Remote Shooting."
        case -5: return "Sony remote session unavailable. Close other camera apps and try again."
        case -6: return "Couldn’t read this camera’s remote shooting settings."
        case -7: return "Set Still Img. Save Dest. to Camera Only, exit the menu and reconnect."
        case -8: return "Camera didn’t provide a live stream. Switch to stills and exit playback."
        default: return "Live view ended. Check the camera and reconnect."
        }
    }
}

struct Viewfinder: View {
    @ObservedObject var feed: LiveFeed
    @AppStorage("mirror") private var mirror = false
    @AppStorage("grid") private var grid = false
    var controls = true

    var body: some View {
        Color.black.aspectRatio(1.5, contentMode: .fit)
            .overlay {
                if let image = feed.image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .scaleEffect(x: mirror ? -1 : 1, y: 1)
                        .overlay {
                            if grid {
                                Canvas { context, size in
                                    var lines = Path()
                                    for n in [CGFloat(1.0/3), CGFloat(2.0/3)] {
                                        lines.move(to: CGPoint(x: size.width * n, y: 0))
                                        lines.addLine(to: CGPoint(x: size.width * n, y: size.height))
                                        lines.move(to: CGPoint(x: 0, y: size.height * n))
                                        lines.addLine(to: CGPoint(x: size.width, y: size.height * n))
                                    }
                                    context.stroke(lines, with: .color(.white.opacity(0.65)), lineWidth: 0.75)
                                }
                            }
                        }
                } else { Label("Waiting for preview", systemImage: "wifi.exclamationmark").font(.footnote) }
            }
            .overlay(alignment: .topLeading) {
                if feed.image != nil {
                    Label(mirror ? "LIVE · MIRRORED" : "LIVE", systemImage: "circle.fill")
                        .foregroundStyle(Color.lime).font(.caption2.bold()).padding(7)
                        .background(.black.opacity(0.66), in: Capsule()).padding(9)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if controls {
                    HStack(spacing: 0) {
                        Button { mirror.toggle() } label: {
                            Image(systemName: "arrow.left.and.right")
                                .foregroundStyle(mirror ? Color.lime : .white).frame(width: 44, height: 44)
                        }.accessibilityLabel("Mirror preview")
                        Button { grid.toggle() } label: {
                            Image(systemName: "grid").foregroundStyle(grid ? Color.lime : .white)
                                .frame(width: 44, height: 44)
                        }.accessibilityLabel("Toggle composition grid")
                    }.background(.black.opacity(0.66), in: Capsule()).padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct WiFiSetup: View {
    @ObservedObject var remote: Remote
    let test: () -> Void
    @AppStorage("cameraHost") private var host = ""
    @AppStorage("cameraFingerprint") private var pin = ""
    @State private var user = ""
    @State private var password = ""
    @State private var attempted = false
    private var fingerprint: String { pin.filter { !$0.isWhitespace } }
    var body: some View {
        Section {
            if attempted || remote.wifi {
                Text(remote.message).foregroundStyle(remote.ready ? Color.lime : .primary)
            }
            if remote.ready {
                Viewfinder(feed: remote.feed, controls: false)
                Button("Test focus for 4 seconds", action: test)
                Button("Disconnect", role: .destructive) { remote.disconnect("Wi-Fi disconnected.") }
            } else if remote.connecting {
                ProgressView()
                Button("Cancel", role: .destructive) { remote.disconnect("Connection cancelled.") }
            } else {
                Group {
                    TextField("Camera IP address", text: $host).keyboardType(.numbersAndPunctuation)
                    TextField("Camera username", text: $user)
                    SecureField("Camera password", text: $password)
                    TextField("SHA256 fingerprint", text: $pin, axis: .vertical)
                        .font(.subheadline.monospaced()).lineLimit(1...4)
                }.autocorrectionDisabled().textInputAutocapitalization(.never)
                Button {
                    attempted = true
                    remote.startWiFi(host: host.trimmingCharacters(in: .whitespacesAndNewlines),
                                     user: user, password: password, fingerprint: fingerprint)
                    password = ""
                } label: { Label("Start live view", systemImage: "viewfinder") }
                    .disabled(host.isEmpty || user.isEmpty || password.isEmpty || fingerprint.isEmpty)
            }
        } header: {
            Text("Sony remote shooting")
        } footer: {
            Text("The address and fingerprint stay on this iPhone. PosePaw does not save your password or preview images.")
        }
        Section("Connect an α7 V") {
            Text("1. Close Creators’ App. Connect the camera and iPhone to the same Wi-Fi, or join the camera’s Wi-Fi Direct network.")
            Text("2. Network → Cnct./Remote Sht. → Remote Shoot Setting → Still Img. Save Dest. → Camera Only.")
            Text("3. Under Remote Shoot Function, enable Remote Shooting. Use the camera’s IP and the username, password and fingerprint from Access Authen. Info.")
            Text("4. Exit camera menus, allow Local Network access and connect. Use AF-C with AF w/ Shutter on. Wi-Fi uses half-press focus.")
        }
    }
}
