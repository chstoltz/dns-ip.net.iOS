#!/usr/bin/env bash
# Erzeugt DnsIp.xcodeproj samt Info.plist und Berechtigungen aus project.yml, vorher die Version aus RELEASE (JJJJ.MM.X[.Y]).
# Apple erlaubt nur drei Zahlen; die vollständige Version zeigt die App unter „Über diese App“. Läuft unter Linux und macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
werkzeuge="$HOME/.local/share/erpel-werkzeuge"
x=${XCODEGEN:-$(command -v xcodegen || echo "$werkzeuge/xcodegen/xcodegen")}
[[ -d "$werkzeuge/swift/usr/bin" ]] && PATH="$werkzeuge/swift/usr/bin:$PATH"
release=$(tr -d '[:space:]' < RELEASE)
[[ $release =~ ^([0-9]{4})\.([0-9]{2})\.([0-9]+)(\.([0-9]+))?$ ]] || { echo "RELEASE hat kein gültiges Format: $release" >&2; exit 1; }
sed -i.bak -E "s/^( *MARKETING_VERSION: ).*/\1\"${BASH_REMATCH[1]}.$((10#${BASH_REMATCH[2]})).${BASH_REMATCH[3]}\"/; s/^( *FULL_VERSION: ).*/\1\"$release\"/" project.yml
rm -f project.yml.bak
"$x" generate --quiet
grep -q LD_RUNPATH_SEARCH_PATHS DnsIp.xcodeproj/project.pbxproj || { echo "XcodeGen findet SettingPresets nicht" >&2; exit 1; }
