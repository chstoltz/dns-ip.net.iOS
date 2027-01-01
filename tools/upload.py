#!/usr/bin/env python3
"""Lädt eine signierte IPA über die App Store Connect API (Build Uploads) hoch.

    tools/upload.py [IPA]      zu welcher App sie gehört, steht in der IPA; ohne Angabe: neueste Datei in build/dist/

Erwartet in $DNSIP_SIGNING (Std. ~/.erpel-fruit-signing, dasselbe Apple-Konto):
  asc.json                  {"key_id": "...", "issuer_id": "..."}
  AuthKey_<key_id>.p8       API-Schlüssel (Rolle App-Manager)
Benötigt pyjwt, cryptography und requests.
"""
import hashlib
import json
import os
import plistlib
import sys
import time
import zipfile
from pathlib import Path

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"
APPS = {"net.dnsip.app": "dns-ip.net"}
SIGN = Path(os.environ.get("DNSIP_SIGNING", Path.home() / ".erpel-fruit-signing"))
ROOT = Path(__file__).resolve().parent.parent


class Asc:
    def __init__(self):
        ids = json.loads((SIGN / "asc.json").read_text())
        self.key_id, self.issuer = ids["key_id"], ids["issuer_id"]
        self.key = (SIGN / f"AuthKey_{self.key_id}.p8").read_text()
        self.token, self.until = "", 0.0

    def headers(self):
        now = time.time()
        if now > self.until:
            # Ausstellzeit etwas zurück: Apple wies Marken ab, deren Uhrzeit vor der eigenen lag
            self.token = jwt.encode(
                {"iss": self.issuer, "iat": int(now) - 30, "exp": int(now) + 1000, "aud": "appstoreconnect-v1"},
                self.key, algorithm="ES256", headers={"kid": self.key_id, "typ": "JWT"})
            self.until = now + 800
        return {"Authorization": f"Bearer {self.token}", "Content-Type": "application/json"}

    def call(self, method, path, body=None, **params):
        # Apple weist gültige Marken gelegentlich mit 401 ab: mit neuer Marke noch zweimal versuchen
        for attempt in range(3):
            r = requests.request(method, API + path, headers=self.headers(), json=body, params=params or None, timeout=60)
            if r.status_code != 401:
                break
            self.until = 0.0
            time.sleep(5 * (attempt + 1))
        if r.status_code >= 400:
            try:
                errors = r.json().get("errors", [])
                text = "; ".join(f"{e.get('title')}: {e.get('detail')}" for e in errors) or r.text
            except ValueError:
                text = r.text
            sys.exit(f"{method} {path} → {r.status_code}: {text}")
        return r.json() if r.content else {}


def versions(ipa: Path):
    with zipfile.ZipFile(ipa) as z:
        name = next(n for n in z.namelist() if n.count("/") == 2 and n.startswith("Payload/") and n.endswith(".app/Info.plist"))
        info = plistlib.loads(z.read(name))
    bundle = info.get("CFBundleIdentifier")
    if bundle not in APPS:
        sys.exit(f"IPA gehört zu {bundle}, erwartet {' oder '.join(APPS)}")
    return info["CFBundleShortVersionString"], info["CFBundleVersion"], bundle


def main():
    if len(sys.argv) > 1:
        ipa = Path(sys.argv[1])
    else:
        found = sorted((ROOT / "build/dist").glob("*.ipa"), key=lambda p: p.stat().st_mtime)
        if not found:
            sys.exit("Keine IPA in build/dist – zuerst tools/release.sh ausführen.")
        ipa = found[-1]
    data = ipa.read_bytes()
    short, build, bundle = versions(ipa)
    print(f"{ipa.name}: {APPS[bundle]}, Version {short} ({build}), {len(data) / 1e6:.1f} MB")

    asc = Asc()
    apps = asc.call("GET", "/apps", **{"filter[bundleId]": bundle})["data"]
    apps = [a for a in apps if a["attributes"].get("bundleId") == bundle]     # Apple filtert auch nach Teiltreffern
    if not apps:
        sys.exit(f"Keine App mit {bundle} in App Store Connect.")
    app = apps[0]["id"]

    upload = asc.call("POST", "/buildUploads", {"data": {
        "type": "buildUploads",
        "attributes": {"cfBundleShortVersionString": short, "cfBundleVersion": build, "platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}},
    }})["data"]["id"]

    file = asc.call("POST", "/buildUploadFiles", {"data": {
        "type": "buildUploadFiles",
        "attributes": {"assetType": "ASSET", "fileName": ipa.name, "fileSize": len(data), "uti": "com.apple.ipa"},
        "relationships": {"buildUpload": {"data": {"type": "buildUploads", "id": upload}}},
    }})["data"]

    operations = file["attributes"].get("uploadOperations") or []
    for n, op in enumerate(operations, 1):
        part = data[op["offset"]:op["offset"] + op["length"]]
        head = {h["name"]: h["value"] for h in op.get("requestHeaders") or []}
        r = requests.request(op["method"], op["url"], headers=head, data=part, timeout=300)
        if r.status_code >= 300:
            sys.exit(f"Teil {n}/{len(operations)} abgelehnt: {r.status_code} {r.text[:300]}")
        print(f"  Teil {n}/{len(operations)} hochgeladen")

    asc.call("PATCH", f"/buildUploadFiles/{file['id']}", {"data": {
        "type": "buildUploadFiles", "id": file["id"],
        "attributes": {"uploaded": True,
                       "sourceFileChecksums": {"file": {"hash": hashlib.md5(data).hexdigest(), "algorithm": "MD5"}}},
    }})
    print("Hochgeladen, Apple prüft …")

    last, shown = None, set()
    for _ in range(160):                                # bis zu 40 Minuten
        state = asc.call("GET", f"/buildUploads/{upload}")["data"]["attributes"].get("state") or {}
        if state.get("state") != last:
            last = state.get("state")
            print(f"  Zustand: {last}")
        for kind in ("errors", "warnings", "infos"):
            for d in state.get(kind) or []:
                line = f"  {kind[:-1]}: {d.get('code', '')} {d.get('message') or d.get('description') or d}"
                if line not in shown:
                    shown.add(line)
                    print(line)
        if last in ("COMPLETE", "FAILED"):
            break
        time.sleep(15)
    if last != "COMPLETE":
        sys.exit("Upload nicht abgeschlossen.")
    print("Fertig – der Build erscheint nach Apples Verarbeitung in TestFlight.")


if __name__ == "__main__":
    main()
