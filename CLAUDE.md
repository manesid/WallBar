# WallBar - notes for Claude

macOS menu-bar wallpaper app (no Dock icon). Preview photos from free image sources, then set one as the wallpaper.
Single file: `main.swift` (AppKit status item + SwiftUI popover). Target macOS 13+, compiled with `swiftc -swift-version 5`.

**Start here:** read `HANDOFF.md` (current state, open items, how to test clicks). Update its State and Next before ending a session.

## Commands
- `./build.sh` - compile, install to `~/Applications/WallBar.app`, and restart the app. Always use it: replacing the
  bundle of a running copy leaves that copy unresponsive.
- Self-test (fetches and downloads one image from every keyless source, 3 tries each, prints timing and size):
  copy the binary somewhere first, e.g. `cp ~/Applications/WallBar.app/Contents/MacOS/WallBar /tmp/wbtest && /tmp/wbtest --selftest`.
  A `pkill -x WallBar` (build.sh runs one) kills any self-test running under the real name.
- `WallBar --show` opens the popover at launch (for screenshots and tests).
- Debug log: `~/Library/Logs/WallBar.log` (capped at 1 MB). It records next, setWallpaper, popover open and per-source failures.

## Layout of main.swift (top to bottom)
JSON helpers (`str/dict/arr/int`, `json`, `data`, `request`) -> `Provider` list (one closure per source, returns a `Pick`)
-> `commons()` helper -> `thumbnail()` / `download()` (size and landscape checks) -> `attempt()` -> `Model`
(state, prefetch queue, race, setWallpaper, prune, keys, login item) -> `PopoverView` -> `App` delegate -> `--selftest`.

## Rules learned the hard way
- Image quality floor: `minWidth()` = 85% of the display width. The landscape ratio must be 1.2-2.6. Sources that can't
  meet this were removed: Google Earth View (1800px), ESA Hubble/Webb (1920px).
- Shuffle races 4 sources and keeps the first good image. A single source retries 5 times. Two previews stay queued
  (`prefetch`). Changing the source or topic clears the queue.
- A repeat check runs before download: the last 500 image URLs are in UserDefaults `seen`. A live image (NOAA) gets a
  time-bucket query string so it isn't treated as a repeat.
- UserDefaults: never put an optional into `Any` (it bridges to NSNull and raises an exception that froze the popover). Use `String?` values.
- Menu-bar apps need a hidden Edit main menu, or Cmd+V does nothing in text fields (the API key dialog).
- The popover uses `ClickHostingView` (acceptsFirstMouse) and clears the first responder, so there is no focus ring on the gear.
- Storage: keep the 6 newest images plus anything in use (preview, queue, current, any screen's desktop). No URL cache.
- `screenPx` is read off the main thread, so update it on the main actor (`updateScreenPx()`) before loading.
- Unsplash terms: ping `download_location` only on set or save, and add UTM params to links. Never reuse another app's
  embedded API key.
- Sources ruled out: NASA APOD (returns a logo), Openverse (504s), The Met (410), Art Institute of Chicago / Reddit /
  Library of Congress (403), Pixabay (1280px max), National Gallery of Art (needs a 92 MB CSV index), Peapix (duplicates Bing).

## Adding a source
Add a `Provider(name:icon:needsKey:searchable:)` closure that returns `Pick(image:page:title:credit:)`. Use the
`str/dict/arr/int` helpers, and filter by size in the API response when it gives sizes (this saves downloads).
Verify it with `--selftest`. If it needs a key, add its name to `keyNames`.

## Git
- Public repo: github.com/manesid/WallBar (Sid's personal account). The repo-local identity is
  manesid <25284953+manesid@users.noreply.github.com>.
- The active `gh` account on this Mac is the work one, so push with the manesid token:
  `T=$(gh auth token -u manesid); git -c credential.helper= -c "credential.helper=!f() { echo username=manesid; echo password=$T; }; f" push`
- Commit or push only when Sid asks.
