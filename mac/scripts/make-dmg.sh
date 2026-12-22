#!/bin/bash
# Builds the app and packs it into mac/build/WFUV-Menu-Bar.dmg.
# Usage: mac/scripts/make-dmg.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build.sh "${1:-0.0.0}"

# dmgbuild lays out the installer window. It goes in the build folder, not system-wide.
python3 -m venv build/venv
build/venv/bin/python -m pip install --quiet --disable-pip-version-check dmgbuild==2.0.0
build/venv/bin/python -m dmgbuild -s scripts/dmg-settings.py "WFUV Menu Bar" build/WFUV-Menu-Bar.dmg
hdiutil verify -quiet build/WFUV-Menu-Bar.dmg

# A spare copy of the app could catch Spotify's sign-in meant for the installed one.
rm -rf "build/WFUV Menu Bar.app"
echo "Done: mac/build/WFUV-Menu-Bar.dmg is ready."
