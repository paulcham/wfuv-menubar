# Notes for coding agents

WFUV Menu Bar is an unofficial Mac menu bar player for WFUV 90.7. The repo also holds a separate Windows player written by a friend of Paul's.

- `mac/`: the Mac app. All of its code is `mac/Sources/WFUVMenuBar.swift`.
- `windows/`: the Windows app. C# and WPF on .NET Framework 4.8, with no project file.
- `docs/`: the website, `docs/index.html`. GitHub Pages publishes this folder from `main`, so it has to stay at the top level.

Unless a section says Windows, these notes are about the Mac app. Latest Mac release when these notes were written: v1.3.1.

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

To release, create a GitHub release with the tag `vX.Y.Z` matching the version you built, and attach the DMG. Keep the file name `WFUV-Menu-Bar.dmg`: the website's download button and the app's updater both look for it. The updater also checks the file's SHA-256 against the digest GitHub shows for it, and checks the version inside the app matches the tag.

The GitHub Actions workflow only runs when started by hand. GitHub's free Mac runners sat queued for over 20 minutes, so releases are built on Paul's Mac.

## The Windows app

- The source came from a zip dated December 21, 2026. Only the line endings were changed (to LF). It can't be compiled on Paul's Mac, and it hasn't been built from this repo yet.
- On Windows, run `build.ps1` from inside `windows/` to make `WFUV.exe`. `smoke.ps1` makes `Smoke.exe`, a muted live test. `Smoke.exe --preview` draws the player to `Preview.png` using the sample song data in `feed`.
- **Never mark a Windows release as "latest" on GitHub.** The Mac updater and the website's download button both use the latest release and expect `WFUV-Menu-Bar.dmg` in it. Use a tag like `windows-v1.0.0` and create the release with `gh release create --latest=false`.
- Its Spotify redirect is `http://127.0.0.1:49738/callback`; the Mac app's is `wfuv-menubar://callback`. A Client ID used with both apps needs both listed. Website invite links only work with the Mac app.
- It has no updater, backup stream or automatic reconnect.
- It adds a unique number to every song request, which skips WFUV's 15-second cache. The Mac app sends the same number for a whole 15-second window, so listeners share cached answers.

## Decisions to keep

- **Never start playing on launch,** including after installs and updates. Paul asked for this.
- **Unofficial:** the app and site say it isn't affiliated with WFUV, Fordham, Spotify or Apple, and don't use WFUV's logo. The menu bar "WFUV" lettering is drawn in code.
- **No Spotify Client ID in the repo.** Spotify development mode allows five users per Client ID, so each person enters their own, or opens an invite link (`?invite=CLIENT_ID` on the website) from someone who added them under User Management.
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
