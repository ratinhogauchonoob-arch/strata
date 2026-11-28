#!/usr/bin/env python3
"""motors-logs.py — what each engine does with each game, and where to find the missing code.

Reads the compat records Strata keeps for every game (what each engine did, which system
functions it was missing) from:
  * logs-games-motors/   diagnostics-*.txt from the "Report a bug" button, or <TITLE_ID>.json files
  * --data <folder>      a Strata "data" folder (reads data/compat/*.json), e.g. your own PC

Then, for every function Strata Engine (KytyPS5 fork) is missing, it looks in the source of
the other engines (ref/) for that function's NID and tells you the file and line.

Writes a table to the console and report.html in the Strata folder.

  python tools/motors-logs.py
  python tools/motors-logs.py --data "C:\\Strata\\data"
  python tools/motors-logs.py --game PPSA01234
"""
import argparse
import html
import json
import os
import re
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent          # the Strata folder
LOGS = ROOT / "logs-games-motors"
REF = ROOT.parent / "ref"                              # Strata-PV\ref: other engines, read only, not in git

# Strata engine ids → column names. "kyty" and "strata" both run Strata Engine's code base.
ENGINES = {
    "strata": "Strata Engine",
    "kyty": "KytyPS5",
    "ps5pcem": "PS5PCEM",
    "sharpemu": "SharpEmu",
    "anyps5": "AnyPS5",
}
OURS = ("strata", "kyty")

# Where to look for each engine's code. The first one is the code we change.
SOURCES = {
    "Strata Engine": ROOT / "engine" / "strata-engine",
    "AnyPS5": REF / "AnyPS5",
    "SharpEmu": REF / "SharpEmu",
    "PS5PCEM": REF / "PS5PCEM",
}
# Code from these can be copied into Strata Engine (same GPL-2.0). PS5PCEM is GPL-3.0: read it
# to understand what the function does, then write our own version.
COPY_OK = {"Strata Engine", "AnyPS5", "SharpEmu"}
CODE_EXT = {".cpp", ".cc", ".c", ".h", ".hpp", ".cs", ".zig", ".rs"}
NID_RX = re.compile(r'"([A-Za-z0-9+\-]{11})"')
NAME_RX = [
    re.compile(r'LIB_FUNC\("[^"]+",\s*([\w:]+)'),          # KytyPS5:  LIB_FUNC("nid", Ns::Name)
    re.compile(r'\.name\s*=\s*"([\w@.]+)"'),               # PS5PCEM:  .name = "sceXxx"
    re.compile(r'ExportName\s*=\s*"([\w@.]+)"'),           # SharpEmu: ExportName = "sceXxx"
    re.compile(r'"(sce\w+|_?Z\w+)"'),                      # anything that looks like a symbol name
]

COMPAT_BLOCK = re.compile(r"^=== compat: (.+?) ===\n(.*?)\n=== end compat ===", re.S | re.M)
HW_LINE = re.compile(r'"(?:name|cpu)"\s*:\s*"([^"]+)"')


def load_records(data_dirs, only=None):
    """Returns {key: {"title","title_id","attempts":[...]}} merged from every source, plus sources seen."""
    games, sources = {}, []

    def add(rec, origin):
        if not isinstance(rec, dict) or "attempts" not in rec:
            return
        key = rec.get("title_id") or rec.get("title") or "?"
        if only and only.lower() not in (key.lower(), (rec.get("title") or "").lower()):
            return
        g = games.setdefault(key, {"title": rec.get("title") or key, "title_id": rec.get("title_id", ""), "attempts": [], "from": set()})
        seen = {(a.get("engine"), a.get("when"), a.get("seconds")) for a in g["attempts"]}
        for a in rec.get("attempts", []):
            k = (a.get("engine"), a.get("when"), a.get("seconds"))
            if k not in seen:
                a = dict(a)
                a["_from"] = origin
                g["attempts"].append(a)
                seen.add(k)
        g["from"].add(origin)

    files = []
    if LOGS.exists():
        files += [p for p in LOGS.rglob("*") if p.is_file()]
    for d in data_dirs:
        c = Path(d) / "compat"
        files += sorted(c.glob("*.json")) if c.exists() else []
        if not c.exists():
            print(f"  ! {c} not found", file=sys.stderr)
    for p in files:
        origin = p.parent.name if p.parent != LOGS else p.stem
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        if p.suffix.lower() == ".json":
            if p.name == "engines.json":
                continue
            try:
                add(json.loads(text), origin)
                sources.append(p.name)
            except json.JSONDecodeError:
                pass
        elif p.suffix.lower() in (".txt", ".log"):
            blocks = COMPAT_BLOCK.findall(text)
            for _, body in blocks:
                try:
                    add(json.loads(body), origin)
                except json.JSONDecodeError:
                    pass
            if blocks:
                sources.append(p.name)
    return games, sources


def engine_state(attempts):
    """Best result of one engine on one game: (status, detail, missing functions of its newest release)."""
    attempts = sorted(attempts, key=lambda a: a.get("when", 0))
    worked = [a for a in attempts if a.get("worked")]
    newest = attempts[-1]
    rel = newest.get("release", "")
    missing = set()
    for a in attempts:
        if a.get("release", "") == rel:
            missing |= set((a.get("findings") or {}).get("missing_functions", []))
    if worked:
        best = max(worked, key=lambda a: a.get("seconds", 0))
        return "runs", f"ran {best.get('seconds', 0)} s", missing
    f = newest.get("findings") or {}
    why = f.get("reason") or f.get("last_error") or (f"exit {newest.get('code')}" if newest.get("code") is not None else "")
    return "fails", f"closed after {newest.get('seconds', 0)} s" + (f": {why}" if why else ""), missing


def index_sources(wanted):
    """{nid: {engine: (file, line, name)}} for the NIDs we care about."""
    found = {n: {} for n in wanted}
    if not wanted:
        return found
    for eng, base in SOURCES.items():
        if not base.exists():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = [d for d in dirnames if d not in (".git", "3rdparty", "_Build", "build", "bin", "obj", "zig-out", ".zig-cache")
                           and "test" not in d.lower()]
            for fn in filenames:
                p = Path(dirpath) / fn
                if p.suffix.lower() not in CODE_EXT:
                    continue
                try:
                    lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
                except OSError:
                    continue
                for i, line in enumerate(lines):
                    for nid in NID_RX.findall(line):
                        if nid in found and eng not in found[nid]:
                            window = " ".join(lines[max(0, i - 3): i + 7])
                            name = ""
                            for rx in NAME_RX:
                                m = rx.search(line) or rx.search(window)
                                if m:
                                    name = m.group(1).split("::")[-1]
                                    break
                            found[nid][eng] = (os.path.relpath(p, ROOT.parent).replace("\\", "/"), i + 1, name)
    return found


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", action="append", default=[], help="a Strata data folder (can repeat)")
    ap.add_argument("--game", help="only this title ID or title")
    ap.add_argument("--no-html", action="store_true")
    args = ap.parse_args()

    games, sources = load_records(args.data, args.game)
    if not games:
        print("No game records found. Put diagnostics-*.txt or <TITLE_ID>.json files in logs-games-motors/,")
        print('or point to a Strata data folder:  python motors-logs.py --data "C:\\Strata\\data"')
        return 1

    rows, wanted = [], set()
    for key, g in sorted(games.items(), key=lambda kv: kv[1]["title"].lower()):
        by_eng = {}
        for a in g["attempts"]:
            by_eng.setdefault(a.get("engine", "?"), []).append(a)
        states = {e: engine_state(at) for e, at in by_eng.items()}
        ours = [states[e] for e in OURS if e in states]
        ours_runs = any(s[0] == "runs" for s in ours)
        ours_missing = set().union(*(s[2] for s in ours)) if ours else set()
        others_run = [ENGINES.get(e, e) for e, s in states.items() if e not in OURS and s[0] == "runs"]
        if not ours_runs:
            wanted |= ours_missing
        rows.append({"key": key, "g": g, "states": states, "ours_runs": ours_runs, "missing": ours_missing, "others_run": others_run})

    where = index_sources(wanted)

    # Most useful first: games another engine runs and ours doesn't.
    rows.sort(key=lambda r: (r["ours_runs"], not r["others_run"], -len(r["missing"]), r["g"]["title"].lower()))
    cols = [e for e in ENGINES if any(e in r["states"] for r in rows)]

    print(f"\n{len(rows)} game(s) from {len(set(sources))} file(s)\n")
    for r in rows:
        g = r["g"]
        print(f"■ {g['title']}  {g['title_id']}")
        for e in cols:
            if e in r["states"]:
                st, detail, miss = r["states"][e]
                mark = "OK  " if st == "runs" else "FAIL"
                extra = f"  · {len(miss)} missing" if miss and st != "runs" else ""
                print(f"   {mark} {ENGINES[e]:<13} {detail[:90]}{extra}")
        if not r["ours_runs"] and r["missing"]:
            print("   Missing in Strata Engine:")
            for nid in sorted(r["missing"]):
                hits = where.get(nid, {})
                if "Strata Engine" in hits:
                    f, ln, name = hits["Strata Engine"]
                    print(f"     ✓ {nid} {name or ''} — already in {f}:{ln} (test again)")
                    continue
                refs = [(e, *hits[e]) for e in SOURCES if e != "Strata Engine" and e in hits]
                if not refs:
                    print(f"     · {nid} — not found in any engine yet")
                for e, f, ln, name in refs:
                    how = "copy/port" if e in COPY_OK else "read only (GPL-3.0)"
                    print(f"     → {nid} {name or ''} — {e}: {f}:{ln}  [{how}]")
        print()

    if not args.no_html:
        out = ROOT / "report.html"
        out.write_text(render_html(rows, cols, where, sources), encoding="utf-8")
        print(f"Report: {out}")
    missing_refs = [e for e, p in SOURCES.items() if not p.exists()]
    if missing_refs:
        print("Note: not on this PC: " + ", ".join(missing_refs) + f"  (put them in {REF})")
    return 0


def render_html(rows, cols, where, sources):
    e = html.escape
    head = "".join(f"<th>{e(ENGINES[c])}</th>" for c in cols)
    body = []
    for r in rows:
        g = r["g"]
        cells = []
        for c in cols:
            if c in r["states"]:
                st, detail, _ = r["states"][c]
                cells.append(f'<td class="{st}" title="{e(detail)}">{"✔ runs" if st == "runs" else "✖ " + e(detail[:60])}</td>')
            else:
                cells.append('<td class="none">—</td>')
        body.append(f'<tr><td><b>{e(g["title"])}</b><br><small>{e(g["title_id"])}</small></td>{"".join(cells)}</tr>')
        if not r["ours_runs"] and r["missing"]:
            items = []
            for nid in sorted(r["missing"]):
                hits = where.get(nid, {})
                if "Strata Engine" in hits:
                    f, ln, name = hits["Strata Engine"]
                    items.append(f"<li class='done'><code>{e(nid)}</code> {e(name)} — already in <code>{e(f)}:{ln}</code> (test again)</li>")
                    continue
                refs = [(x, *hits[x]) for x in SOURCES if x != "Strata Engine" and x in hits]
                if not refs:
                    items.append(f"<li><code>{e(nid)}</code> — not found in any engine yet</li>")
                for x, f, ln, name in refs:
                    tag = "copy/port" if x in COPY_OK else "read only (GPL-3.0)"
                    items.append(f"<li><code>{e(nid)}</code> <b>{e(name)}</b> — {e(x)}: <code>{e(f)}:{ln}</code> <span class='tag'>{tag}</span></li>")
            body.append(f'<tr class="miss"><td colspan="{len(cols) + 1}">Missing in Strata Engine:<ul>{"".join(items)}</ul></td></tr>')
    when = datetime.now().strftime("%Y-%m-%d %H:%M")
    return f"""<!doctype html><html lang="en"><meta charset="utf-8"><title>Strata Engine — games × engines</title>
<style>
body{{font:14px/1.45 system-ui,sans-serif;background:#0e0f12;color:#e8e8ea;margin:32px}}
h1{{font-size:22px;margin:0 0 4px}} p{{color:#9a9ca3;margin:0 0 20px}}
table{{border-collapse:collapse;width:100%}} th,td{{border-bottom:1px solid #24262c;padding:8px 10px;text-align:left;vertical-align:top}}
th{{color:#9a9ca3;font-weight:600;font-size:12px;text-transform:uppercase;letter-spacing:.06em}}
td.runs{{color:#3fcf8e}} td.fails{{color:#ff7a59}} td.none{{color:#55575e}}
tr.miss td{{background:#14161b;font-size:13px}} ul{{margin:6px 0 0;padding-left:18px}} li{{margin:2px 0}}
li.done{{color:#3fcf8e}} code{{background:#1c1f26;padding:1px 5px;border-radius:4px}} small{{color:#9a9ca3}}
.tag{{font-size:11px;color:#9a9ca3;border:1px solid #33363d;border-radius:10px;padding:0 6px}}
</style>
<h1>Strata Engine — games × engines</h1>
<p>{len(rows)} game(s) from {len(set(sources))} file(s) · {when}. Games another engine runs and Strata Engine doesn't come first.</p>
<table><tr><th>Game</th>{head}</tr>{"".join(body)}</table></html>"""


if __name__ == "__main__":
    sys.exit(main())
