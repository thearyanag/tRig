# tRig macOS disk image

Run `./script/build_tdlib.sh` once for the host architecture. From a machine
with Python 3 and the app's build tools, run `./script/package_dmg.sh` after
setting up the release Telegram credentials below. The packager builds the Swift
app and Rust helper and assembles a fresh bundle. It leaves the running
development app alone.

## Telegram release configuration

Register tRig through [Telegram API development tools](https://my.telegram.org).
Store the dedicated app credentials in a private file outside the repository at
`~/Library/Application Support/com.aryan.TradingWorkspace/telegram-release.json`,
or set `TRIG_TELEGRAM_RELEASE_CONFIG` to the absolute path of a private file
supplied by the release environment. The file uses these fields:

```json
{ "api_id": 12345, "api_hash": "<32 hex characters>" }
```

The release build validates the file and compiles the two fields into the
executable before signing. A fresh install can open **Settings → Connect Telegram**
and sign in via QR or phone. Treat the compiled credentials as extractable and
keep their source file private. Telegram user sessions and database keys are
created on the receiving Mac. A release uses a separate session from the
development build and retains it across releases that use the same app ID.

## Signing and review image

The packager signs the helper and TDLib before signing the app with Developer ID,
a secure timestamp, and Hardened Runtime. If the keychain has multiple eligible
identities, set `TRIG_DEVELOPER_ID` to the chosen identity. The script creates
`dist/tRig-<version>-mac-<arch>-review.dmg`, verifies the signature, and checks
that the disk image mounts with the app and an Applications shortcut.

The image targets macOS 14 or later. The local arm64 build is for Apple silicon.
Provider configuration, account sessions, and local databases stay outside the
bundle in Application Support.

## In-app updates

Release builds include Sparkle 2.10.1. The app menu has **Check for Updates…**,
and **Settings → Updates** controls automatic checks and background installation.
Downloaded updates install on quit. An explicit update-and-relaunch waits for
an active wallet authorization, wallet save or submission, or research reply to
finish. Development builds show the settings with update checks disabled.

The public configuration is in
`Sources/TradingWorkspace/Resources/UpdateConfig.plist`. The private Ed25519 key
stays in the maintainer's login Keychain under the Sparkle account
`com.aryan.TradingWorkspace.updates`. Keep that key available for future releases.
The framework and its nested installer helpers are copied into the app and
signed with the app's Developer ID identity.

After notarizing and stapling a final DMG, publish it with its signed appcast:

```bash
./script/publish_release.sh /absolute/path/to/tRig-0.1.7-mac-arm64.dmg /absolute/path/to/notes.md
```

Use `--prepare-only` as the third argument to validate the bundle and generate
`dist/updates/v<version>/appcast.xml` locally. The publisher signs the final
archive and feed with Sparkle's tools, embeds the release notes, and uploads the
DMG and `appcast.xml` together to a draft, then publishes the complete production
release and marks it Latest.
The app checks the stable HTTPS feed at
`https://github.com/thearyanag/tRig/releases/latest/download/appcast.xml`.

Users of v0.1.6 and earlier install the first Sparkle-enabled DMG manually.
Subsequent updates replace the app bundle, including its embedded helpers.

## AI Research

The DMG includes a signed Node runtime, the research host, and ACPX. In
**Settings → AI Providers**, check a provider CLI already installed and signed
in on that Mac. Select it in the Research bar in Markets. tRig finds the CLI
and uses its existing login. The conversation is saved in Application Support
and restored when the app reopens.

For release QA, copy tRig from the mounted DMG into a clean macOS account
with a signed-in provider CLI. Check provider detection, ask about the open
market using `get_market_overview`, and reopen the app to verify the saved
conversation. Use an account without a tRig development service or a separate
Node installation to verify that the app starts the bundled runtime.

## Portfolio Pulse

Open **Edit Widgets** on the desktop or in Notification Center and add the
medium **Portfolio Pulse** widget from Trading Workspace. Click the widget
to open Portfolio. It displays the latest snapshot saved by the app.

The signed app and its sandboxed WidgetKit extension share an App Group
derived from the signing certificate's Team ID. The group holds only the
widget summary. The app handles provider refresh and account sessions. Today's
move is the balance change across comparable portfolio history since local
midnight. Top unrealized uses the holding with the largest absolute unrealized
P&L. Missing or incomparable history shows an unavailable state.

For local widget verification, set `TRIG_WIDGET_SIGN_IDENTITY` to a Developer ID
Application identity before running `./script/build_and_run.sh --verify`.

A review image is signed but has no Apple notarization ticket. Before sending a
release to testers, confirm permission to redistribute any bundled vendor code,
then submit the signed disk image to Apple's notary service. After acceptance,
staple and validate the ticket and verify Gatekeeper on a clean Mac. Use the
stapled file for the handoff.
