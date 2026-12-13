# Publishing a release

The app reads the signed `appcast.xml` attached to the latest stable GitHub Release. Each feed points at a versioned ZIP URL. Keep both files on every stable release. Use a prerelease for experiments.

## Maintainer setup

Use a Mac with Xcode, GitHub CLI, Infisical CLI and a Developer ID Application certificate with its private key in the login Keychain. Sign in to GitHub with release and workflow access. Sign in to Infisical and select the project's workspace. Keep the signing Mac private.

The production Infisical folder `/direct-screen-sharing` contains five values.

| Name | Source |
| --- | --- |
| `DSS_SIGNING_IDENTITY` | SHA-1 fingerprint of the Developer ID Application certificate on the signing Mac |
| `DSS_NOTARY_ISSUER` | App Store Connect issuer ID |
| `DSS_NOTARY_KEY_ID` | ID of the dedicated notarization key |
| `DSS_NOTARY_KEY_BASE64` | The Apple .p8 file encoded as a single base64 line |
| `DSS_SPARKLE_PRIVATE_KEY` | Base64 of the 32-byte Ed25519 seed corresponding to [PublicKey](PublicKey) |

Keep the certificate's private key in Keychain. The packaging script requests the five values at runtime after building and testing. It writes the Apple key to a private temporary directory for the submission and removes it on exit. GitHub Actions receives only the completed, signed files and uses its per-job token to publish them.

For an independent fork, generate a new update key pair with Sparkle's [key tools](https://sparkle-project.org/documentation/) and replace the public key before the first release. Keep a secure backup. Changing keys for an existing installation requires a planned migration. Preserve the bundle identifier and Apple signing team across routine updates.

## Release

1. Increase both version fields in [Info.plist](../Info.plist). Edit [Notes.md](Notes.md). Commit, push to `main` and fetch the existing release tags.
2. Run `make release` from the clean checkout. The command builds the committed revision, runs the tests, signs the app and its helpers, submits to Apple, staples the ticket, signs the ZIP and feed, verifies them and uploads a draft.
3. The command starts **Publish signed release** on GitHub Actions. Follow that run to completion. The workflow retests, verifies the draft against the exact commit and checks both signatures and the Apple ticket before making it latest. Failed checks leave the previous stable feed in place.

If a workflow is interrupted, rerun it for the same draft ID while the commit is still current. When a published build needs a fix, release a corrected version with a higher build number. Never replace the ZIP under an existing release. Clients reject downgrades.

## Local checks

`make test-update` runs a disposable app on the signed-in Mac. It uses a unique identifier, a temporary signing key and a loopback-only server. It checks that the app waits during use, relaunches with saved state and rejects modified downloads and downgrades. It also cuts a download short and simulates an unavailable server, then verifies that the next check can install the update. It never uses real pairing keys or release credentials.
