#!/bin/sh
# Build the Android app (export/android/octo-magic.apk, not in git): the same
# game as the web build on /game. Needs the Android SDK and a keystore set in
# the Godot editor settings (Export > Android); RELEASE=1 for a release build.
set -e
cd "$(dirname "$0")"
GODOT="${GODOT:-godot}"
./webrtc.sh  # coop on native needs the WebRTC extension
mkdir -p export/android
"$GODOT" --headless --import >/dev/null 2>&1 || true
"$GODOT" --headless --export-"$([ "$RELEASE" = 1 ] && echo release || echo debug)" Android export/android/octo-magic.apk
