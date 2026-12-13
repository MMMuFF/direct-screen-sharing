![Mission Control showing the local Desktop beside the full-screen Direct Screen Sharing Space](docs/spaces.png)

# Direct Screen Sharing

Use a second Mac as a full-screen desktop over Thunderbolt. Keep your display, keyboard and mouse connected to the Mac in front of you.

**Preview for Apple silicon Macs running macOS 14 or later.** The app creates a 5K Retina desktop and targets 60 Hz. It works best on a 16:9 display.

## Set up once

1. Connect both Macs directly with a Thunderbolt cable. Put the same version of Direct Screen Sharing in Applications on both Macs and open it. Allow Local Network access if asked.
2. Choose **Main Mac** on the Mac with your keyboard and display. On the Mac you want to control, choose **Secondary Mac**.
3. On the Secondary Mac, allow **Screen Recording**, then **Accessibility** for keyboard and mouse control. Choose **View only instead** to skip control. If macOS offers **Quit & Reopen**, choose it. Setup resumes at the next step.
4. Click **Connect** on the Main Mac, then **Pair & Allow** on the Secondary Mac. Only approve a request you just started over a trusted cable.

For a Mac without a monitor, use a temporary display or Apple Screen Sharing in Standard mode for setup.

## After pairing

The app opens at login. When both apps are running and the cable is connected, the desktop opens automatically. Swipe between Spaces or press **Control-Command-F** to toggle full screen.

- **Command-W** hides the window. Sharing stays active. Reopen it from the Dock or menu bar.
- **Command-Q** stops the app until you open it again or log in again. The pairing stays saved.
- Use the menu bar to **Pause** until you choose **Resume**, or turn off **Open at Login**.
- **Forget Mac** stops access and deletes this Mac’s pairing. Forget on both Macs before switching partners, changing roles or pairing again.

## If it doesn’t connect

Check **System Settings → Network → Thunderbolt Bridge** on both Macs. Wait for an IPv4 address. Check Local Network access, firewall prompts and **Login Items**. A USB-C charging cable or a display’s USB port may look identical but won’t create a Thunderbolt Bridge.

If the Secondary Mac asks for a permission again, use **Open System Settings** on that step. Both users must be signed in, with their login Keychains available.

## Build from source

With recent Xcode Command Line Tools installed, run these commands inside the project folder.

```sh
make
make test
open build
```

Copy **Direct Screen Sharing.app** from the build folder into Applications on both Macs before you open it. Preview builds are ad hoc signed and lack Apple notarization. macOS may block downloaded builds or ask for permissions again after an update.

## Privacy and limits

Discovery advertises the Mac’s name, role, readiness, device category and public key on the bridge. Each Mac saves its private key, the paired public key, role and control setting in the local Keychain. Connections use Curve25519 and separate AES-GCM keys for video and input. Initial trust depends on your cable and approval. A displayed computer name is self-reported. Keep other devices off the bridge. There are no accounts, analytics or cloud relays. The protocol has not undergone an independent security audit.

The app assumes the standard Thunderbolt interface `bridge0`. Its temporary 5120 × 2880 display uses an undocumented macOS API that may change. It can appear as an additional desktop on a Mac with another monitor. Detailed motion can lower the frame rate. System shortcuts may stay local. Audio, shared clipboard, file transfer, native multi-touch gestures and control before login are outside this preview.

[MIT license](LICENSE)
