# WFUV Menu Bar

An unofficial Mac menu bar player for [WFUV 90.7](https://wfuv.org/). It plays the live stream and shows the current artist and song next to your clock.

**[Website and download](https://paulcham.github.io/wfuv-menubar/)**

![The WFUV Menu Bar website, showing the app's menu](docs/share.png)

## Install

Needs macOS 13 or later. Works on Apple silicon and Intel Macs.

1. Download [WFUV-Menu-Bar.dmg](https://github.com/paulcham/wfuv-menubar/releases/latest/download/WFUV-Menu-Bar.dmg), open it, and drag the app to Applications.
2. Open the app. macOS blocks it because Apple hasn't checked it. Click **Done**.
3. Go to **System Settings > Privacy & Security**, scroll to Security, and click **Open Anyway**.

The app checks for new versions once a day. When there's one, its menu shows **Update to Version…**, which installs it.

## Saving to Spotify

Optional. The buttons for saving songs and albums and following artists need Spotify Premium and your own Client ID. [Setup steps](https://paulcham.github.io/wfuv-menubar/#spotify)

Spotify lets each Client ID serve up to five people. To share yours with a friend, add their name and Spotify email under **User Management** on your app's page at developer.spotify.com, then send them `https://paulcham.github.io/wfuv-menubar/?invite=YOUR_CLIENT_ID`.

## Build it yourself

You need Apple's Command Line Tools (`xcode-select --install`).

```
scripts/build.sh
open build
```

To build the app and the DMG together (needs macOS 14 and Python 3.11 or later):

```
scripts/make-dmg.sh 1.0.0
```

To publish a new version, create a release with a tag such as `v1.0.1` and attach the DMG. Keep the file name `WFUV-Menu-Bar.dmg`, because the website's download button and the app's updater both look for it. The tag has to match the version you built.

## What's where

| Path | What it is |
|---|---|
| `Sources/WFUVMenuBar.swift` | The whole app |
| `Resources/` | App icon, app details, installer background |
| `scripts/` | Build and DMG scripts |
| `docs/` | The website |

## Privacy

The app has no analytics and no server of its own. It connects to WFUV for the stream and song details. Once a day it asks GitHub whether there's a new version. If you use them, it also connects to Spotify, or to Apple's music search. Your Spotify sign-in is kept in your Mac's keychain.

## Not affiliated

This is a fan project. It isn't affiliated with or endorsed by WFUV, Fordham University, Spotify or Apple. If you love the station, [become a member or donate](https://wfuv.org/membership).

The website uses the Archivo typeface, licensed under the [SIL Open Font License](docs/fonts/OFL.txt).
