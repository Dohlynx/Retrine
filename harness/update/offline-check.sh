#!/bin/sh
# Cached release selection and the language of the notes only: no simulator, app UI or network request.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-update-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
# In an app with the mod's bundle, so the Korean run finds its table and reads as Korean.
CHECK_APP="$OUT/Update.app"
mkdir -p "$CHECK_APP/Contents/MacOS" "$CHECK_APP/Contents/Resources"
cp -R "$SRC/../layout/Library/Application Support/Retrine.bundle" "$CHECK_APP/Contents/Resources/"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -DSG_VERSION='"1.0.0"' \
    "$SRC/App/About/Update.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" \
    "$HERE/offline-check.m" \
    -framework UIKit -framework Foundation -o "$CHECK_APP/Contents/MacOS/check"
"$CHECK_APP/Contents/MacOS/check" en -spotifyglass.language 1
"$CHECK_APP/Contents/MacOS/check" ko -spotifyglass.language 2
APP="$OUT/Language.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R "$SRC/../layout/Library/Application Support/Retrine.bundle" "$APP/Contents/Resources/"
xcrun clang -fobjc-arc -fblocks -I"$SRC" \
    "$SRC/Core/SGLocalize.m" "$HERE/language-check.m" \
    -framework Foundation -o "$APP/Contents/MacOS/Language"
for choice in absent 0 2 9; do
    "$APP/Contents/MacOS/Language" "$choice" "취소" ko
done
"$APP/Contents/MacOS/Language" 1 "Cancel" ko
"$APP/Contents/MacOS/Language" 2 "취소" en
"$APP/Contents/MacOS/Language" absent "Cancel" en
