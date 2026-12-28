#!/usr/bin/env python3
"""Fail when a UI string in App/ has no translation, or languages disagree on keys."""
import re
import sys
from pathlib import Path

LANGS = ["zh-Hant", "zh-Hans", "en", "ja", "ko"]
ENTRY = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=', re.M)
LITERAL = re.compile(r'"((?:[^"\\\n]|\\\((?:[^()]|\([^()]*\))*\)|\\.)*)"')
SLOT = re.compile(r'\\\((?:[^()]|\([^()]*\))*\)|%(?:\d\$)?(?:@|lld|ld|d)')
CJK = re.compile(r'[\u4e00-\u9fff]')


def norm(key):
    return SLOT.sub("%*", key.replace("%%", "%"))


failed = False
keys = {}
for lang in LANGS:
    for table in ("Localizable", "Errors"):
        text = Path(f"App/{lang}.lproj/{table}.strings").read_text(encoding="utf-8")
        keys[lang, table] = {norm(k) for k in ENTRY.findall(text)}
for table in ("Localizable", "Errors"):
    union = set().union(*(keys[l, table] for l in LANGS))
    for lang in LANGS:
        for key in sorted(union - keys[lang, table]):
            print(f"{lang}/{table}: missing {key}")
            failed = True

known = keys["en", "Localizable"] | keys["en", "Errors"]
for root in ("App", "Sources"):
    for path in sorted(Path(root).rglob("*.swift")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = line.split("//")[0] if not line.strip().startswith("//") else ""
            if "LocalizedStringResource = " in code or "@Parameter" in code:
                continue
            for literal in LITERAL.findall(code):
                text = SLOT.sub("", literal)
                # Single separators such as "、" or "：" need no translation.
                if CJK.search(text) and norm(literal) not in known:
                    print(f"{path}:{number}: untranslated {literal}")
                    failed = True
sys.exit(1 if failed else 0)
