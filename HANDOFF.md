# WallBar handoff

Update **State** and **Next** before ending a session.

## State (2026-11-27)
- The app is built, installed in `~/Applications/WallBar.app` and running. GitHub: github.com/manesid/WallBar (public),
  `main` is pushed, including `CLAUDE.md` and this file.
- 15 sources: Bing Daily, Windows Spotlight, Wikipedia POTD, Commons Featured / Quality Images / Picture of the Year,
  NASA Images, Wallhaven, Cleveland Museum of Art, Rijksmuseum, Smithsonian (DEMO_KEY, so it is skipped in Shuffle
  without a key), NOAA Live Earth, Lorem Picsum, Unsplash (key), Pexels (key).
- Sid's Unsplash and Pexels keys are entered in the app (UserDefaults). There is no Smithsonian key yet.
- Verified this session: the self-test passes for all keyless sources except Smithsonian on an exhausted DEMO_KEY.
  These were checked with real clicks: buttons work after Set as Wallpaper, cmd+V works in the key dialog, there is no
  focus ring on the gear. Storage after restart is about 19 MB, 7 images.
- Fixed this session (see CLAUDE.md "Rules learned"): the frozen popover after Set (NSNull in UserDefaults), the
  unresponsive app after a rebuild, slow loading (race + queue), low-res images (quality floor), repeats (seen list),
  storage growth, paste in the key dialog, the focus ring.

## Next / open ideas (none requested yet)
- Add a LICENSE (e.g. MIT) if Sid wants others to reuse the code.
- Smithsonian: Sid can add a free api.data.gov key in ⚙ → API Keys (then it joins Shuffle).
- Cleveland Museum of Art images take ~35 s from their server. Consider dropping it from Shuffle or using a smaller
  image size.
- NASA Images often returns square or small images and needs several retries.
- The Wikimedia User-Agent policy asks for contact info in the UA. It is not added yet (needs Sid's OK to use an email or URL).
- API keys could move to the Keychain (they are free, low-value keys, so this is optional).
- National Gallery of Art (CC0, 4K IIIF) would need a pre-built landscape index from their 92 MB CSV.
- Not tested: Update All Desktops across Spaces, the auto-change timer firing, Launch at Login.

## How to test UI clicks (used this session)
Small helpers were compiled in a scratch dir and are not in the repo. They are easy to rebuild:
- Window lookup: `CGWindowListCopyWindowInfo`, filtered by owner "WallBar", gives the popover window id and bounds.
- Click: post `CGEvent` leftMouseDown/Up at screen points (Terminal has Accessibility permission).
- `screencapture -x -o -l <windowid> out.png` captures just the popover.
- Always check that the popover window still exists right before each click. It closes when another app takes focus,
  and a blind click lands on Sid's screen.
