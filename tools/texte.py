#!/usr/bin/env python3
"""Prüft die Übersetzungen: Jeder deutsche Text im Programm braucht in jeder Sprache einen Eintrag mit denselben Platzhaltern.
Aufruf: tools/texte.py [--fehlend]   (--fehlend: nur die fehlenden Texte ausgeben)"""
import glob, json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
LANGS = {'en': 2, 'fr': 2, 'nl': 2, 'pl': 3, 'it': 2, 'es': 2, 'da': 2, 'sv': 2, 'cs': 3}
STR = r'"((?:[^"\\]|\\.)*)"'


def used():
    one, many = {}, {}
    files = glob.glob(ROOT + '/app/src/main/java/**/*.kt', recursive=True) + glob.glob(ROOT + '/App/**/*.swift', recursive=True) + glob.glob(ROOT + '/Shared/**/*.swift', recursive=True) + glob.glob(ROOT + '/Widget/**/*.swift', recursive=True) + glob.glob(ROOT + '/Kit/Sources/**/*.swift', recursive=True)
    for f in files:
        s = open(f).read()
        for m in re.finditer(r'(?<![\w.])t\(' + STR, s):
            one[json.loads('"' + m[1] + '"')] = 1
        for m in re.finditer(r'(?<![\w.])tn\(' + STR + r',\s*' + STR, s):
            many[json.loads('"' + m[2] + '"')] = json.loads('"' + m[1] + '"')
    return list(one), many


def holders(s):
    return sorted(re.findall(r'%(?:\d\$)?[ds%]', s))


one, many = used()
bad = 0
missing = {}
for lang, forms in LANGS.items():
    path = next(p for p in (ROOT + f'/app/src/main/assets/lang/{lang}.json', ROOT + f'/Shared/lang/{lang}.json') if os.path.isdir(os.path.dirname(p)))
    d = json.load(open(path)) if os.path.exists(path) else {}
    for k in one:
        if not isinstance(d.get(k), str):
            missing[k] = None
        elif holders(d[k]) != holders(k):
            print(lang, 'Platzhalter:', k, '→', d[k]); bad += 1
    for k, single in many.items():
        if not isinstance(d.get(k), list) or len(d[k]) != forms:
            missing[k] = single
        elif any(holders(x) != holders(k) for x in d[k]):
            print(lang, 'Platzhalter:', k, '→', d[k]); bad += 1
if '--fehlend' in sys.argv:
    print(json.dumps(missing, ensure_ascii=False, indent=0))
elif missing or bad:
    print(len(missing), 'Texte ohne Übersetzung, z. B.:', *list(missing)[:10], sep='\n  ')
    sys.exit(1)
else:
    print(len(one) + len(many), 'Texte in', len(LANGS) + 1, 'Sprachen vollständig.')
