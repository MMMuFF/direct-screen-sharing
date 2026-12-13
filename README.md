![Mission Control showing the local Desktop beside the full-screen Direct Screen Sharing Space](docs/spaces.png)

# Direct Screen Sharing

Use a second Mac as a full-screen desktop over Thunderbolt. Keep your display, keyboard and mouse connected to the Mac in front of you.

**Apple silicon · macOS 14 or later · Thunderbolt cable**

**[Download Direct Screen Sharing](../../releases/latest/download/Direct-Screen-Sharing.zip)** · [Release notes](../../releases/latest)

Unzip the app and move it to Applications on both Macs. It creates a 5120 × 2880 Retina desktop that fits a 16:9 display.

## Set up once

1. Connect the Macs directly with the cable. Open the app on both Macs. Allow Local Network access if asked.
2. Choose **Main Mac** on the Mac with your keyboard and display. On the Mac you want to control, choose **Secondary Mac**.
3. On the Secondary Mac, allow **Screen Recording**, then **Accessibility** for keyboard and mouse control. Choose **View only instead** to skip control. If macOS offers **Quit & Reopen**, choose it. Setup resumes at the next step.
4. Click **Connect** on the Main Mac, then **Pair & Allow** on the Secondary Mac. Only approve a request you just started over a trusted cable.

For a Mac without a monitor, use a temporary display or Apple Screen Sharing in Standard mode for setup.

## After pairing

The app opens at login. When both apps are running and the cable is connected, the desktop opens automatically. Swipe between Spaces or press **Control-Command-F** to toggle full screen. The app remembers your choice.

If the cable disconnects, the app covers the remote screen and keeps its Space for up to two minutes while it reconnects.

- **Command-W** hides the window. Sharing stays active. Reopen it from the Dock or menu bar.
- **Command-Q** stops the app until you open it again or log in again. The pairing stays saved.
- Use the menu bar to **Pause** until you choose **Resume**, or turn off **Open at Login**.
- **Forget Mac** stops access and deletes this Mac’s pairing. Forget on both Macs before switching partners, changing roles or pairing again.

## Updates

Signed releases check GitHub about once an hour. Both Macs verify the update and wait until the remote desktop is out of view before restarting. The connection resumes automatically. Use **Check for Updates…** or turn off **Automatically Update** in the menu bar.

Coming from a preview? Quit the preview and replace it on both Macs once. If Keychain asks, check that **Direct Screen Sharing** is asking for its saved pairing and choose **Always Allow**. You may need to approve Screen Recording and Accessibility again on the Secondary Mac.

## If it doesn’t connect

Check **System Settings → Network → Thunderbolt Bridge** on both Macs. Wait for an IPv4 address. Check Local Network access, firewall prompts and **Login Items**. A USB-C charging cable or a display’s USB port may look identical but won’t create a Thunderbolt Bridge.

Both users must be signed in, with their login Keychains available. If the Secondary Mac asks for a permission again, use **Open System Settings** on that step.

<details>
<summary>Upgraded from a preview and a permission already looks enabled?</summary>

macOS can still be showing the preview’s permission. Quit the app on the Secondary Mac. In **System Settings → Privacy & Security**, select **Direct Screen Sharing** in the affected list and remove it with **−**. Reopen the app and approve the new request. Your saved pairing stays in place.

</details>

## Build from source

With recent Xcode Command Line Tools installed, run these commands inside the project folder.

```sh
make
make test
open build
```

The first build downloads a pinned, checksum-verified copy of [Sparkle](https://sparkle-project.org/). Local builds are ad hoc signed and keep automatic updates disabled. Run `make benchmark` to compare 100 synthetic 5K window moves with the earlier codec, or `make test-update` to test installation on a disposable app. See [publishing instructions](Release/README.md).

## Privacy and limits

Discovery advertises the Mac’s name, role, readiness, device category and public key on the bridge. Each Mac saves its private key, the paired public key, role and control setting in the local Keychain. Connections use Curve25519 and separate AES-GCM keys for video and input. Initial trust depends on your cable and approval. A displayed computer name is self-reported. Keep other devices off the bridge. Desktop pixels and input stay on the cable. The optional update check contacts GitHub. There are no accounts, analytics or cloud relays. The protocol has not undergone an independent security audit.

The app assumes the standard Thunderbolt interface `bridge0`. Its temporary 5120 × 2880 display uses an undocumented macOS API that may change. It can appear as an additional desktop on a Mac with another monitor. The app targets your display’s refresh rate up to 120 Hz. The display, both Macs and detailed motion can limit the frame rate. System shortcuts may stay local. Audio, shared clipboard, file transfer, native multi-touch gestures and control before login are outside this preview.

[MIT license](LICENSE)
