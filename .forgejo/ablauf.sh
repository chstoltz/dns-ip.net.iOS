#!/bin/bash
# Ablauf im Forgejo-Runner: ablauf.sh pruefen | apple kennung|testflight|appstore (siehe .forgejo/workflows)
. /w/ERPel.Werkzeuge/runner/werkzeug.sh
cd "$(dirname "$0")/.."
case $1 in
pruefen)
  # Die App selbst lässt sich nur mit Xcode bauen (GitHub, .github/workflows/ios.yml), hier laufen Logik und Prüfskript
  schritt "Logik (Kit)" swift test --package-path Kit
  schritt Übersetzungen python3 tools/texte.py
  ;;
apple)
  # Von Hand gestartet (.forgejo/workflows/apple.yml): Konto prüfen oder den Bau von GitHub signieren und zu TestFlight bringen
  [[ ${2:-} == kennung || ${2:-} == testflight || ${2:-} == appstore ]] || { echo "Schritt muss kennung, testflight oder appstore heißen"; exit 1; }
  schritt "Werkzeuge" pakete ca-certificates curl unzip zip openssl python3 python3-jwt python3-cryptography python3-requests
  # Zugänge aus den Secrets in einen Ordner, den nur dieser Lauf sieht; die Werkzeuge unter tools/ lesen sie von dort
  umask 077
  export DNSIP_SIGNING=$(mktemp -d)
  trap 'rm -rf "$DNSIP_SIGNING"' EXIT
  for n in APPLE_CONNECT_P8 APPLE_CONNECT_KEY_ID APPLE_CONNECT_ISSUER_ID APPLE_DIST_KEY APPLE_DIST_CER; do
    [[ -n ${!n:-} ]] || { echo "Secret $n fehlt."; exit 1; }
  done
  printf '{"key_id": "%s", "issuer_id": "%s"}\n' "$APPLE_CONNECT_KEY_ID" "$APPLE_CONNECT_ISSUER_ID" > "$DNSIP_SIGNING/asc.json"
  printf '%s\n' "$APPLE_CONNECT_P8" > "$DNSIP_SIGNING/AuthKey_$APPLE_CONNECT_KEY_ID.p8"
  # Schlüssel und Zertifikat liegen als Text oder base64 in den Secrets; openssl bringt sie in die Form, die die Werkzeuge erwarten
  if [[ $APPLE_DIST_KEY == *BEGIN* ]]; then printf '%s\n' "$APPLE_DIST_KEY"; else printf '%s' "$APPLE_DIST_KEY" | base64 -d; fi > "$DNSIP_SIGNING/roh.key"
  openssl pkey -in "$DNSIP_SIGNING/roh.key" -out "$DNSIP_SIGNING/distribution.key" 2>/dev/null || { echo "APPLE_DIST_KEY ist kein lesbarer Schlüssel."; exit 1; }
  printf '%s' "$APPLE_DIST_CER" | base64 -d > "$DNSIP_SIGNING/roh.cer"
  openssl x509 -in "$DNSIP_SIGNING/roh.cer" -outform DER -out "$DNSIP_SIGNING/distribution.cer" 2>/dev/null || { echo "APPLE_DIST_CER ist kein lesbares Zertifikat."; exit 1; }
  rm -f "$DNSIP_SIGNING"/roh.*
  schritt "Apple-Konto" python3 -I tools/apple.py
  [[ $2 == kennung ]] && exit 0
  if [[ $2 == appstore ]]; then
    # Texte, Kategorie, Altersfreigabe, Preis, Länder und den neuesten Build als Entwurf eintragen; eingereicht wird nichts
    schritt "App-Store-Angaben" python3 -I tools/appstore.py
    exit 0
  fi
  schritt "rcodesign" bash -c '. /w/ERPel.Werkzeuge/runner/werkzeug.sh
    holen https://github.com/indygreg/apple-platform-rs/releases/download/apple-codesign%2F0.29.0/apple-codesign-0.29.0-x86_64-unknown-linux-musl.tar.gz \
      dbe85cedd8ee4217b64e9a0e4c2aef92ab8bcaaa41f20bde99781ff02e600002 /tmp/rcodesign.tar.gz
    tar -xzf /tmp/rcodesign.tar.gz -C /usr/local/bin --strip-components=1 --wildcards "*/rcodesign"; rcodesign --version'
  mkdir -p build
  schritt "Bau von GitHub holen" bash -c '
    curl -fsSL -o build/DnsIp-unsigned.zip https://github.com/chstoltz/dns-ip.net.iOS/releases/download/ios-unsigniert/DnsIp-unsigniert.zip \
      || { echo "Kein unsignierter Bau bei GitHub – zuerst dort bauen: gh workflow run ios.yml -R chstoltz/dns-ip.net.iOS"; exit 1; }
    # nur Inhalte unterhalb von DnsIp.app annehmen
    if unzip -Z1 build/DnsIp-unsigned.zip | grep -vE "^DnsIp\.app/" | grep -q . || unzip -Z1 build/DnsIp-unsigned.zip | grep -qE "(^|/)\.\.(/|$)"; then
      echo "Unerwarteter Inhalt im Archiv"; exit 1
    fi'
  schritt "Signieren" tools/release.sh build/DnsIp-unsigned.zip
  schritt "Zu TestFlight hochladen" python3 -I tools/upload.py
  ;;
esac
