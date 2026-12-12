#!/usr/bin/env python3
"""Void's translatable text.

  tools/strings.py            write Localizations/en.lproj/Localizable.strings (every string people read)
  tools/strings.py --check xx list the strings Localizations/xx.lproj/Localizable.strings doesn't have yet
  tools/strings.py --pseudo D write a pseudo-translation (every string in ⟦ ⟧) to D/Localizable.strings, for testing

Covered: the dashboard and quick look (SwiftUI labels, buttons, settings, cards, page names), menus, the delivery
panel, the tour and the Guide page. Not yet: what Void says in its bubble, and text built from parts ("3 files").
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Sources")
LIT = r'"((?:[^"\\]|\\.)*)"'

CALLS = re.compile(r'\b(?:Text|Button|Toggle|Label|Menu|Picker|TextField|Section|L)\(\s*' + LIT)
HELP = re.compile(r'\.help\(\s*' + LIT)
NAMED = re.compile(r'\b(?:title|detail|subtitle):\s*' + LIT)
HEADER = re.compile(r'PageHeader\(\.\w+,\s*' + LIT)
TUPLE = re.compile(r'\(\s*(?:nil|' + LIT + r')\s*,\s*' + LIT + r'\s*\)')
MENU = re.compile(r'\b(?:addItem|info)\(\w+,\s*' + LIT)
RETURN = re.compile(r'return\s+' + LIT)
PROP = re.compile(r'(?:var|func)\s+(\w+)')
SECTION = re.compile(r'(\w+)\s*=\s*' + LIT)
WANTED_PROPS = {"title", "detail", "text"}       # not "line", "say", "praise": those are Void speaking


UI_LINE = re.compile(r'\b(?:Text|Button|Label|Menu|Toggle|Picker|TextField|Section|PageHeader|SettingRow|Card|L|info|addItem|group|chip|'
                     r'gesture|shortcut|focusButton)\(|\.help\(|\b(?:title|detail|subtitle):')
ANY = re.compile(LIT)


def keep(s):
    return s and "\\(" not in s and any(c.isalpha() for c in s) and not re.fullmatch(r'[\w.]+\.[\w.]+', s)


def label_like(s):
    """Words people read, not ids, symbol names or settings keys."""
    if not keep(s) or re.fullmatch(r'[a-z0-9]+(?:[.-][a-z0-9]+)+', s) or re.fullmatch(r'[a-z][A-Za-z0-9]*', s):
        return False
    return s[0].isupper() or " " in s or any(ord(c) > 127 for c in s)


def collect():
    found = set()
    for name in sorted(os.listdir(SRC)):
        if not name.endswith(".swift"):
            continue
        prop, in_sections = None, False
        for line in open(os.path.join(SRC, name), encoding="utf-8"):
            for rx in (CALLS, HELP, NAMED, HEADER, MENU):
                found.update(m.group(1) for m in rx.finditer(line))
            # Labels picked in code ("a ? "On" : "Off"") on lines that show text.
            if UI_LINE.search(line) and "say(" not in line and "remark(" not in line and "check(" not in line:
                found.update(m.group(1) for m in ANY.finditer(line) if label_like(m.group(1)))
            if name == "Guide.swift":
                for m in TUPLE.finditer(line):
                    found.update(g for g in m.groups() if g)
            m = PROP.search(line)
            if m:
                prop = m.group(1)
            if prop in WANTED_PROPS:
                found.update(r.group(1) for r in RETURN.finditer(line))
            if "enum DashSection" in line:
                in_sections = True
            elif in_sections and line.strip().startswith("case "):
                found.update(g.group(2) for g in SECTION.finditer(line))
            elif in_sections and line.strip().startswith("var "):
                in_sections = False
    return sorted(s for s in found if keep(s))


def entry(k, v):
    return f'"{k}" = "{v}";'


def read(path):
    out = {}
    if os.path.exists(path):
        for m in re.finditer(LIT + r'\s*=\s*' + LIT + r'\s*;', open(path, encoding="utf-8").read()):
            out[m.group(1)] = m.group(2)
    return out


def main():
    keys = collect()
    if len(sys.argv) > 2 and sys.argv[1] == "--check":
        have = read(os.path.join(ROOT, "Localizations", sys.argv[2] + ".lproj", "Localizable.strings"))
        missing = [k for k in keys if k not in have]
        print(f"{len(keys) - len(missing)} of {len(keys)} translated")
        for k in missing:
            print(entry(k, k))
        return
    if len(sys.argv) > 2 and sys.argv[1] == "--pseudo":
        os.makedirs(sys.argv[2], exist_ok=True)
        with open(os.path.join(sys.argv[2], "Localizable.strings"), "w", encoding="utf-8") as f:
            f.write("\n".join(entry(k, "⟦" + k + "⟧") for k in keys) + "\n")
        print(f"pseudo-translation: {len(keys)} strings")
        return
    out = os.path.join(ROOT, "Localizations", "en.lproj")
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "Localizable.strings"), "w", encoding="utf-8") as f:
        f.write("/* Void's text in English, made by tools/strings.py. To translate, copy this folder to\n"
                "   Localizations/<language code>.lproj and change the right-hand side of each line. */\n\n")
        f.write("\n".join(entry(k, k) for k in keys) + "\n")
    print(f"wrote {len(keys)} strings to Localizations/en.lproj/Localizable.strings")


if __name__ == "__main__":
    main()
