#!/bin/bash
# Packs the built app into build/WFUV-Menu-Bar.dmg. Run scripts/build.sh first.
# Needs dmgbuild: python3 -m pip install dmgbuild==1.6.7
set -euo pipefail
cd "$(dirname "$0")/.."
rm -f build/WFUV-Menu-Bar.dmg
python3 -m dmgbuild -s scripts/dmg-settings.py "WFUV Menu Bar" build/WFUV-Menu-Bar.dmg
hdiutil verify build/WFUV-Menu-Bar.dmg
