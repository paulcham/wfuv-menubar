# WFUV Menu Bar

An unofficial Mac menu bar player for [WFUV 90.7](https://wfuv.org/), by Paul Chamberlain. It plays the live stream and shows the current artist and song next to your clock. There's also a [Windows version](#windows-version), by Mike Wiesemann.

**[Website and download](https://paulcham.github.io/wfuv-menubar/)**

![The Mac app's City Dial look and the Windows app's player, side by side](docs/share.png)

## Install

Needs macOS 13 or later. Works on Apple silicon and Intel Macs.

1. Download the app from [the website](https://paulcham.github.io/wfuv-menubar/), open the file, and drag the app to Applications.
2. Open the app. macOS blocks it because Apple hasn't checked it. Click **Done**.
3. Go to **System Settings > Privacy & Security**, scroll to Security, and click **Open Anyway**.

The app checks for new versions once a day. When there's one, a dot appears on the settings icon. Open settings and click **Update to Version…** to install it. In the Basic look, it's in the menu.

## Looks

The app opens as City Dial, an FM dial with a New York skyline. The other looks are Pocket Radio, Hi-Fi Glass, Song Poster and Basic, a standard Mac menu. They all do the same things. To switch, click the settings icon, or choose **Look** in the Basic menu.

## Saving to Spotify

Optional. The buttons for saving songs and albums and following artists need Spotify Premium and your own Client ID. [Setup steps](https://paulcham.github.io/wfuv-menubar/#spotify)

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

To publish a new version, get the latest `main`, sign in to the [GitHub command line tool](https://cli.github.com) and run this with the new version number and a note about what changed:

```
mac/scripts/release.sh 1.0.1 "Fixes the volume slider."
```

It builds and checks the DMG, then opens it for you to install and test. It publishes only after you type the version number again. The website and the app's updater find the new release themselves.

## Windows version

WFUV Radio is a system tray player for Windows 10 and 11. It's a separate app with its own code and features, described in [its readme](windows/Readme.txt). The Spotify setup above works with it too. Like the Mac app, it checks for new versions once a day and installs one only when you click.

Download it from [the website](https://paulcham.github.io/wfuv-menubar/). To build it yourself, open Windows PowerShell in the `windows` folder and run:

```
powershell -ExecutionPolicy Bypass -File build.ps1
```

This makes `WFUV.exe`, using the compiler that comes with .NET Framework 4.8.

To publish a new version, run the **Windows build** workflow from the repo's Actions tab and type a version number such as `1.0.0`. It builds and tests the app, then creates the release. The website and the app's updater find it themselves.

## What's where

| Path | What it is |
|---|---|
| `mac/Sources/WFUVMenuBar.swift` | The Mac app: playback, Spotify, updates and the Basic menu |
| `mac/Sources/Panels.swift` | The four designed looks and their settings |
| `mac/Sources/SoundLevels.swift` | Measures the music so the looks can move with it |
| `mac/Resources/` | App icon, app details, fonts, installer background |
| `mac/scripts/` | Build and DMG scripts |
| `windows/` | The Windows app and its build scripts |
| `docs/` | The website |

## Privacy

Neither app has analytics or a server of its own.

The Mac app connects to WFUV for the stream and song details. Once a day it asks GitHub whether there's a new version. If you use them, it also connects to Spotify, or to Apple's music search. Your Spotify sign-in is kept in your Mac's keychain.

The Windows app connects to WFUV, to GitHub once a day for updates, and to Spotify if you use it. It keeps your Spotify sign-in in a file encrypted for your Windows account.

## Not affiliated

This is a fan project. It isn't affiliated with or endorsed by WFUV, Fordham University, Spotify or Apple. If you love the station, [become a member or donate](https://wfuv.org/membership).

The website uses the Archivo typeface, licensed under the [SIL Open Font License](docs/fonts/OFL.txt). The Mac app and its demo on the website use Bricolage Grotesque, Hanken Grotesk, Jost, League Gothic and Bowlby One under the same license. There's a copy of each license beside the fonts, in [`mac/Resources/Fonts`](mac/Resources/Fonts) and [`docs/fonts`](docs/fonts).
