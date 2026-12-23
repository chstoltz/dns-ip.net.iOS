#!/usr/bin/env python3
"""Zeichnet die Antworten der lokalen Testinstanz auf (dns-ip.net/tests/server.sh, erfundene Daten), damit die App im Simulator ohne Server läuft.
Aufruf: tools/aufnahme.py ZIEL.json [de|en] [Konto]"""
import json, sys, urllib.request

BASE = 'http://127.0.0.1:8180/api/v1/'
out, lang, user = sys.argv[1], (sys.argv[2:] or ['de'])[0], (sys.argv[3:] or ['demo'])[0]


def call(method, path, body=None, token=None):
    r = urllib.request.Request(BASE + path, method=method, data=None if body is None else json.dumps(body).encode(),
                               headers={'Content-Type': 'application/json', 'Accept-Language': lang} | ({'Authorization': 'Bearer ' + token} if token else {}))
    return json.load(urllib.request.urlopen(r))


token = call('POST', 'app/signin', {'username': user, 'password': 'Test-1234', 'device': 'iPhone', 'platform': 'ios'})['data']['token']
paths = ['app', 'hosts', 'hosts/1', 'hosts/3', 'hosts/1/history', 'domains', 'tickets?status=active', 'tickets?status=closed', 'tickets/1', 'me', 'me/tokens', 'me/apps', 'me/2fa']
if user != 'demo':
    paths += ['users', 'users/3']
data = {}
for p in paths:
    try:
        data['GET ' + p] = call('GET', p, token=token)
    except urllib.error.HTTPError as e:
        print(p, e.code)
call('DELETE', 'app', {}, token)
data['GET app']['data']['push'] |= {'active': True, 'types': ['monitor', 'ticket']}
text = json.dumps(data, ensure_ascii=False)
if lang == 'en':
    for a, b in {'zuhause': 'home', 'ferienhaus': 'cabin', 'garten': 'garden', 'werkstatt': 'workshop', 'buero': 'office', 'Router im Ferienhaus meldet sich nicht': 'Router at the cabin is silent',
                 'Seit gestern kommt kein Update mehr. Woran kann das liegen?': 'No updates since yesterday. What could be the reason?',
                 'Bitte prüfe, ob der Router Strom und Internet hat. In den letzten 24 Stunden kam bei uns keine Anfrage an.': 'Please check that the router has power and internet. We received no request in the last 24 hours.'}.items():
        text = text.replace(a, b)
open(out, 'w').write(text)
print(len(data), 'Antworten')
