# Notes for coding agents

WFUV Menu Bar is an unofficial Mac menu bar player for WFUV 90.7. The repo also holds a separate Windows player written by Paul's friend Mike Wiesemann.

- `mac/`: the Mac app. `mac/Sources/WFUVMenuBar.swift` is the app and its Basic menu, `Panels.swift` the four designed looks, `SoundLevels.swift` the meter behind their movement.
- `windows/`: the Windows app. C# and WPF on .NET Framework 4.8, with no project file.
- `docs/`: the website, `docs/index.html`. GitHub Pages publishes this folder from `main`, so it has to stay at the top level.

Unless a section says Windows, these notes are about the Mac app. Latest releases when these notes were written: Mac v1.3.1, Windows 1.0.1 (`windows-v1.0.1`).

## Working with Paul

- Paul owns the project and tests every build on his Mac (Apple silicon). He sends screenshots of the menu, and they're the best way to check layout.
- Explain things in plain language. Give him exact commands to paste.
- Before giving him a DMG to publish, check that it holds the version and the change you expect. A stale build went out once.

## Building and releasing the Mac app

Build on a Mac with Apple's Command Line Tools:

```
mac/scripts/make-dmg.sh 1.3.2
```

This builds a universal app and `mac/build/WFUV-Menu-Bar.dmg`. The two `ld: warning ... missing arch 'x86_64'` lines are expected.

To release, Paul runs this from an up-to-date `main`:

```
mac/scripts/release.sh 1.3.2 "What changed."
```

It builds the DMG, checks it, opens it for Paul to test, and publishes only when he types the version. Agents shouldn't type that answer for him unless he says he has tested the build. The release is tagged `vX.Y.Z` and has to be marked latest, because Mac app 1.3.1 and earlier update from it. Keep the file name `WFUV-Menu-Bar.dmg`, because the app's updater and the website look for it. The updater takes the newest `vX.Y.Z` release that has the DMG and ignores Windows releases. It also checks the file's SHA-256 against the digest GitHub shows for it, and checks the version inside the app matches the tag.

Mac builds are made and tested on Paul's Mac. There's no GitHub workflow for them, because GitHub's free Mac runners often never became available. GitHub still builds and tests the Windows app.

## The looks

- There are five: Basic (the standard menu), City Dial (the default, Paul's choice), Pocket Radio, Hi-Fi Glass and Song Poster. People switch in the Basic menu's **Look** submenu or in a panel's settings.
- **Every look has the same features.** Paul asked for this. Save or follow, copy link and open stay visible for song, artist and album. Don't hide them until hover.
- `AppDelegate` does the work and fills `PanelModel`. The panels only draw it. Add a feature to the shared pieces in `Panels.swift` and to the Basic menu.
- No volume, mute or recently played. Paul decided against them.
- Don't use SwiftUI's `@State`. It's a macro in current SDKs and won't compile with the Command Line Tools alone.
- `SoundLevels` has to be attached before a stream starts, so it's attached in `connect()` for every look except Basic. It measures only while a panel is open. After switching from Basic mid-song, the movement is a stand-in until the next connection.

## The website

- It presents the Mac and Windows apps as equals. Paul asked for this. Anything one app gets, such as a download button, a demo or install steps, the other gets too.
- Both demos are drawn in HTML and work when clicked. The Windows one copies `windows/Player.xaml`, so change both together. The Mac one opens on City Dial and has all five looks: Basic is written out in `docs/index.html`, and `docs/mac-demo.js` and `docs/mac-demo.css` redraw the other four from `mac/Sources/Panels.swift` with the same measurements, so change those together too.
- Visitors on Windows see the Windows app first in each pair.
- The download buttons look up each app's newest release on GitHub when the page loads. The links written in `docs/index.html` are the fallback when GitHub doesn't answer. They don't need changing for each release, since an old copy updates itself.
- `docs/share.png` is the picture shown when someone shares the link. It's a 1200 by 630 screenshot of the top of the page.

## The Windows app

- Mike Wiesemann wrote it. Paul and Mike are both credited on the website and in the README.
- It can't be compiled on Paul's Mac. The **Windows build** workflow builds it and runs `windows/test.ps1` on every pull request that changes `windows/`. Those tests don't cover audio or a real Spotify approval.
- The code has to stay within C# 5, because `build.ps1` uses the compiler that ships with .NET Framework.
- To release, run that workflow by hand with a version number. It tags `windows-vX.Y.Z` and publishes `WFUV.exe`. The app's updater looks for that tag prefix and file name.
- Mac app 1.3.1 and earlier update from whichever release GitHub marks "latest", so the workflow never marks a Windows release that way. Later Mac versions don't depend on it.
- Both apps handle `wfuv-menubar://callback` for Spotify sign-in, so one Client ID setup covers both. Change them together.
- It has no backup stream or automatic reconnect.

## Decisions to keep

- **Never start playing on launch,** including after installs and updates. Paul asked for this.
- **Unofficial:** the app and site say it isn't affiliated with WFUV, Fordham, Spotify or Apple, and don't use WFUV's logo. The menu bar "WFUV" lettering is drawn in code.
- **No Spotify Client ID in the repo.** Spotify development mode allows five users per Client ID, so each person enters their own. Invite links, which passed a Client ID to a friend, were removed in December 2026. Paul decided against them.
- **No Apple Developer membership yet.** So people use "Open Anyway" on first install, and macOS asks for a password after updates if Spotify is connected (keychain). Apple Music saving would also need the membership.
- **Row buttons are one drawn set** (`RowIcon`): same 18-point grid, line weight and label color, green only for done states. The website's demo menu uses the same shapes, so change both together.
- **Streams:** the 128k MP3 stream first, the 64k AAC+ stream as backup, both listed on wfuv.org/listen. Song details come from `wfuv.org/playlist/now-playing`, polled no faster than WFUV's 15-second cache window.

## Open items

- **Waiting on WFUV.** Paul asked them through their contact form whether sharing the app is OK, and offered to link it, hand it over or keep it private. Don't promote the app until they reply.
- **Stream drops:** v1.2.3 reconnects after about 4 seconds of silence and logs each reconnect. If drops come back, ask Paul to run:
  `log show --last 1d --style compact --predicate 'subsystem == "io.github.paulcham.wfuv-menubar"'`
- **Intel Macs:** the Intel half of the app has never been run.
- **Updater uses `hdiutil`,** which Apple has started deprecating. If it stops working, updates fall back to the download page.
- **Idea set aside:** Apple Music saving.
