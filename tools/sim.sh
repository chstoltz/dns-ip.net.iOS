#!/usr/bin/env bash
# Läuft auf dem Mac, aufgerufen von tools/mac.sh bilder
set -eu
app="$DIR/dd/Build/Products/Debug-iphonesimulator/DnsIp.app"
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState discharging --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
rm -rf "$DIR/bilder"
xcrun simctl install "$UDID" "$app"
for l in $LANGS; do
    mkdir -p "$DIR/bilder/$l"
    for p in ${PAGES:-login hosts host history tickets ticket account settings users}; do
        file="$DIR/demo-$l.json"; [ "$p" != users ] || file="$DIR/chef-$l.json"
        xcrun simctl terminate "$UDID" net.dnsip.app >/dev/null 2>&1 || true
        SIMCTL_CHILD_DEMO_FILE="$file" SIMCTL_CHILD_DEMO_PAGE="$p" xcrun simctl launch "$UDID" net.dnsip.app -AppleLanguages "($l)" -AppleLocale "$l" -theme light >/dev/null
        sleep "${PAUSE:-4}"
        xcrun simctl io "$UDID" screenshot "$DIR/bilder/$l/$NAME-$p.png" >/dev/null 2>&1
    done
done
