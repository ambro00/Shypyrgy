# Changelog

## 1.5.0 — 2026-11-29

- Enable deletion of supported `/Library/LaunchAgents` and `/Library/LaunchDaemons` with macOS administrator authorization; stop loaded services before removing their plist.
- Group service leftovers by publisher/product instead of showing a separate cleanup card for each service label.
- Use a red Delete action so the permanent cleanup control is visible at the app-group level.

## 1.4.0 — 2026-11-29

- Show all likely leftovers in App Leftovers, including review-only macOS background records and system-wide items that cannot be safely removed.
- Add permanent deletion with a clear confirmation for concrete user-owned files; stop a loaded user LaunchAgent before deleting its registration.
- Add local cleanup history and rename the old Quarantine navigation to Cleanup History while preserving restore for items quarantined by older versions.
- Rename the main action to Delete and clarify which candidates cannot be removed from the current account.

## 1.3.0 — 2026-11-29

- Added English and Kyrgyz language controls to the sidebar and Settings, with Kyrgyz translations for the main navigation, overview, cleanup, quarantine, reports, and settings screens.

## 1.2.0 — 2026-11-29

- Renamed the app to Shypyrgy and updated its bundle identifier, icon, reports, and documentation.
- Replaced the rough header pattern with a glassy footer medallion based on the curled diamond in the supplied Kyrgyz reference.
- Kept the original Shypyrgy broom mark as the app identity, and fixed the macOS icon metadata.
- Rebuilt the Overview and sidebar around the Kyrgyz-inspired dashboard reference with adaptive dark and light themes.
- Added native vector tunduk branding, ram-horn motifs, corner ornaments, mountain and yurt illustration, and themed scan/status cards.
- Used the broom logo consistently in the app icon, sidebar, and scanning mark, with restrained turquoise and straw colors and subtle scan/list animation.
- Expanded the broom artwork to fill the app-icon canvas so it no longer appears as a small tile inside a gray Dock surround.
- Reworked the shared backdrop and panels as lighter glass surfaces, removed card outlines and the selected-tab mini logo, and simplified Kyrgyz decoration.
- Renamed the sidebar subtitle to “Mac App Cleanup.”
- Simplified the sidebar to Overview, App Leftovers, Quarantine, and Advanced.
- Limited the main cleanup flow to high-confidence leftovers and added one confirmed Clean up action per app group.
- Kept ambiguous findings in Advanced and marked identifier-only app family labels as guesses.
- Fixed BTM parsing so developer metadata no longer splits records, and removed publisher-only developer grouping records from findings. App ownership follows BTM bundle, parent, embedded-item, team, and publisher evidence.
- Preserved the previous Application Support location for existing scan and quarantine data.
