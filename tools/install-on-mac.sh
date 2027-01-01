#!/bin/bash
# Builds the Mac app and puts it in Applications. Scripts and takes are stored elsewhere, so they are kept.
set -e
cd "$(dirname "$0")/../TeleprompterMac"
app="/Applications/Teleprompter.app"
id="com.fowzanrazak.teleprompter.mac"

if pgrep -f "/Teleprompter.app/Contents/MacOS/Teleprompter" >/dev/null; then
  echo "Teleprompter is open. Quit it (Cmd-Q), then run this again."
  exit 1
fi
if [ -d "$app" ] && [ "$(defaults read "$app/Contents/Info" CFBundleIdentifier)" != "$id" ]; then
  echo "A different app called Teleprompter is already in Applications, so nothing was changed."
  exit 1
fi

build="$HOME/Library/Caches/TeleprompterMacBuild"
log="$build/build.log"
mkdir -p "$build"
if ! xcodebuild -project TeleprompterMac.xcodeproj -scheme TeleprompterMac -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$build" ONLY_ACTIVE_ARCH=NO build >"$log" 2>&1; then
  grep -E "error:" "$log" | head -5
  echo "The build failed, so the installed app was left as it was. Full log: $log"
  exit 1
fi
built="$build/Build/Products/Release/Teleprompter.app"
codesign --verify --strict "$built"
rm -rf "$app"
ditto "$built" "$app"
rm -rf "$built" # one copy only, so macOS doesn't confuse the two
echo "Installed: $app"
