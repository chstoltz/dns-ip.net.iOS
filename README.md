<p align="center"><img src="docs/bilder/logo.png" width="110" alt="Logo von dns-ip.net"></p>
<h1 align="center">dns-ip.net für iPhone und iPad</h1>
<p align="center"><strong>Deine Hosts immer im Blick.</strong></p>

<p align="center">
<img src="docs/bilder/iphone-hosts.png" width="23%" alt="Alle Hosts">
<img src="docs/bilder/iphone-host.png" width="23%" alt="Ein Host mit Adressen">
<img src="docs/bilder/iphone-history.png" width="23%" alt="Verlauf der Updates">
<img src="docs/bilder/iphone-login.png" width="23%" alt="Anmeldung per QR-Code">
</p>
<p align="center"><sub>Alle Bilder zeigen erfundene Daten.</sub></p>

Die App zu [dns-ip.net](https://www.dns-ip.net), dem kostenlosen Dynamic-DNS-Dienst. Fällt dein Anschluss zu Hause aus, erfährst du es per
Mitteilung und nicht erst, wenn du darauf zugreifen willst.

## Funktionen

- **Auf einen Blick:** alle Hosts mit IPv4 und IPv6, Probleme stehen oben
- **Mitteilungen:** wenn ein Host kein Update mehr schickt, seine Adresse wechselt oder der Support antwortet
- **Widget** für Home- und Sperrbildschirm
- **Dein iPhone als Host:** Adresse mit einem Fingertipp melden
- **Router einrichten:** Token erzeugen und fertige Update-Adresse kopieren
- **Alles zum Konto:** Zwei-Faktor-Anmeldung, Tokens, Tickets, verbundene Apps; für Unteradmins und Admins auch die betreuten Konten
- **Geschützt:** Sperre mit Face ID, Touch ID oder Code
- **Zehn Sprachen,** hell und dunkel

Keine Werbung, keine Nutzungsstatistik, keine fremden Bibliotheken.

<p align="center"><img src="docs/bilder/ipad-host.png" width="600" alt="Host auf dem iPad"></p>

## Installation

Du brauchst **iOS oder iPadOS 17 oder neuer** und ein kostenloses Konto bei dns-ip.net.

1. Die App aus dem App Store laden, sobald sie dort erschienen ist. Den Link findest du dann auf [www.dns-ip.net/app](https://www.dns-ip.net/app).
2. Am Computer unter **Konto › Apps für Android und iPhone** einen QR-Code erzeugen und mit der App scannen. Oder mit Benutzername und Kennwort anmelden.
3. Mitteilungen erlauben und bei jedem Host festlegen, ab wann du gewarnt werden willst.

## Dokumentation

Swift und SwiftUI, Daten über die [REST-API](https://www.dns-ip.net/apidocs) von dns-ip.net.

| Ordner | Inhalt |
|---|---|
| `Kit/` | Logik ohne Oberfläche; Tests laufen auch unter Linux |
| `App/`, `Widget/`, `Shared/` | Oberfläche, Widget, gemeinsame Teile und Übersetzungen |
| `docs/appstore/` | Texte und Angaben für den App Store |
| `project.yml` | Beschreibung des Xcode-Projekts für [XcodeGen](https://github.com/yonaskolb/XcodeGen) |
| `tools/` | Bauen, Signieren, Hochladen |

### Bauen und veröffentlichen

Entwickelt wird unter Linux. Übersetzt wird bei GitHub (öffentliches Repository `chstoltz/dns-ip.net.iOS`, kostenlos), signiert und
hochgeladen im Forgejo-Runner. Zertifikat und Schlüssel liegen nur dort als Secrets; GitHub sieht sie nicht.

```bash
swift test --package-path Kit                    # Tests der Logik
tools/texte.py                                   # fehlt eine Übersetzung?
git push origin main && git push github main     # Forgejo (prüft) und GitHub
gh workflow run ios.yml -R chstoltz/dns-ip.net.iOS --ref main      # baut unsigniert, legt DnsIp-unsigniert.zip an die Vorabversion ios-unsigniert
# danach in Forgejo: Actions → Apple → Workflow ausführen, Schritt „testflight“ (signiert und lädt zu TestFlight hoch)
python3 -I tools/appstore.py --bilder            # Texte und Bilder als Entwurf eintragen (braucht die Zugänge auf dem eigenen Rechner)
```

Die Buildnummer vergibt GitHub (Nummer des Laufs + 10). `tools/mac.sh` baut weiterhin auf einem eigenen Mac, falls einer per SSH
erreichbar ist (`DNSIP_MAC`); für Bildschirmfotos im Simulator ist das der einzige Weg.

`tools/apple.py` legt vorher Kennungen, Berechtigungen und Testgruppe bei Apple an; die App selbst muss einmal in App Store Connect angelegt
werden. Zur Prüfung reicht kein Skript etwas ein: Das bleibt ein bewusster Klick.

Die Version steht in `RELEASE` (JJJJ.MM.X.Y): X zählt neue Funktionen, Y Fehlerbehebungen.

## Lizenz

© Christoph Stoltz. Alle Rechte vorbehalten.
