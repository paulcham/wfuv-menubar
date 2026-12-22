# WFUV Menu Bar

An unofficial Mac menu bar player for [WFUV 90.7](https://wfuv.org/), by Paul Chamberlain. It plays the live stream and shows the current artist and song next to your clock. There's also a [Windows version](#windows-version), by Mike Wiesemann.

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

## Build the Mac app yourself

You need Apple's Command Line Tools (`xcode-select --install`).

```
mac/scripts/build.sh
open mac/build
```

To build the app and the DMG together (needs macOS 14 and Python 3.11 or later):

```
mac/scripts/make-dmg.sh 1.0.0
```

To publish a new version, create a release with a tag such as `v1.0.1` and attach the DMG. Keep the file name `WFUV-Menu-Bar.dmg`, because the website's download button and the app's updater both look for it. The tag has to match the version you built.

## Windows version

WFUV Radio is a system tray player for Windows 10 and 11. It's a separate app with its own code and features, described in [its readme](windows/Readme.txt). The Spotify setup and invite links above work with it too. Like the Mac app, it checks for new versions once a day and installs one only when you click.

There's no download yet. To build it, open Windows PowerShell in the `windows` folder and run:

```
powershell -ExecutionPolicy Bypass -File build.ps1
```

This makes `WFUV.exe`, using the compiler that comes with .NET Framework 4.8.

To publish a new version, run the **Windows build** workflow from the repo's Actions tab and type a version number such as `1.0.0`. It builds and tests the app, then creates the release.

## What's where

| Path | What it is |
|---|---|
| `mac/Sources/WFUVMenuBar.swift` | The whole Mac app |
| `mac/Resources/` | App icon, app details, installer background |
| `mac/scripts/` | Build and DMG scripts |
| `windows/` | The Windows app and its build scripts |
| `docs/` | The website |

## Privacy

Neither app has analytics or a server of its own.

The Mac app connects to WFUV for the stream and song details. Once a day it asks GitHub whether there's a new version. If you use them, it also connects to Spotify, or to Apple's music search. Your Spotify sign-in is kept in your Mac's keychain.

The Windows app connects to WFUV, to GitHub once a day for updates, and to Spotify if you use it. It keeps your Spotify sign-in in a file encrypted for your Windows account.

## Not affiliated

This is a fan project. It isn't affiliated with or endorsed by WFUV, Fordham University, Spotify or Apple. If you love the station, [become a member or donate](https://wfuv.org/membership).

The website uses the Archivo typeface, licensed under the [SIL Open Font License](docs/fonts/OFL.txt).
