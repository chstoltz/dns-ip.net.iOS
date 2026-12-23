#!/usr/bin/env python3
"""Trägt die App-Store-Angaben als Entwurf in App Store Connect ein. Reicht nie etwas zur Prüfung ein.

    tools/appstore.py                      Texte (Deutsch, Englisch), Kategorie, Altersfreigabe, Preis, Länder, Version, neuester Build
    tools/appstore.py --bilder             dazu die Bildschirmfotos aus build/bilder/<Sprache>/ (tools/mac.sh bilder), ersetzt vorhandene
    tools/appstore.py --pruefung DATEI     dazu Kontakt und Testkonto; JSON mit firstName, lastName, phone, email, user, password
                                           (user und password dürfen fehlen). Nie ins Repository legen.

Texte: docs/appstore/. App-Datenschutz und Händlerstatus gibt es nur auf der Webseite.
"""
import argparse
import hashlib
import json
import re
import sys
import time
from pathlib import Path

import requests

sys.path.insert(0, str(Path(__file__).resolve().parent))
from upload import ROOT, Asc  # noqa: E402

TEXTS = ROOT / "docs" / "appstore"
LANGS = json.loads((TEXTS / "angaben.json").read_text())
SUPPORT, PRIVACY, MARKETING = "https://www.dns-ip.net/help", "https://www.stoltz-it.de/datenschutz", "https://www.dns-ip.net/app"
# EU, Schweiz, Norwegen, Island, Liechtenstein, Großbritannien
COUNTRIES = set("AUT BEL BGR HRV CYP CZE DNK EST FIN FRA DEU GRC HUN IRL ITA LVA LTU LUX MLT NLD POL PRT ROU SVK SVN ESP SWE CHE NOR ISL LIE GBR".split())
SHOTS = {"iphone": "APP_IPHONE_67", "ipad": "APP_IPAD_PRO_3GEN_129"}
PAGES = ["hosts", "host", "history", "ticket", "account", "login"]
# Tickets sind ein Austausch mit dem Support
YES = {"messagingAndChat"}
NO = {"advertising", "datingAndRelationships", "gambling", "healthOrWellnessTopics", "lootBox", "parentalControls", "ageAssurance", "unrestrictedWebAccess",
      "userGeneratedContent", "socialMedia", "sharedLocation"}
NONE = {"alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons",
        "medicalOrTreatmentInformation", "profanityOrCrudeHumor", "sexualContentGraphicAndNudity", "sexualContentOrNudity",
        "horrorOrFearThemes", "matureOrSuggestiveThemes", "violenceCartoonOrFantasy", "violenceRealistic",
        "violenceRealisticProlongedGraphicOrSadistic"}


def ref(kind, ident):
    return {"data": {"type": kind, "id": ident}}


class Draft:
    def __init__(self):
        self.asc = Asc()
        self.app = self.get("/apps", **{"filter[bundleId]": "net.dnsip.app"})[0]["id"]
        self.version = self.editable(self.get(f"/apps/{self.app}/appStoreVersions", limit=20), "appVersionState")
        self.info = self.editable(self.get(f"/apps/{self.app}/appInfos"), "state")

    @staticmethod
    def editable(rows, key):
        for r in rows:
            if r["attributes"].get(key) in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
                return r["id"]
        sys.exit("Keine Version in Vorbereitung – erst eine neue Version anlegen.")

    def get(self, path, **params):
        return self.asc.call("GET", path, **params)["data"]

    def exists(self, path):
        """Wie get, aber None statt Abbruch, solange es noch nichts gibt (404)."""
        try:
            return self.get(path)
        except SystemExit as e:
            if "→ 404" in str(e):
                return None
            raise

    def patch(self, kind, ident, attributes=None, relationships=None):
        data = {"type": kind, "id": ident}
        if attributes:
            data["attributes"] = attributes
        if relationships:
            data["relationships"] = relationships
        self.asc.call("PATCH", f"/{kind}/{ident}", {"data": data})

    def post(self, kind, attributes=None, relationships=None, included=None, path=None):
        body = {"data": {"type": kind, **({"attributes": attributes} if attributes else {}), **({"relationships": relationships} if relationships else {})}}
        if included:
            body["included"] = included
        return self.asc.call("POST", path or f"/{kind}", body)["data"]

    def texts(self):
        for kind, path in (("appStoreVersionLocalizations", f"/appStoreVersions/{self.version}/appStoreVersionLocalizations"),
                           ("appInfoLocalizations", f"/appInfos/{self.info}/appInfoLocalizations")):
            have = {loc["attributes"]["locale"]: loc["id"] for loc in self.get(path)}
            for lang, x in LANGS.items():
                description = (TEXTS / lang / "beschreibung.txt").read_text().strip()
                assert len(x["subtitle"]) <= 30 and len(x["keywords"]) <= 100 and len(x["promo"]) <= 170 and len(description) <= 4000, lang
                values = {"description": description, "keywords": x["keywords"], "promotionalText": x["promo"], "supportUrl": SUPPORT, "marketingUrl": MARKETING} \
                    if kind == "appStoreVersionLocalizations" else {"name": x["name"], "subtitle": x["subtitle"], "privacyPolicyUrl": PRIVACY}
                if lang in have:
                    self.patch(kind, have[lang], values)
                else:
                    parent = {"appStoreVersion": ref("appStoreVersions", self.version)} if kind == "appStoreVersionLocalizations" else {"appInfo": ref("appInfos", self.info)}
                    self.post(kind, {"locale": lang, **values}, parent)
        self.patch("appInfos", self.info, relationships={"primaryCategory": ref("appCategories", "UTILITIES")})
        self.patch("apps", self.app, {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"})
        self.patch("ageRatingDeclarations", self.info, {**dict.fromkeys(YES, True), **dict.fromkeys(NO, False), **dict.fromkeys(NONE, "NONE")})
        print("Texte, Kategorie und Altersfreigabe eingetragen")

    def release(self):
        number = re.search(r'MARKETING_VERSION: "([^"]+)"', (ROOT / "project.yml").read_text())[1]
        builds = self.asc.call("GET", "/builds", **{"filter[app]": self.app, "filter[preReleaseVersion.version]": number, "sort": "-uploadedDate", "limit": 1})["data"]
        if not builds or builds[0]["attributes"]["processingState"] != "VALID":
            sys.exit(f"Kein fertig verarbeiteter Build zu {number}")
        # Freigabe von Hand: nach bestandener Prüfung entscheidet die Person, wann die App erscheint
        self.patch("appStoreVersions", self.version, {"versionString": number, "copyright": f"{time.strftime('%Y')} Christoph Stoltz", "releaseType": "MANUAL"},
                   {"build": ref("builds", builds[0]["id"])})
        print(f"Version {number} mit Build {builds[0]['attributes']['version']}, Veröffentlichung von Hand")

    def sale(self):
        if not self.exists(f"/appPriceSchedules/{self.app}/manualPrices"):
            free = next(p for p in self.get(f"/apps/{self.app}/appPricePoints", **{"filter[territory]": "DEU", "limit": 200})
                        if float(p["attributes"]["customerPrice"]) == 0)
            self.post("appPriceSchedules", relationships={"app": ref("apps", self.app), "baseTerritory": ref("territories", "DEU"),
                      "manualPrices": {"data": [{"type": "appPrices", "id": "${p}"}]}},
                      included=[{"type": "appPrices", "id": "${p}", "attributes": {"startDate": None}, "relationships": {"appPricePoint": ref("appPricePoints", free["id"])}}])
            print("Preis: kostenlos")
        if not self.exists(f"/apps/{self.app}/appAvailabilityV2"):
            lands = [t["id"] for t in self.get("/territories", limit=200)]
            included = [{"type": "territoryAvailabilities", "id": "${%s}" % t, "attributes": {"available": t in COUNTRIES},
                         "relationships": {"territory": ref("territories", t)}} for t in lands]
            r = requests.post("https://api.appstoreconnect.apple.com/v2/appAvailabilities", headers=self.asc.headers(), timeout=60, json={
                "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": False}, "relationships": {"app": ref("apps", self.app),
                         "territoryAvailabilities": {"data": [{"type": i["type"], "id": i["id"]} for i in included]}}}, "included": included})
            if r.status_code >= 400:
                sys.exit(f"Länder → {r.status_code}: {r.text[:600]}")
            print("Länder:", ", ".join(sorted(COUNTRIES)))

    def review(self, file):
        d = json.loads(Path(file).read_text())
        notes = (TEXTS / "hinweise-pruefung.txt").read_text().strip()
        attributes = {"contactFirstName": d["firstName"], "contactLastName": d["lastName"], "contactPhone": d["phone"], "contactEmail": d["email"],
                      "demoAccountRequired": True, "demoAccountName": d.get("user", ""), "notes": notes}
        if d.get("password"):
            attributes["demoAccountPassword"] = d["password"]
        old = self.exists(f"/appStoreVersions/{self.version}/appStoreReviewDetail")
        if old:
            self.patch("appStoreReviewDetails", old["id"], attributes)
        else:
            self.post("appStoreReviewDetails", attributes, {"appStoreVersion": ref("appStoreVersions", self.version)})
        missing = [n for n in ("user", "password") if not d.get(n)]
        print("Angaben für die Prüfung eingetragen" + (f"; es fehlt noch: {', '.join(missing)}" if missing else ""))

    def shots(self):
        folder = ROOT / "build" / "bilder"
        locs = {x["attributes"]["locale"]: x["id"] for x in self.get(f"/appStoreVersions/{self.version}/appStoreVersionLocalizations")}
        for lang, (name, kind) in ((a, b) for a in LANGS for b in SHOTS.items()):
            loc = locs[lang]
            sets = {s["attributes"]["screenshotDisplayType"]: s["id"] for s in self.get(f"/appStoreVersionLocalizations/{loc}/appScreenshotSets")}
            files = [f for f in (folder / lang[:2] / f"{name}-{p}.png" for p in PAGES) if f.exists()]
            if not files:
                continue
            ident = sets.get(kind) or self.post("appScreenshotSets", {"screenshotDisplayType": kind},
                                                {"appStoreVersionLocalization": ref("appStoreVersionLocalizations", loc)})["id"]
            for old in self.get(f"/appScreenshotSets/{ident}/appScreenshots"):
                self.asc.call("DELETE", f"/appScreenshots/{old['id']}")
            order = []
            for f in files:
                data = f.read_bytes()
                shot = self.post("appScreenshots", {"fileName": f.name, "fileSize": len(data)}, {"appScreenshotSet": ref("appScreenshotSets", ident)})
                for op in shot["attributes"]["uploadOperations"]:
                    requests.request(op["method"], op["url"], headers={h["name"]: h["value"] for h in op["requestHeaders"]},
                                     data=data[op["offset"]:op["offset"] + op["length"]], timeout=120).raise_for_status()
                self.patch("appScreenshots", shot["id"], {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()})
                order.append(shot["id"])
            self.asc.call("PATCH", f"/appScreenshotSets/{ident}/relationships/appScreenshots", {"data": [{"type": "appScreenshots", "id": i} for i in order]})
            for _ in range(30):
                states = [s["attributes"]["assetDeliveryState"] for s in self.get(f"/appScreenshotSets/{ident}/appScreenshots")]
                if all(s["state"] in ("COMPLETE", "FAILED") for s in states):
                    break
                time.sleep(4)
            print(f"Bilder {lang} {name}: " + ", ".join(s["state"] + "".join(f" ({e.get('description')})" for e in s.get("errors") or []) for s in states))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--bilder", action="store_true")
    p.add_argument("--pruefung")
    a = p.parse_args()
    d = Draft()
    d.texts()
    d.sale()
    d.release()
    if a.pruefung:
        d.review(a.pruefung)
    if a.bilder:
        d.shots()
    print("Entwurf gespeichert. Eingereicht ist nichts.")


if __name__ == "__main__":
    main()
