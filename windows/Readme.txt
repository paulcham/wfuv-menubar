WFUV Radio for Windows 10/11
A personal fan project by Mike Wiesemann, inspired by https://paulcham.github.io/wfuv-menubar/
Unaffiliated with WFUV, Fordham University or Spotify.

Open WFUV.exe and select Play live. The blue waveform icon is in the system tray, possibly under the up arrow. Click away or press Esc to hide the player. Click the icon to reopen it. Right-click for playback or Quit. Stop ends the live connection. Play rejoins the station live.

The player checks WFUV every 15 seconds, including while stopped. Recently played holds four prior songs seen during this session. The station feed and audio may be slightly out of sync. Use Full playlist for older tracks. The magnifier opens Spotify search without connecting the app.

Optional Spotify setup
1. With Spotify Premium, open https://developer.spotify.com/dashboard and create a Web API app. Use this exact redirect URI
   wfuv-menubar://callback
   This is the same address the Mac app uses, so one Spotify app covers both.
2. Save the settings and ensure your account has access under User Management.
3. Open the gear in WFUV, paste the Client ID only, and choose Connect Spotify. Approve in your browser. Return to the player to like a song or follow an artist.
4. The app uses the first Spotify search result matching the name and artist after punctuation and case are ignored. Versions or artists with identical names can be ambiguous. Use search to choose manually when unsure.

If someone sent you an invite link, open it in your browser instead of following these steps. The app fills in their Client ID and you choose Connect Spotify.

Disconnect Spotify in settings to delete the local session. The refresh token is encrypted for your Windows account in %LOCALAPPDATA%\WFUVRadio. You can also revoke access in Spotify account settings.

Updates
The player looks for a new version on GitHub once a day and shows an Update button when there is one. It installs only when you click. Keep WFUV.exe in a folder you can change, such as Documents. You can also choose Check for updates in settings.

The player registers itself for wfuv-menubar links in your Windows account. If you delete the app, you can remove HKEY_CURRENT_USER\Software\Classes\wfuv-menubar in Registry Editor.

This unsigned build uses Windows media components and .NET Framework 4.8. No installer is needed. Windows N editions may require the Media Feature Pack. The source archive includes build.ps1 for Windows PowerShell. Run it from the extracted folder to compile WFUV.exe. The optional smoke.ps1 builds a muted live test. Smoke.exe --preview renders the included sample feed.
