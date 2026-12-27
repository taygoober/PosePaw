<img src="App/Assets.xcassets/AppIcon.appiconset/Icon.png" width="92" alt="PosePaw pawprint">

# PosePaw

A hands-free iPhone timer for self-portraits with Sony Alpha cameras. Frame your shot with **Wi-Fi live view**, or use the simpler Bluetooth timer. Set the phone down and let PosePaw send focus and shutter commands. Photos stay on the camera card.

[Download the unsigned IPA](https://github.com/taygoober/PosePaw/releases/latest/download/PosePaw-unsigned.ipa) · [Releases and checksums](https://github.com/taygoober/PosePaw/releases) · [Builds](https://github.com/taygoober/PosePaw/actions/workflows/build-ios.yml)

**Experimental camera support.** Designed for the α7 V (ILCE-7M5). The Wi-Fi protocol library has been tested by its authors on the α6700. Pairing, live view, shutter response and tracking have not been verified on a physical α7 V. The camera and lens control AF and subject recognition. This is an independent project with no affiliation with Sony.

## Wi-Fi live view

Install the unsigned IPA with your sideloading tool on iOS 17 or later. Close Creators’ App, disconnect any existing Bluetooth remote in PosePaw and leave the camera in stills mode.

1. Connect the camera and iPhone to the same local Wi-Fi network. Alternatively, join the network shown under **Network → Cnct./Remote Sht. → Remote Shoot Function → Wi-Fi Direct Info.** on the camera. The network password is used only to join Wi-Fi in iOS Settings.
2. Insert a writable memory card. On the camera choose **Network → Cnct./Remote Sht. → Remote Shoot Setting → Still Img. Save Dest. → Camera Only**. PosePaw refuses the Wi-Fi session if it cannot verify that setting. It does not import photos.
3. Turn on **Remote Shoot Function → Remote Shooting**. Note the camera’s local IPv4 address. With Wi-Fi Direct, check the **Router** field under Settings → Wi-Fi → ⓘ on the iPhone. On a shared network, use the address assigned to the camera, not the router.
4. On the camera open **Network → Network Option → Access Authen. Info**. In PosePaw choose **Camera → Wi-Fi live view**. Enter the camera address, access username, password and SHA256 fingerprint exactly as displayed. Exit camera menus, choose **Start live view**, allow Local Network access and wait for an image. If the permission prompt interrupts the first attempt, reconnect.
5. Use **AF-C**, **AF w/ Shutter → On** and a Tracking focus area. Run the four-second focus test and check the camera display. Wi-Fi uses a half-press. The AF-ON option applies only to Bluetooth.
6. Tap **Done** to frame the shot. Use the mirror and grid controls in the viewfinder. They change only the preview. The image stays visible during the countdown in all four modes. Keep the app open and your phone unlocked. The camera may pause its feed during an exposure.

**Connection details.** Wi-Fi live view uses an authenticated SSH connection to the camera for both PTP/IP commands and the live JPEG stream. PosePaw verifies the camera fingerprint before sending the password. It accepts private or link-local IPv4 addresses. Only the IP address and fingerprint are remembered for the next connection. The app does not save credentials or preview frames to disk. A fingerprint mismatch means you should recheck the device and address.

**If the stream stops**, stale frames disappear after two seconds. A broken connection ends the session. PosePaw attempts to release held buttons if the control channel is still available. Check the camera before reconnecting. If your firmware does not offer a compatible stream, disconnect and try Bluetooth.

## Try a portrait over Bluetooth

1. Install the unsigned IPA with your usual iOS sideloading tool, which must sign it for your device. Requires iOS 17 or later. You can try **Rehearse without camera** first.
2. On the camera, select stills, **Single Shooting**, **AF-C**, **AF w/ Shutter → On** and **Tracking: Spot M**. Disable the camera self-timer. Place the tracking spot where your face or mask will be. For a costume, try a high-contrast detail near an eye instead of relying on human eye detection.
3. Close Creators’ App and disconnect any other remote. On the camera open **Network → Bluetooth**, enable **Bluetooth Function** and **Bluetooth Rmt Ctrl**, then choose **Pairing**. In PosePaw tap **Connect camera → Scan for cameras**. Choose your camera and accept any prompts on both devices. Exit the camera menu.
4. Tap **Test focus for 4 seconds**. Watch the focus frame on the camera while moving a subject through the spot. The test only sends focus commands. If half-press doesn't work, try assigning **Tracking On + AF On** to the camera's AF-ON button, disable **AF w/ Shutter** for back-button focus and select **AF-ON** in the app. Repeat the test.
5. For an easy first shoot, try **Series**, 15 s start delay, 2 s focus lead, 5 shots, 5 s apart, hold focus off. Tap Start and leave the phone unlocked with PosePaw visible. At 13 s the app requests focus. At 15 s it presses the shutter. It releases both, then repeats the focus and shutter steps for shots at 20, 25, 30 and 35 seconds. Review focus in camera playback.

## Shooting modes

<img src="Docs/Series.png" width="285" alt="PosePaw Series mode in the iPhone simulator with a 15 second delay and five shots at five second intervals">

| Mode | Camera drive | What the phone sends |
| --- | --- | --- |
| Timer | Single Shooting | One delayed shutter press |
| Series | Single Shooting | 2–30 separate presses at a set interval |
| Pose sets | Single Shooting | 2–15 sets of 2–30 presses with an adjustable break between sets |
| Burst | Continuous Shooting | One 0.5–5 s shutter hold. Frame rate and actual frame count depend on the camera |

- **Focus lead** is included in the delay. Increase it to give the lens more time. Lead ranges from 1–5 s. Delays and intervals automatically leave at least one extra second.
- **Shot interval** is measured between shutter presses. A pose break replaces one interval between sets. Allow time for long exposures, flash recycling and card writes.
- **Hold focus between shots** keeps the chosen focus command pressed throughout each set. Leave it off to acquire a new subject for every shot. Focus is always released between sets.
- **Spoken countdown** uses the iPhone's speech synthesizer. Check volume and audio routing with a rehearsal before stepping away. The app keeps the screen awake during a run. Switching apps or locking the phone interrupts the sequence.
- Bluetooth reports, when available, are hints. A shutter signal or a completed command does not prove a photo was saved or in focus. Bluetooth has no image preview. Neither mode changes camera settings.

## If something goes wrong

- If the camera is missing, check Bluetooth permission in iPhone Settings, re-open camera pairing and use **Show other named devices** for a renamed camera. Select only your own device.
- If the connection drops, check the shutter and focus on the camera before retrying. Stop requests send release commands when connected. A broken connection can prevent delivery. A new connection sends release commands before enabling shooting.
- If several images are taken per press, switch back to Single Shooting. If shots are missed, lengthen the spacing, verify focus with the test and check camera power saving.
- If timing is interrupted, the sequence stops instead of rapidly sending overdue commands. The app does not wait for focus confirmation before firing.

## Build and verification

On an Apple silicon Mac with Xcode 16.4+ and Go 1.26+, run `bash Camera/build.sh iphoneos` from the repository root before opening `PosePaw.xcodeproj`. For an arm64 simulator use `bash Camera/build.sh iphonesimulator`. Choose a signing team for a physical device. No Apple signing secret is required for the unsigned build.

The Wi-Fi bridge uses [alpha2go](https://github.com/Knallli/alpha2go/tree/v0.3.0) and Go SSH support. See [third-party notices](App/Notices.txt). Run `(cd Camera && go test ./...)` for the simulated camera, JPEG stream, shutter release and storage checks. The simulated camera runs on loopback. Physical Wi-Fi compatibility requires a device test.

**Build iOS IPA** runs on the standard GitHub-hosted macOS 15 runner for main pushes, manual dispatches and version tags. It runs the Swift timing checks, builds the arm64 app, checks its package and uploads an unsigned IPA and SHA-256 checksum. A tag such as `v1.0.0` also creates a GitHub Release. **iPhone simulator check** is an on-demand workflow that launches each mode and captures screenshots. A simulator cannot establish camera compatibility.

Run the scheduler tests directly on macOS with

```sh
xcrun swiftc -swift-version 5 -parse-as-library App/Sequence.swift Tests/Check.swift -o /tmp/posepaw-check
/tmp/posepaw-check
```

## References

Sony lists the α7 V in [Camera Remote Command](https://support.d-imaging.sony.co.jp/app/cameraremotecommand/en/index.html). See [Remote Shoot Function](https://helpguide.sony.net/ilc/2540/v1/en/contents/0903_pc_remote_function.html), [image destination](https://helpguide.sony.net/ilc/2540/v1/en/contents/201h_remote_shoot_setting.html) and the community [PTP/IP protocol notes](https://github.com/Knallli/alpha2go/blob/v0.3.0/docs/protocol.md).

Sony's α7 V guides cover [Bluetooth pairing](https://helpguide.sony.net/ilc/2540/v1/en/contents/0706_bluetooth_remote.html), [AF w/ Shutter](https://helpguide.sony.net/ilc/2540/v1/en/contents/0405_shutter_button_af.html) and [starting tracking](https://helpguide.sony.net/ilc/2540/v1/en/contents/0405P_tracking_af.html). The [remote AF-ON guide](https://helpguide.sony.net/ilc/1820/v1/en/contents/TP0002240390.html) describes custom button assignments. For Bluetooth packet values and feedback see [Sony Camera BLE Remote](https://github.com/arsya/sony_camera_ble_remote), [sony_remote_ble](https://github.com/smazurov/sony_remote_ble) and [AlphaRemote](https://github.com/Staacks/alpharemote).
