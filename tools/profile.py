#!/usr/bin/env python3
"""Legt über die App Store Connect API eine Bundle-ID samt App-Store-Profil an (falls nötig) und speichert das Profil.

    tools/profile.py net.dnsip.app.widget "dns-ip net Widget"

Das Profil landet als <bundle-id ohne Punkte>.mobileprovision in $DNSIP_SIGNING (Std. ~/.erpel-fruit-signing) und
nutzt das Verteilungszertifikat distribution.cer von dort. Benötigt dieselben Zugangsdaten wie tools/upload.py.
"""
import base64
import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from upload import SIGN, Asc  # noqa: E402


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    ident, name = sys.argv[1], sys.argv[2]
    asc = Asc()
    found = asc.call("GET", "/bundleIds", **{"filter[identifier]": ident})["data"]
    found = [b for b in found if b["attributes"]["identifier"] == ident]
    if found:
        bundle = found[0]["id"]
        print(f"Bundle-ID {ident} gibt es schon.")
    else:
        bundle = asc.call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": ident, "name": name, "platform": "IOS"}}})["data"]["id"]
        print(f"Bundle-ID {ident} angelegt.")

    # Verteilungszertifikat anhand des Fingerabdrucks finden
    der = (SIGN / "distribution.cer").read_bytes()
    want = hashlib.sha1(der).hexdigest()
    cert = None
    for c in asc.call("GET", "/certificates", limit=200)["data"]:
        content = c["attributes"].get("certificateContent")
        if content and hashlib.sha1(base64.b64decode(content)).hexdigest() == want:
            cert = c["id"]
    if cert is None:
        sys.exit("Das Verteilungszertifikat ist bei Apple nicht (mehr) bekannt.")

    profile_name = f"{name} App Store"
    for p in asc.call("GET", f"/bundleIds/{bundle}/profiles", limit=50)["data"]:
        if p["attributes"]["name"] == profile_name and p["attributes"]["profileState"] == "ACTIVE":
            content = p["attributes"]["profileContent"]
            break
    else:
        content = asc.call("POST", "/profiles", {"data": {"type": "profiles",
            "attributes": {"name": profile_name, "profileType": "IOS_APP_STORE"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle}},
                              "certificates": {"data": [{"type": "certificates", "id": cert}]}}}})["data"]["attributes"]["profileContent"]
        print("Profil angelegt.")
    out = SIGN / (ident.replace(".", "") + ".mobileprovision")
    out.write_bytes(base64.b64decode(content))
    out.chmod(0o600)
    print(f"Gespeichert: {out}")


if __name__ == "__main__":
    main()
