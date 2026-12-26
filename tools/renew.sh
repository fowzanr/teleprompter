#!/bin/bash
# Keeps Teleprompter opening on the iPhone. A free Apple ID signs an app for 7 days,
# so this signs and reinstalls it once fewer than 4 days are left. Scripts and takes stay.
# launchd runs it every hour. It works from a copy of the code in Application Support,
# because background jobs aren't allowed to read Documents. install-on-iphone.sh refreshes that copy.
#   renew.sh           renew if it is due
#   renew.sh --force   renew now

DEVICE=00008110-000C18990287801E
BUNDLE=com.fowzanrazak.teleprompter
HOME_DIR="$HOME/Library/Application Support/TeleprompterRenewal"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
RENEW_BELOW=$((4 * 86400))
WARN_BELOW=$((2 * 86400))

cd "$HOME_DIR" || exit 1
mkdir "$HOME_DIR/lock" 2>/dev/null || {
    # A lock older than an hour is left over from a crash.
    [ -n "$(find lock -maxdepth 0 -mmin +60)" ] || exit 0
}
trap 'rmdir "$HOME_DIR/lock" 2>/dev/null' EXIT

log() { echo "$(date '+%Y-%m-%d %H:%M') $*" >> renewal.log; [ -t 1 ] && echo "$*"; return 0; }
limit() { /usr/bin/perl -e 'alarm shift; exec @ARGV' "$@"; }
expiry_of() { # seconds since 1970 of a provisioning profile
    local date; date=$(security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null) || return 1
    date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$date" +%s
}

expires=$(cat expires 2>/dev/null || echo 0)
left=$((expires - $(date +%s)))
[ "$1" = "--force" ] || [ $left -lt $RENEW_BELOW ] || exit 0

fail() {
    log "Not renewed: $1"
    # Only interrupt when it is getting close, and at most once a day.
    if [ $left -lt $WARN_BELOW ] && [ -z "$(find warned -mmin -1200 2>/dev/null)" ]; then
        touch warned
        osascript -e 'on run argv' -e 'display dialog (item 1 of argv) with title "Teleprompter" buttons {"OK"} default button 1 with icon caution giving up after 3600' -e 'end run' \
            "Teleprompter on your iPhone needs renewing soon or it will stop opening. $1 Connect your iPhone to this Mac and unlock it. It will try again within the hour." >/dev/null 2>&1
    fi
    exit 1
}

limit 60 xcrun devicectl device info details --device $DEVICE >/dev/null 2>&1 || fail "The iPhone wasn't reachable."

# Reinstalling closes the app, which would end a recording. Wait while it may be in use.
if limit 60 xcrun devicectl device info processes --device $DEVICE 2>/dev/null | grep -q "Teleprompter.app/Teleprompter" &&
   limit 60 xcrun devicectl device info lockState --device $DEVICE 2>/dev/null | grep -q "passcodeRequired: false"; then
    [ "$1" = "--force" ] || fail "The app was open."
fi

# Xcode reuses a profile until it runs out. Setting it aside makes Apple issue a new one.
mkdir -p old-profiles
for profile in "$PROFILES"/*.mobileprovision; do
    security cms -D -i "$profile" 2>/dev/null | grep -q "\.$BUNDLE<" && mv "$profile" old-profiles/
done
restore() { mv -n old-profiles/*.mobileprovision "$PROFILES/" 2>/dev/null; }

if ! limit 900 xcodebuild -project source/Teleprompter.xcodeproj -scheme Teleprompter -destination 'generic/platform=iOS' \
    -derivedDataPath build -allowProvisioningUpdates build > build.log 2>&1; then
    restore
    fail "The app couldn't be signed. If a password window is open, choose Always Allow. Otherwise look at renewal.log."
fi
app=build/Build/Products/Debug-iphoneos/Teleprompter.app
new=$(expiry_of $app/embedded.mobileprovision) || { restore; fail "The new signing couldn't be read."; }
[ "$new" -gt "$expires" ] || [ "$1" = "--force" ] || { restore; fail "Apple didn't extend the signing."; }

limit 300 xcrun devicectl device install app --device $DEVICE $app > install.log 2>&1 || fail "The iPhone refused the install."
echo "$new" > expires
rm -f warned old-profiles/*.mobileprovision
log "Renewed until $(date -r "$new" '+%A %d %B %Y, %H:%M')"
