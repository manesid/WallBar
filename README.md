# WallBar

A macOS menu-bar wallpaper app. Preview photos from free image sources, then set the one you like on every screen.

- Preview first: **Next** (⌘N) loads a preview; **Set as Wallpaper** (Return) applies it.
- Sources: Bing Daily, Windows Spotlight, Wikipedia Picture of the Day, Wikimedia Commons (Featured, Quality Images, Picture of the Year), NASA Images, Wallhaven, Cleveland Museum of Art, Rijksmuseum, Smithsonian, NOAA Live Earth, Lorem Picsum, plus Unsplash and Pexels with your own free API key.
- Topics (Nature, Mountains, Ocean, Space, ...) for sources that support search.
- Shuffle races several sources at once and keeps two previews preloaded, so Next is usually instant.
- Only sharp images: anything narrower than 85% of your display is skipped.
- Auto-change schedule, Update All Desktops (Spaces), Save to a folder you choose, Launch at Login.

## Build

Requires macOS 13+ and the Xcode command line tools.

```sh
./build.sh                                              # builds, installs to ~/Applications, restarts the app
~/Applications/WallBar.app/Contents/MacOS/WallBar --selftest   # fetches one image from every keyless source
```

## API keys

Unsplash (Access Key from unsplash.com/developers), Pexels (pexels.com/api) and Smithsonian (api.data.gov) keys go in the popover's ⚙ → API Keys. Keys are stored locally in the app's preferences, never in this repo.

Images come from their respective providers and remain under their own licenses; the photo page link in the app shows the credit and terms for each image.
