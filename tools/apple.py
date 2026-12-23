#!/usr/bin/env python3
"""Richtet das Apple-Konto über die App Store Connect API ein: Kennungen, Berechtigungen, Profile, interne Testgruppe.

    tools/apple.py             Fehlendes anlegen; beliebig oft aufrufbar, gelöscht wird nichts
    tools/apple.py --zeigen    nur anzeigen, was fehlt

Nur auf der Webseite möglich: die App anlegen, die Datenschutzangaben, der Händlerstatus. Zugangsdaten wie tools/upload.py.
"""
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from upload import SIGN, Asc  # noqa: E402

IDS = {"net.dnsip.app": ("dns-ip net", ["PUSH_NOTIFICATIONS", "ASSOCIATED_DOMAINS"]), "net.dnsip.app.widget": ("dns-ip net Widget", [])}


def main():
    show = sys.argv[1:] == ["--zeigen"]
    if sys.argv[1:] and not show:
        sys.exit(__doc__)
    asc = Asc()
    known = {b["attributes"]["identifier"]: b["id"] for b in asc.call("GET", "/bundleIds", limit=200)["data"]}
    for ident, (name, caps) in IDS.items():
        if ident not in known:
            print(f"Kennung {ident} " + ("fehlt" if show else "angelegt"))
            if show:
                continue
            known[ident] = asc.call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {"identifier": ident, "name": name, "platform": "IOS"}}})["data"]["id"]
        have = {c["attributes"]["capabilityType"] for c in asc.call("GET", f"/bundleIds/{known[ident]}/bundleIdCapabilities")["data"]}
        for cap in caps:
            if cap not in have:
                print(f"{ident}: {cap} " + ("fehlt" if show else "eingeschaltet"))
                if not show:
                    asc.call("POST", "/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities", "attributes": {"capabilityType": cap},
                             "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": known[ident]}}}}})
        if not show and not (SIGN / (ident.replace(".", "") + ".mobileprovision")).exists():
            subprocess.run([sys.executable, str(Path(__file__).with_name("profile.py")), ident, name], check=True)
    apps = [a for a in asc.call("GET", "/apps", limit=200)["data"] if a["attributes"]["bundleId"] == "net.dnsip.app"]
    if not apps:
        print("Die App fehlt in App Store Connect – nur auf der Webseite anzulegen")
        return
    app = apps[0]["id"]
    if not any(g["attributes"]["isInternalGroup"] for g in asc.call("GET", f"/apps/{app}/betaGroups")["data"]):
        print("Interne Testgruppe " + ("fehlt" if show else "angelegt"))
        if not show:
            asc.call("POST", "/betaGroups", {"data": {"type": "betaGroups", "attributes": {"name": "Tester", "isInternalGroup": True, "hasAccessToAllBuilds": True},
                     "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
    print("Alles eingerichtet")


if __name__ == "__main__":
    main()
