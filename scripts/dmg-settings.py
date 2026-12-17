# Layout of the installer window, read by dmgbuild.
files = ["build/WFUV Menu Bar.app"]
symlinks = {"Applications": "/Applications"}
icon = "Resources/AppIcon.icns"
background = "Resources/dmg-background.png"
window_rect = ((200, 200), (640, 440))
default_view = "icon-view"
show_toolbar = False
show_status_bar = False
icon_size = 112
text_size = 13
icon_locations = {
    "WFUV Menu Bar.app": (180, 180),
    "Applications": (460, 180),
}
format = "UDZO"
