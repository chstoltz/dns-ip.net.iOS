#!/usr/bin/env bash
# Übersetzt auf einem Mac, der per SSH erreichbar ist ($DNSIP_MAC, Std. macswarm). Übertragen wird nur der Stand im Git, nie Schlüssel.
#   tools/mac.sh release BUILDNUMMER   unsignierte App nach build/DnsIp-unsigned.zip (danach tools/release.sh)
#   tools/mac.sh bilder UDID NAME [Sprachen]   Bildschirmfotos im Simulator nach build/bilder/<Sprache>/NAME-*.png (Aufzeichnungen: build/demo-<Sprache>.json)
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -z "$(git status --porcelain)" ]] || { echo "Erst committen: gebaut wird HEAD." >&2; exit 1; }
MAC=(ssh -o BatchMode=yes -o ServerAliveInterval=20 "${DNSIP_MAC:-macswarm}")
DIR=workspace/dnsip
mkdir -p build
git archive HEAD | "${MAC[@]}" "rm -rf ~/$DIR/src && mkdir -p ~/$DIR/src && tar -x -C ~/$DIR/src"
bau() { "${MAC[@]}" "cd ~/$DIR/src && xcodebuild -project DnsIp.xcodeproj -scheme DnsIp -derivedDataPath ~/$DIR/dd $* CODE_SIGNING_ALLOWED=NO build > ~/$DIR/bau.log 2>&1 || { grep -E 'error:|BUILD ' ~/$DIR/bau.log | sort -u | head -40; exit 1; }"; }
case "${1:-}" in
release)
    [[ "${2:-}" =~ ^[0-9]+$ ]] || { echo "Buildnummer fehlt" >&2; exit 2; }
    bau "-configuration Release -destination 'generic/platform=iOS' CURRENT_PROJECT_VERSION=$2"
    "${MAC[@]}" "cd ~/$DIR/dd/Build/Products/Release-iphoneos && rm -f ~/$DIR/app.zip && ditto -c -k --keepParent DnsIp.app ~/$DIR/app.zip && cat ~/$DIR/app.zip" > build/DnsIp-unsigned.zip
    unzip -tq build/DnsIp-unsigned.zip ;;
bilder)
    udid=$2; name=$3; shift 3; langs=${*:-de en}
    # Ohne Signatur hätte die App im Simulator keinen Schlüsselbund: hier ohne Zertifikat (Ad hoc) signieren lassen
    "${MAC[@]}" "cd ~/$DIR/src && xcodebuild -project DnsIp.xcodeproj -scheme DnsIp -derivedDataPath ~/$DIR/dd -configuration Debug -destination 'platform=iOS Simulator,id=$udid' CODE_SIGN_IDENTITY=- build > ~/$DIR/bau.log 2>&1 || { grep -E 'error:|BUILD ' ~/$DIR/bau.log | sort -u | head -40; exit 1; }"
    for l in $langs; do "${MAC[@]}" "cat > ~/$DIR/demo-$l.json" < "build/demo-$l.json"; "${MAC[@]}" "cat > ~/$DIR/chef-$l.json" < "build/chef-$l.json"; done
    "${MAC[@]}" "UDID=$udid NAME=$name LANGS='$langs' PAGES='${PAGES:-}' DIR=~/$DIR bash ~/$DIR/src/tools/sim.sh"
    "${MAC[@]}" "tar -c -C ~/$DIR/bilder ." 2>/dev/null | (mkdir -p build/bilder && tar --warning=no-unknown-keyword -x -C build/bilder) ;;
*) sed -n '3,4p' "$0" >&2; exit 2 ;;
esac
