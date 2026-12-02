#!/usr/bin/env python3
"""Lists texts of the code (L("…")) that Sources/WinEx/Localization/English*.swift (English.swift and
its part files English+….swift) don't translate, translations whose text is gone from the code, and
keys translated twice (in one file or in two). Run after adding interface texts."""
import re, glob, os, sys
os.chdir(os.path.join(os.path.dirname(__file__), '..'))

def literals(src, start):
    # L("…" — the key literal, escapes and all (keys don't contain interpolations)
    out = []
    for m in re.finditer(r'\bL\("', src):
        i = m.end(); key = ''
        while src[i] != '"':
            key += src[i:i+2] if src[i] == '\\' else src[i]
            i += 2 if src[i] == '\\' else 1
        out.append(key)
    return out

used = set()
for f in glob.glob('Sources/WinEx/**/*.swift', recursive=True):
    if '/Debug/' in f or os.path.basename(f).startswith('English'): continue
    used.update(literals(open(f).read(), 0))
# key -> the files translating it (a file twice if it has the key twice)
files = {}
for f in sorted(glob.glob('Sources/WinEx/Localization/English*.swift')):
    for k in re.findall(r'^\s*"((?:[^"\\]|\\.)*)":', open(f).read(), flags=re.M):
        files.setdefault(k, []).append(os.path.basename(f))
translated = set(files)
# A key twice in one file crashes WinEx in English (a dictionary literal with duplicate keys);
# in two files one of the texts is silently lost
duplicates = sorted(k for k in files if len(files[k]) > 1)
for k in duplicates: print('twice:  ', k, '(' + ', '.join(files[k]) + ')')
missing = sorted(used - translated)
unused = sorted(translated - used)
for k in missing: print('missing:', k)
for k in unused: print('unused: ', k)
print(f'{len(used)} texts, {len(missing)} missing, {len(unused)} unused')
sys.exit(1 if missing or duplicates else 0)
