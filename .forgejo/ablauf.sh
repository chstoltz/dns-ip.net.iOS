#!/bin/bash
# Ablauf im Forgejo-Runner: ablauf.sh pruefen (siehe .forgejo/workflows)
. /w/ERPel.Werkzeuge/runner/werkzeug.sh
cd "$(dirname "$0")/.."
case $1 in
pruefen)
  # Die App selbst lässt sich nur mit Xcode bauen (Xcode Cloud bzw. GitHub), hier laufen Logik und Prüfskript
  schritt "Logik (Kit)" swift test --package-path Kit
  schritt Übersetzungen python3 tools/texte.py
  ;;
esac
