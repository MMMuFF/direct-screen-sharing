# Direct Screen Sharing

Use a second Mac as a full-screen desktop over a Thunderbolt cable. Keep your display, keyboard, and mouse connected to the Mac in front of you.

**Early preview for Apple silicon.** The app creates a 5K Retina desktop on the other Mac. It works best with a 16:9 display. It targets 60 Hz, and the actual frame rate depends on how much of the screen changes.

## Get started

1. Connect the two Macs directly with a **Thunderbolt cable**. Leave your monitor where it is.
2. Open Direct Screen Sharing on both Macs. Allow Local Network access on both.
3. On the Mac you want to **control**, choose **Sharing Permissions**. Allow Screen Recording for video and Accessibility for keyboard and mouse. Reopen the app if macOS asks.
4. On the Mac in front of you, choose **Connect** under the other Mac’s name.
5. Compare the six digits on both screens. If they match, choose **Allow** on the Mac sharing its screen. Clear the keyboard and mouse checkbox for view-only access.

The viewer opens full screen. Swipe between Spaces as usual. **Control-Command-F** toggles full screen, **Command-W** disconnects, and **Command-Q** quits locally.

For a headless Mac, use a temporary monitor or Apple Screen Sharing in Standard mode for first setup. **Allow reconnects until I quit** lets the same two running apps reconnect without another prompt. Quit either app to invalidate the pairing. Choose **Forget Trusted Mac** on the sharing Mac to revoke access.

## Install from source

On an Apple silicon Mac with macOS 14 or later and recent Xcode Command Line Tools, download the source and run these commands inside the project folder.

```sh
make
make test
open "build/Direct Screen Sharing.app"
```

Copy the same app to both Macs. The local build is ad hoc signed. Rebuilding can require new permissions.

## If the other Mac doesn’t appear

Check **System Settings → Network → Thunderbolt Bridge** on both Macs. Wait for an IPv4 address. Check **Privacy & Security → Local Network** and any firewall prompts. A USB-C charging cable or a display’s USB port may look identical but won’t create a Thunderbolt Bridge.

## Privacy and limits

Discovery advertises the Mac’s computer name, device category, and a temporary public key on the bridge. Pairing uses Curve25519 and a number you compare on both Macs. Video and input use separate AES-GCM keys. The app has no account, analytics, cloud relay, or permanent pairing file. Use a direct cable between Macs you trust. The protocol has not undergone an independent security audit.

The app assumes the standard Thunderbolt interface `bridge0`. It creates a temporary 5120 × 2880 display using an undocumented macOS API that may change. On a Mac with another monitor, it can appear as an additional desktop. Full-screen video and highly detailed motion can be slower. System shortcuts may stay local. Audio, file transfer, shared clipboard, unattended login, and native multi-touch gestures are outside this preview.

[MIT license](LICENSE)
