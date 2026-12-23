#!/usr/bin/env bash
# Signiert die auf dem Mac gebaute App auf diesem Rechner und packt die IPA für den App Store.
#
#   tools/release.sh build/DnsIp-unsigned.zip      ZIP von tools/mac.sh release; Ergebnis: build/dist/dns-ip.net-<Version>.ipa
#
# Erwartet in $DNSIP_SIGNING (Std. ~/.erpel-fruit-signing, dasselbe Apple-Konto): distribution.key, distribution.cer und die Profile
# netdnsipapp.mobileprovision und netdnsipappwidget.mobileprovision (tools/apple.py).
# Benötigt rcodesign, openssl, unzip, zip.
set -euo pipefail

SIGN=${DNSIP_SIGNING:-$HOME/.erpel-fruit-signing}
RCODESIGN=${RCODESIGN:-$(command -v rcodesign || echo "$HOME/.local/bin/rcodesign")}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK="$ROOT/build/release"
OUT="$ROOT/build/dist"
TEAM=ZL473TCU8U

EXE=DnsIp; BASE=net.dnsip.app
[[ "${1:-}" == *.zip ]] || { echo "Aufruf: tools/release.sh build/DnsIp-unsigned.zip" >&2; exit 2; }

# Bestandteil | Bundle-ID | Pfad im .app | Programm | Berechtigungen
PARTS=(
    "widget|$BASE.widget|PlugIns/DnsIpWidget.appex|DnsIpWidget|shared"
    "app|$BASE|.|$EXE|push domains own shared"
)

profile_of() { echo "$SIGN/${1//./}.mobileprovision"; }

for f in distribution.key distribution.cer; do [[ -f "$SIGN/$f" ]] || { echo "Fehlt: $SIGN/$f" >&2; exit 1; }; done
for part in "${PARTS[@]}"; do
    IFS='|' read -r _ id _ _ _ <<<"$part"
    [[ -f "$(profile_of "$id")" ]] || { echo "Fehlt: $(profile_of "$id") (tools/profile.py $id …)" >&2; exit 1; }
done
[[ -x "$RCODESIGN" ]] || { echo "rcodesign nicht gefunden" >&2; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK" "$OUT"
mkdir -p "$WORK/Payload"
unzip -q "$1" -d "$WORK/Payload"
APP="$WORK/Payload/$EXE.app"

profile_value() { openssl smime -inform DER -verify -noverify -in "$1" 2>/dev/null; }

# Berechtigungen je Bestandteil (müssen im jeweiligen Profil enthalten sein)
entitlements() {
    local id=$1 caps=$2
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    echo '<plist version="1.0"><dict>'
    echo "  <key>application-identifier</key><string>$TEAM.$id</string>"
    echo "  <key>com.apple.developer.team-identifier</key><string>$TEAM</string>"
    if [[ " $caps " == *" push "* ]]; then
        echo '  <key>aps-environment</key><string>production</string>'
    fi
    if [[ " $caps " == *" domains "* ]]; then
        echo '  <key>com.apple.developer.associated-domains</key><array><string>applinks:www.dns-ip.net</string><string>webcredentials:www.dns-ip.net</string></array>'
    fi
    local groups=""
    [[ " $caps " == *" own "* ]] && groups+="<string>$TEAM.$id</string>"
    [[ " $caps " == *" shared "* ]] && groups+="<string>$TEAM.$BASE.shared</string>"
    [[ -n "$groups" ]] && echo "  <key>keychain-access-groups</key><array>$groups</array>"
    echo '  <key>get-task-allow</key><false/>'
    echo '</dict></plist>'
}

ARGS=()
for part in "${PARTS[@]}"; do
    IFS='|' read -r name id path exe caps <<<"$part"
    dir="$APP/$path"
    [[ -d "$dir" ]] || { echo "Fehlt im Build: $path" >&2; exit 1; }
    p=$(profile_of "$id")
    profile_value "$p" | grep "<string>$TEAM.$id</string>" >/dev/null || { echo "Profil $p gehört nicht zu $id" >&2; exit 1; }
    cp "$p" "$dir/embedded.mobileprovision"
    entitlements "$id" "$caps" > "$WORK/$name.entitlements"
    if [[ "$path" == "." ]]; then ARGS+=(-e "$exe:$WORK/$name.entitlements"); else ARGS+=(-e "$path:$WORK/$name.entitlements"); fi
done

# Schlüssel nur kurz und nur für diesen Benutzer lesbar als PEM ablegen
umask 077
KEYS="$WORK/signing.pem"
trap 'rm -f "$KEYS"' EXIT
openssl x509 -inform DER -in "$SIGN/distribution.cer" -out "$KEYS"
openssl pkcs8 -topk8 -nocrypt -in "$SIGN/distribution.key" >> "$KEYS"

"$RCODESIGN" sign --pem-file "$KEYS" --team-name "$TEAM" "${ARGS[@]}" "$APP"
rm -f "$KEYS"

# Apple lehnt Programme ohne Berechtigungen ab (Fehler 90166) – vor dem Packen prüfen
has_entitlement() { "$RCODESIGN" print-signature-info "$1" 2>/dev/null | grep "<string>$TEAM.$2</string>" >/dev/null; }
for part in "${PARTS[@]}"; do
    IFS='|' read -r name id path exe _ <<<"$part"
    has_entitlement "$APP/$path/$exe" "$id" || { echo "Berechtigungen fehlen in der Signatur von $name." >&2; exit 1; }
done

VERSION=$(python3 -I -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); print(d["CFBundleShortVersionString"]+"-"+d["CFBundleVersion"])' "$APP/Info.plist")
IPA="$OUT/dns-ip.net-$VERSION.ipa"
(cd "$WORK" && rm -f app.ipa && zip -qr -X app.ipa Payload)
mv "$WORK/app.ipa" "$IPA"
"$RCODESIGN" verify "$APP/$EXE" >/dev/null 2>&1 \
    && echo "Signatur geprüft (rcodesign; Apple prüft beim Hochladen genauer)."
echo "Fertig: $IPA"
