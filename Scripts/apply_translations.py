#!/usr/bin/env python3
"""Schreibt die englischen Übersetzungen aus translations_en.py in den String-Katalog.
Prüft, dass Platzhalter (%@, %lld …) in beiden Sprachen übereinstimmen."""
import json, os, re, sys

sys.path.insert(0, os.path.dirname(__file__))
from translations_en import EN

CATALOG = os.path.join(os.path.dirname(__file__), '..', 'NotchCove', 'Localizable.xcstrings')
PLACEHOLDER = re.compile(r'%(?:\d+\$)?(?:lld|ld|d|@|f|\.\d+f)')

catalog = json.load(open(CATALOG, encoding='utf-8'))
missing, mismatched, applied = [], [], 0
for key, entry in catalog['strings'].items():
    if key == '' or entry.get('shouldTranslate') is False:
        continue
    english = EN.get(key)
    if english is None:
        missing.append(key)
        continue
    if sorted(PLACEHOLDER.findall(key)) != sorted(PLACEHOLDER.findall(english)):
        mismatched.append((key, english))
        continue
    entry.setdefault('localizations', {})['en'] = {'stringUnit': {'state': 'translated', 'value': english}}
    applied += 1

json.dump(catalog, open(CATALOG, 'w', encoding='utf-8'), ensure_ascii=False, indent=2, sort_keys=True)
print(f'übersetzt: {applied}, fehlend: {len(missing)}, Platzhalter-Fehler: {len(mismatched)}')
for key in missing:
    print('  fehlt:', json.dumps(key, ensure_ascii=False))
for key, english in mismatched:
    print('  Platzhalter:', key, '→', english)
sys.exit(1 if missing or mismatched else 0)
