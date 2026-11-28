# Shypyrgy — Mac App Cleanup

Shypyrgy is a native macOS app that helps you find background helpers and support folders left behind after an app is removed. The dark forest and turquoise interface uses native vector tunduk and ram-horn motifs, a minimal mountain-and-yurt illustration, and warm gold details inspired by Kyrgyz felt ornament.

## App preview

![Shypyrgy dashboard preview](docs/images/dashboard-preview.png)

## Downloads

Latest release: [Shypyrgy 1.5.0](https://github.com/ambro00/Shypyrgy/releases/tag/v1.5.0). Download the [DMG](https://github.com/ambro00/Shypyrgy/releases/download/v1.5.0/Shypyrgy.dmg) or [ZIP app](https://github.com/ambro00/Shypyrgy/releases/download/v1.5.0/Shypyrgy.zip).

## Use it

Open **Shypyrgy.app**, choose **Overview**, then select **Scan for leftovers**. **App Leftovers** groups likely candidates by app. User-owned files and supported `/Library/LaunchAgents` or `/Library/LaunchDaemons` entries have a **Delete** action. Each deletion requires confirmation; system services also request macOS administrator authorization and are stopped before their plist is removed. macOS records without a deletable file and other protected system items remain review-only. Deletion is permanent. The **Cleanup History** page records removed paths; items quarantined by older versions remain restorable there.

To change the interface language, open **Advanced → Settings → Language** and choose **English** or **Кыргызча**.

## Install

Download `Shypyrgy.zip`, expand it, then move `Shypyrgy.app` to Applications. The app is universal (`arm64` and `x86_64`) and targets macOS 13 or later. This build is ad-hoc signed and is not notarized. Gatekeeper may require approval to open it; see **Signing and notarization** below.

## Current capabilities

- Dynamic inventory of `.app` bundles in standard Applications folders.
- LaunchAgent and LaunchDaemon plist inspection, with separate statuses for malformed, unresolved, protected, and likely leftover entries.
- Best-effort `sfltool dumpbtm` diagnostics with an 8-second timeout; Shypyrgy never writes to the BTM database.
- App matching by BTM bundle, parent, embedded-item, and signed team identifiers, then executable path and unique signing publisher/product name as fallback. BTM fields are parsed by exact field names so developer metadata stays attached to its record.
- Narrow support/cache folder discovery only when corroborated by a missing app's background helper registration. It does not scan personal documents.
- Simple Overview, App Leftovers, Cleanup History, and Advanced navigation. Likely candidates from Advanced also appear under App Leftovers; items without a removable file are marked review-only.
- App-group cleanup permanently deletes eligible user files after confirmation. Loaded LaunchAgents and supported system LaunchAgents/LaunchDaemons are stopped first; `/Library` services request administrator authorization. Deleted paths and timestamps are recorded locally; deleted content cannot be restored by Shypyrgy.
- Existing items from the former Quarantine feature remain available for restore from Cleanup History.
- Local JSON and HTML audit reports. No analytics, network calls, or uploads.

## Scope and limitations

Login item enumeration, broad system-extension inventory, and privileged helper installation are not implemented. BTM output varies by macOS version and the BTM database is never modified. The scanner only shows a publisher-based parent match when the signed app product name uniquely matches that publisher; otherwise it marks a possible family as a guess in Advanced. Only standard `/Library` launch service plist files are eligible for administrator-authorized removal; other system-wide items remain review-only. Permanent deletion cannot be undone, so inspect each app group before confirming.

## Build from source

Open `Shypyrgy/Shypyrgy.xcodeproj` in Xcode, or run:

```sh
xcodebuild -project Shypyrgy/Shypyrgy.xcodeproj -scheme Shypyrgy -configuration Release -destination 'generic/platform=macOS' ARCHS='arm64 x86_64' CODE_SIGN_IDENTITY='-' build
```

The project is generated from `Shypyrgy/project.yml` with XcodeGen. It sets the deployment target to macOS 13.0 and builds both architectures.

## Signing and notarization

- **Ad-hoc signing** (used for this package) applies a local signature but does not identify a developer and typically does not pass Gatekeeper as a downloaded app.
- **Developer ID signing** requires an Apple Developer Program Developer ID Application certificate. The developer signs with hardened runtime and a secure timestamp, then verifies the signature.
- **Notarization** submits the Developer ID signed app to Apple, waits for acceptance, staples the ticket, and verifies it. This build has not been notarized.

## Local data

Scan history, cleanup history, and legacy quarantine manifests remain in the existing `~/Library/Application Support/MacCleanup` folder so an upgrade from the earlier app can retain them. Reports are saved there as well.
