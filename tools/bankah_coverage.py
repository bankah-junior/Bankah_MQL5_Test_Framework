#!/usr/bin/env python3
"""
bankah_coverage.py - JaCoCo-style code coverage for MQL5 (function + branch level).

Workflow
  1. instrument : insert BankahCoverageHit(<id>) calls into your production .mqh/.mq5 files
                  (originals are backed up; line numbers are preserved)
  2. compile + run the tests in MetaTrader (RunAllTests script or EA) -> bankah_coverage.csv
  3. report     : build HTML / JaCoCo-style XML / text reports from the csv
  4. restore    : put your original files back (ALWAYS do this before shipping)

Only the Python standard library is used.  Python 3.8+.
"""
import argparse
import fnmatch
import html
import json
import os
import re
import shutil
import sys
from collections import OrderedDict
from datetime import datetime
from xml.sax.saxutils import quoteattr

MARKER = "BANKAH-COVERAGE-INSTRUMENTED"
COVERAGE_INCLUDE = "#include <Bankah/Test/BankahCoverage.mqh> // " + MARKER
HIT_CALL = "BankahCoverageHit({id});"
STATE_DIR_NAME = ".bankah_coverage"
DEFAULT_MANIFEST_REL = "Bankah/Test/BankahCoverageManifest.mqh"
DEFAULT_EXCLUDES = ["Bankah/Test/*", "Bankah/Tests/*"]
SOURCE_SUFFIXES = (".mqh", ".mq5")

CONTROL_KEYWORDS = {"if", "for", "while", "switch"}
BRACELESS_KEYWORDS = {"if", "for", "while"}
STATEMENT_KEYWORDS = {"if", "for", "while", "do", "switch"}
TYPE_KEYWORDS = {"class", "struct", "interface", "enum", "namespace", "union"}
FUNCTION_TRAILERS = {"const", "override", "final", "volatile"}


class ParseError(Exception):
    pass


# ---------------------------------------------------------------------------
# File encoding helpers (MetaEditor may save UTF-16 with BOM or UTF-8)
# ---------------------------------------------------------------------------
def read_text(path):
    with open(path, "rb") as handle:
        raw = handle.read()
    if raw.startswith(b"\xff\xfe") or raw.startswith(b"\xfe\xff"):
        return raw.decode("utf-16"), "utf-16"
    if raw.startswith(b"\xef\xbb\xbf"):
        return raw[3:].decode("utf-8"), "utf-8-sig"
    try:
        return raw.decode("utf-8"), "utf-8"
    except UnicodeDecodeError:
        return raw.decode("cp1252", errors="replace"), "cp1252"


def write_text(path, text, encoding):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(text.encode(encoding))


# ---------------------------------------------------------------------------
# Tokenizer
# ---------------------------------------------------------------------------
class Token:
    __slots__ = ("kind", "text", "start", "end", "line")

    def __init__(self, kind, text, start, end, line):
        self.kind, self.text, self.start, self.end, self.line = kind, text, start, end, line

    def __repr__(self):
        return "Token(%s,%r)" % (self.kind, self.text)


IDENT_RE = re.compile(r"[A-Za-z_][A-Za-z_0-9]*")
NUMBER_RE = re.compile(r"[0-9][0-9A-Za-z_.]*")


def tokenize(src):
    """Splits MQL5 source into ws / comment / preproc / string / ident / number / punct tokens."""
    tokens = []
    n = len(src)
    state = {"i": 0, "line": 1, "line_start": True}

    def add(kind, end):
        i = state["i"]
        text = src[i:end]
        tokens.append(Token(kind, text, i, end, state["line"]))
        state["line"] += text.count("\n")
        if kind == "ws":
            if "\n" in text:
                state["line_start"] = True
        else:
            state["line_start"] = False
        state["i"] = end

    while state["i"] < n:
        i = state["i"]
        c = src[i]
        if c in " \t\r\n\f\v":
            j = i
            while j < n and src[j] in " \t\r\n\f\v":
                j += 1
            add("ws", j)
        elif src.startswith("//", i):
            j = src.find("\n", i)
            add("comment", n if j == -1 else j)
        elif src.startswith("/*", i):
            j = src.find("*/", i + 2)
            add("comment", n if j == -1 else j + 2)
        elif c == "#" and state["line_start"]:
            j = i
            while True:
                k = src.find("\n", j)
                if k == -1:
                    j = n
                    break
                if src[k - 1:k] == "\\" or src[k - 2:k] == "\\\r":
                    j = k + 1
                    continue
                j = k
                break
            add("preproc", j)
        elif c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                j += 1
            add("string", min(j + 1, n))
        else:
            m = IDENT_RE.match(src, i)
            if m:
                add("ident", m.end())
                continue
            m = NUMBER_RE.match(src, i)
            if m:
                add("number", m.end())
                continue
            add("punct", i + 2 if src.startswith("::", i) else i + 1)
    return tokens


def coverage_off_ranges(tokens):
    """Ranges between '// coverage:off' and '// coverage:on' comments are not instrumented."""
    ranges, start = [], None
    for tok in tokens:
        if tok.kind != "comment":
            continue
        if "coverage:off" in tok.text and start is None:
            start = tok.start
        elif "coverage:on" in tok.text and start is not None:
            ranges.append((start, tok.start))
            start = None
    if start is not None:
        ranges.append((start, float("inf")))
    return ranges


# ---------------------------------------------------------------------------
# Instrumenter
# ---------------------------------------------------------------------------
def _match_parens(sig):
    match, stack = {}, []
    for index, tok in enumerate(sig):
        if tok.kind != "punct":
            continue
        if tok.text == "(":
            stack.append(index)
        elif tok.text == ")" and stack:
            opener = stack.pop()
            match[opener] = index
            match[index] = opener
    return match


def _find_function(sig, match, brace_index):
    """Returns (name, name_token) when the '{' at brace_index opens a function body, else None."""
    q = brace_index - 1
    while q >= 0 and sig[q].text in FUNCTION_TRAILERS:
        q -= 1
    if q < 0 or sig[q].text != ")" or q not in match:
        return None
    close = q
    while True:
        opener = match.get(close)
        if opener is None:
            return None
        r = opener - 1
        if r < 0:
            return None
        if sig[r].kind == "ident":
            name_token = sig[r]
            parts = [sig[r].text]
            r -= 1
            while r >= 1 and sig[r].text == "::" and sig[r - 1].kind == "ident":
                parts.insert(0, sig[r - 1].text)
                name_token = sig[r - 1]
                r -= 2
            if r >= 0 and sig[r].text == "~":
                parts[-1] = "~" + parts[-1]
                r -= 1
            name = "::".join(parts)
        else:
            k, pieces = r, []
            while k >= 0 and len(pieces) < 4 and sig[k].text != "operator":
                pieces.insert(0, sig[k].text)
                k -= 1
            if k < 0 or sig[k].text != "operator":
                return None
            name, name_token, r = "operator" + "".join(pieces), sig[k], k - 1
        before = sig[r] if r >= 0 else None
        if before is not None and before.text == ",":
            # constructor initializer list element: "m_a(1), m_b(2) {"
            if r - 1 >= 0 and sig[r - 1].text == ")":
                close = r - 1
                continue
            return None
        if before is not None and before.text == ":":
            k = r - 1
            while k >= 0 and sig[k].text in FUNCTION_TRAILERS:
                k -= 1
            if k >= 0 and sig[k].text == ")":
                close = k          # ":" starts an initializer list; real parameters end here
                continue
        return name, name_token


def _classify_declaration(sig, match, brace_index, stack):
    """Classifies a '{' outside any function: ('type', name) / ('function', name, token) / ('init',)."""
    scope = stack[-1][0] if stack else "global"
    if scope == "init":
        return ("init",)
    k, seen = brace_index - 1, []
    while k >= 0 and sig[k].text not in (";", "{", "}"):
        seen.append(sig[k])
        k -= 1
    seen.reverse()
    texts = [t.text for t in seen]
    if "=" in texts and "(" not in texts[:texts.index("=")]:
        return ("init",)
    if "(" not in texts:
        for index, tok in enumerate(seen):
            if tok.text in TYPE_KEYWORDS:
                name = next((t.text for t in seen[index + 1:] if t.kind == "ident"), None)
                return ("type", name)
        return ("init",)
    found = _find_function(sig, match, brace_index)
    if found:
        return ("function", found[0], found[1])
    return ("init",)


def instrument_source(src, rel_path, first_id):
    """
    Returns (new_source, points).  Each point: id, file, function, kind ('function'|'branch'),
    line (1-based, in the ORIGINAL file) and label.  Edits are inline, so line numbers do not move
    (only the include line added at the top shifts the compiled file by one line).
    """
    tokens = tokenize(src)
    sig = [t for t in tokens if t.kind not in ("ws", "comment", "preproc")]
    match = _match_parens(sig)
    off_ranges = coverage_off_ranges(tokens)
    points, inserts, stack = [], [], []

    def is_off(position):
        return any(a <= position < b for a, b in off_ranges)

    def add_point(kind, function_name, token, label):
        if is_off(token.start):
            return None
        point = {"id": first_id + len(points), "file": rel_path, "function": function_name,
                 "kind": kind, "line": token.line, "label": label}
        points.append(point)
        return point["id"]

    def insert(position, text):
        inserts.append((position, len(inserts), text))

    def current_function():
        for kind, name in reversed(stack):
            if kind == "function":
                return name
        return ""

    def type_prefix():
        return [name for kind, name in stack if kind == "type" and name]

    def wrap_braceless(body_index, label_token, label):
        if body_index >= len(sig):
            return
        body = sig[body_index]
        if body.text in ("{", ";") or body.text in STATEMENT_KEYWORDS:
            return
        depth, end = 0, None
        for k in range(body_index, len(sig)):
            if sig[k].kind != "punct":
                continue
            text = sig[k].text
            if text == "(":
                depth += 1
            elif text == ")":
                depth -= 1
            elif text in ("{", "}"):
                return
            elif text == ";" and depth == 0:
                end = k
                break
        if end is None:
            return
        pid = add_point("branch", current_function(), label_token, label)
        if pid is None:
            return
        insert(body.start, "{ " + HIT_CALL.format(id=pid) + " ")
        insert(sig[end].end, " }")

    for p, tok in enumerate(sig):
        if tok.kind not in ("punct", "ident"):
            continue
        in_function = any(kind == "function" for kind, _ in stack)

        if tok.kind == "punct" and tok.text == "{":
            if not in_function:
                info = _classify_declaration(sig, match, p, stack)
                if info[0] == "type":
                    stack.append(("type", info[1]))
                elif info[0] == "function":
                    name = info[1]
                    prefix = type_prefix()
                    full_name = "::".join(prefix + [name]) if prefix and "::" not in name else name
                    pid = add_point("function", full_name, info[2], "function")
                    if pid is not None:
                        insert(tok.end, " " + HIT_CALL.format(id=pid))
                    stack.append(("function", full_name))
                else:
                    stack.append(("init", None))
            else:
                prev = sig[p - 1]
                kind, label, label_token = "plain", None, None
                if prev.text == ")" and (p - 1) in match:
                    opener = match[p - 1]
                    before = sig[opener - 1] if opener > 0 else None
                    if before is not None and before.text in CONTROL_KEYWORDS:
                        kind = "switch" if before.text == "switch" else "branch"
                        label, label_token = before.text, before
                elif prev.text in ("else", "do", "try"):
                    kind, label, label_token = "branch", prev.text, prev
                if kind == "branch":
                    pid = add_point("branch", current_function(), label_token, label)
                    if pid is not None:
                        insert(tok.end, " " + HIT_CALL.format(id=pid))
                stack.append((kind, None))
        elif tok.kind == "punct" and tok.text == "}":
            if stack:
                stack.pop()
        elif in_function and tok.kind == "ident" and tok.text in BRACELESS_KEYWORDS:
            if p + 1 < len(sig) and sig[p + 1].text == "(" and (p + 1) in match:
                wrap_braceless(match[p + 1] + 1, tok, tok.text)
        elif in_function and tok.kind == "ident" and tok.text == "else":
            wrap_braceless(p + 1, tok, "else")

    if stack:
        raise ParseError("unbalanced braces in " + rel_path)
    if not points:
        return src, []

    out = src
    for position, _, text in sorted(inserts, reverse=True):
        out = out[:position] + text + out[position:]
    newline = "\r\n" if "\r\n" in src else "\n"
    return COVERAGE_INCLUDE + newline + out, points


# ---------------------------------------------------------------------------
# Manifest header generation
# ---------------------------------------------------------------------------
def _mql_string(value):
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def build_manifest_header(points, chunk_size=200):
    lines = [
        "// GENERATED by bankah_coverage.py - do not edit.",
        "// \"bankah_coverage.py restore\" puts the original stub back.",
        "#ifndef BANKAH_COVERAGE_MANIFEST_MQH",
        "#define BANKAH_COVERAGE_MANIFEST_MQH",
        "",
        "#include <Bankah/Test/BankahCoverage.mqh>",
        "",
    ]
    chunks = [points[i:i + chunk_size] for i in range(0, len(points), chunk_size)] or [[]]
    for index, chunk in enumerate(chunks):
        lines.append("void BankahCoverageRegisterChunk%d()" % index)
        lines.append("{")
        for point in chunk:
            lines.append("   g_coverage.DefinePoint(%d, %s, %s, %s, %d);" % (
                point["id"], _mql_string(point["file"]), _mql_string(point["function"]),
                _mql_string(point["kind"]), point["line"]))
        lines.append("}")
        lines.append("")
    lines.append("void BankahCoverageRegisterManifest()")
    lines.append("{")
    for index in range(len(chunks)):
        lines.append("   BankahCoverageRegisterChunk%d();" % index)
    lines.append("}")
    lines.append("")
    lines.append("#endif")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------------------
# File selection and state
# ---------------------------------------------------------------------------
def to_rel(include_dir, path):
    return os.path.relpath(path, include_dir).replace(os.sep, "/")


def collect_files(include_dir, sources, excludes):
    found = set()
    for source in sources:
        root = os.path.join(include_dir, source)
        if os.path.isfile(root):
            candidates = [root]
        else:
            candidates = []
            for folder, _, names in os.walk(root):
                candidates.extend(os.path.join(folder, n) for n in names)
        for path in candidates:
            if not path.endswith(SOURCE_SUFFIXES):
                continue
            rel = to_rel(include_dir, path)
            if any(fnmatch.fnmatch(rel, pattern) for pattern in excludes):
                continue
            found.add(rel)
    return sorted(found)


def state_dir_for(include_dir):
    return os.path.join(os.path.dirname(os.path.abspath(include_dir)), STATE_DIR_NAME)


def manifest_json_path(include_dir):
    return os.path.join(state_dir_for(include_dir), "manifest.json")


def cmd_instrument(args):
    include_dir = os.path.abspath(args.include_dir)
    if not os.path.isdir(include_dir):
        print("error: include dir not found: " + include_dir)
        return 1
    in_place = not args.out_dir
    state_dir = state_dir_for(include_dir) if in_place else os.path.join(os.path.abspath(args.out_dir), STATE_DIR_NAME)
    state_file = os.path.join(state_dir, "state.json")
    if in_place and os.path.exists(state_file):
        print("error: already instrumented. Run 'restore' first.")
        return 1

    excludes = ([] if args.no_default_excludes else list(DEFAULT_EXCLUDES)) + (args.exclude or [])
    manifest_rel = args.manifest_path or DEFAULT_MANIFEST_REL
    files = [f for f in collect_files(include_dir, args.source or ["Bankah"], excludes) if f != manifest_rel]

    all_points, outputs = [], OrderedDict()
    for rel in files:
        source, encoding = read_text(os.path.join(include_dir, rel))
        if MARKER in source:
            print("skip (already instrumented): " + rel)
            continue
        try:
            new_source, points = instrument_source(source, rel, len(all_points))
        except ParseError as error:
            print("skip (%s)" % error)
            continue
        if not points:
            continue
        outputs[rel] = (new_source, encoding)
        all_points.extend(points)

    if not all_points:
        print("nothing to instrument.")
        return 1

    manifest_header = build_manifest_header(all_points)
    manifest_abs = os.path.join(include_dir, manifest_rel)
    manifest_existed = os.path.exists(manifest_abs)

    if in_place:
        originals = os.path.join(state_dir, "originals")
        for rel in list(outputs) + ([manifest_rel] if manifest_existed else []):
            target = os.path.join(originals, rel)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy2(os.path.join(include_dir, rel), target)
        destination_root = include_dir
    else:
        destination_root = os.path.abspath(args.out_dir)

    for rel, (text, encoding) in outputs.items():
        write_text(os.path.join(destination_root, rel), text, encoding)
    write_text(os.path.join(destination_root, manifest_rel), manifest_header, "utf-8")

    os.makedirs(state_dir, exist_ok=True)
    with open(os.path.join(state_dir, "manifest.json"), "w", encoding="utf-8") as handle:
        json.dump({"version": 1, "points": all_points}, handle, indent=1)
    if in_place:
        with open(state_file, "w", encoding="utf-8") as handle:
            json.dump({"files": list(outputs), "manifest": manifest_rel,
                       "manifest_existed": manifest_existed}, handle, indent=1)

    functions = sum(1 for p in all_points if p["kind"] == "function")
    print("instrumented %d files: %d functions, %d branches" % (len(outputs), functions, len(all_points) - functions))
    if in_place:
        print("originals backed up in " + state_dir)
        print("NEXT: compile + run the tests, then 'report', then 'restore'.")
    else:
        print("overlay written to " + destination_root + " (originals untouched)")
    return 0


def cmd_restore(args):
    include_dir = os.path.abspath(args.include_dir)
    state_dir = state_dir_for(include_dir)
    state_file = os.path.join(state_dir, "state.json")
    if not os.path.exists(state_file):
        print("nothing to restore (not instrumented).")
        return 0
    with open(state_file, encoding="utf-8") as handle:
        state = json.load(handle)
    originals = os.path.join(state_dir, "originals")
    for rel in state["files"]:
        shutil.copy2(os.path.join(originals, rel), os.path.join(include_dir, rel))
    manifest_abs = os.path.join(include_dir, state["manifest"])
    if state["manifest_existed"]:
        shutil.copy2(os.path.join(originals, state["manifest"]), manifest_abs)
    elif os.path.exists(manifest_abs):
        os.remove(manifest_abs)
    shutil.rmtree(originals, ignore_errors=True)
    os.remove(state_file)
    print("restored %d files. (manifest.json kept so 'report' still works)" % len(state["files"]))
    return 0


def cmd_status(args):
    include_dir = os.path.abspath(args.include_dir)
    state_file = os.path.join(state_dir_for(include_dir), "state.json")
    if os.path.exists(state_file):
        with open(state_file, encoding="utf-8") as handle:
            state = json.load(handle)
        print("INSTRUMENTED: %d files. Run 'restore' before shipping." % len(state["files"]))
        return 3
    print("clean: no instrumented files.")
    return 0


# ---------------------------------------------------------------------------
# Reporting
# ---------------------------------------------------------------------------
def load_hits(path):
    text, _ = read_text(path)
    hits = {}
    for line in text.splitlines():
        m = re.match(r"^\s*(\d+)\s*[,;]\s*(\d+)\s*$", line)
        if m:
            hits[int(m.group(1))] = int(m.group(2))
    return hits


def percent(covered, total):
    return 0.0 if total == 0 else 100.0 * covered / total


def summarize(points, hits):
    """Per-file stats plus overall totals."""
    files = OrderedDict()
    for point in points:
        entry = files.setdefault(point["file"], {"function": [0, 0], "branch": [0, 0], "points": []})
        covered = hits.get(point["id"], 0) > 0
        entry[point["kind"]][1] += 1
        if covered:
            entry[point["kind"]][0] += 1
        entry["points"].append(dict(point, hits=hits.get(point["id"], 0)))
    total = {"function": [0, 0], "branch": [0, 0]}
    for entry in files.values():
        for kind in total:
            total[kind][0] += entry[kind][0]
            total[kind][1] += entry[kind][1]
    covered_all = total["function"][0] + total["branch"][0]
    total_all = total["function"][1] + total["branch"][1]
    return files, total, percent(covered_all, total_all)


def text_report(files, total, overall):
    lines = ["Bankah coverage: %.2f%% overall" % overall,
             "  functions %d/%d (%.1f%%) | branches %d/%d (%.1f%%)" % (
                 total["function"][0], total["function"][1], percent(*total["function"]),
                 total["branch"][0], total["branch"][1], percent(*total["branch"])), ""]
    for rel, entry in files.items():
        covered = entry["function"][0] + entry["branch"][0]
        count = entry["function"][1] + entry["branch"][1]
        lines.append("%-50s %6.1f%%  (%d/%d)" % (rel, percent(covered, count), covered, count))
        for point in entry["points"]:
            if point["hits"] == 0:
                lines.append("    NOT COVERED %-8s line %-5d %s %s" % (
                    point["kind"], point["line"], point["function"],
                    "" if point["kind"] == "function" else "(" + point["label"] + ")"))
    return "\n".join(lines) + "\n"


CSS = """
:root{--bg:#f4f6fa;--card:#fff;--text:#1b2230;--muted:#6a7488;--border:#e3e7ef;--good:#16a34a;--warn:#d97706;--low:#dc2626;--accent:#3b6cf6;
--hit:rgba(22,163,74,.13);--miss:rgba(220,38,38,.15);--part:rgba(217,119,6,.16)}
@media (prefers-color-scheme:dark){:root{--bg:#0e1117;--card:#161b24;--text:#e8ecf4;--muted:#8b95aa;--border:#262d3c;--good:#34d399;--warn:#fbbf24;--low:#f87171;--accent:#6b8cff;
--hit:rgba(52,211,153,.12);--miss:rgba(248,113,113,.16);--part:rgba(251,191,36,.14)}}
*{box-sizing:border-box}
body{margin:0;font:14px/1.5 -apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;background:var(--bg);color:var(--text)}
.wrap{max-width:1100px;margin:0 auto;padding:24px 20px 56px}
a{color:var(--accent);text-decoration:none}a:hover{text-decoration:underline}
.crumbs{margin:0 0 12px;color:var(--muted)}
.hero{display:flex;align-items:center;gap:24px;border-radius:18px;padding:26px 30px;color:#fff;box-shadow:0 10px 30px rgba(0,0,0,.14)}
.hero.good{background:linear-gradient(135deg,#16a34a,#0f766e)}.hero.warn{background:linear-gradient(135deg,#d97706,#b45309)}.hero.low{background:linear-gradient(135deg,#dc2626,#9f1239)}
.hero h1{margin:0 0 4px;font-size:26px;letter-spacing:-.02em}.hero p{margin:0;opacity:.9}
.ring{--p:0;width:104px;height:104px;border-radius:50%;flex:none;display:grid;place-items:center;background:conic-gradient(#fff calc(var(--p)*1%),rgba(255,255,255,.28) 0)}
.ring span{width:80px;height:80px;border-radius:50%;display:grid;place-items:center;font-size:24px;font-weight:800;background:rgba(0,0,0,.32)}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px;margin:18px 0}
.card{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:14px 16px}
.card b{display:block;font-size:24px;line-height:1.2;font-variant-numeric:tabular-nums}
.card span{color:var(--muted);font-size:11px;text-transform:uppercase;letter-spacing:.07em}
.panel{background:var(--card);border:1px solid var(--border);border-radius:12px;overflow:hidden;margin:0 0 18px}
.panel h2{margin:0;padding:12px 16px;font-size:15px;border-bottom:1px solid var(--border)}
table{width:100%;border-collapse:collapse}
th{padding:9px 16px;text-align:left;font-size:11px;text-transform:uppercase;letter-spacing:.07em;color:var(--muted);border-bottom:1px solid var(--border)}
td{padding:9px 16px;border-top:1px solid var(--border);vertical-align:middle}
tbody tr:first-child td{border-top:none}
tr.row:hover{background:rgba(127,127,127,.07)}
td.num{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
.meter{height:8px;min-width:120px;border-radius:99px;background:var(--border);overflow:hidden}
.meter i{display:block;height:100%;border-radius:99px}
i.good{background:var(--good)}i.warn{background:var(--warn)}i.low{background:var(--low)}
.pct{font-weight:700;font-variant-numeric:tabular-nums}.pct.good{color:var(--good)}.pct.warn{color:var(--warn)}.pct.low{color:var(--low)}
.muted{color:var(--muted)}code{font:12.5px Consolas,Menlo,monospace}
.chips{display:flex;flex-wrap:wrap;gap:8px;padding:12px 16px}
.chip{border:1px solid var(--border);border-radius:99px;padding:2px 10px;font-size:12px}
.chip.hit{background:var(--hit)}.chip.miss{background:var(--miss)}.chip.part{background:var(--part)}
.src{font:13px/1.55 Consolas,Menlo,monospace}
.src td{padding:0 10px;border:none;white-space:pre;vertical-align:top}
.src td.ln{color:var(--muted);text-align:right;user-select:none;width:1%;border-right:1px solid var(--border)}
.src td.hits{color:var(--muted);text-align:right;width:1%;user-select:none;font-size:11.5px}
.src tr.hit td.code{background:var(--hit);box-shadow:inset 3px 0 var(--good)}
.src tr.miss td.code{background:var(--miss);box-shadow:inset 3px 0 var(--low)}
.src tr.part td.code{background:var(--part);box-shadow:inset 3px 0 var(--warn)}
.src-wrap{overflow-x:auto}
.footer{margin-top:26px;color:var(--muted);font-size:12px;text-align:center}
@media (max-width:640px){.hero{flex-direction:column;align-items:flex-start}}
"""


def _cls(value):
    return "good" if value >= 80 else ("warn" if value >= 50 else "low")


def _meter(value):
    return '<div class="meter"><i class="%s" style="width:%.1f%%"></i></div>' % (_cls(value), value)


def _page(title, body):
    return ("<!doctype html><html lang=en><head><meta charset=utf-8>"
            "<meta name=viewport content='width=device-width,initial-scale=1'>"
            "<title>%s</title><style>%s</style></head><body><div class=wrap>%s"
            "<div class=footer>Generated by bankah_coverage.py &middot; %s</div></div></body></html>"
            % (html.escape(title), CSS, body, datetime.now().strftime("%Y-%m-%d %H:%M")))


def _file_page_name(rel):
    return "files/" + rel.replace("/", "__") + ".html"


def html_report(files, total, overall, include_dir, state_dir, out_dir):
    os.makedirs(os.path.join(out_dir, "files"), exist_ok=True)
    uncovered_total = sum(1 for e in files.values() for p in e["points"] if p["hits"] == 0)
    rows = []
    for rel, entry in files.items():
        fc, ft = entry["function"]
        bc_, bt = entry["branch"]
        value = percent(fc + bc_, ft + bt)
        rows.append(
            '<tr class=row><td><a href=%s><code>%s</code></a></td><td>%s</td><td class="num pct %s">%.1f%%</td>'
            '<td class=num>%d / %d</td><td class=num>%d / %d</td></tr>'
            % (quoteattr(_file_page_name(rel)), html.escape(rel), _meter(value), _cls(value), value, fc, ft, bc_, bt))
        _html_file_page(os.path.join(out_dir, _file_page_name(rel)), rel, entry, value, include_dir, state_dir)

    body = (
        '<div class="hero %s"><div class=ring style="--p:%.1f"><span>%.0f%%</span></div>'
        '<div><h1>Code coverage</h1><p>%d files &middot; %d functions &middot; %d branches</p></div></div>'
        '<div class=cards>'
        '<div class=card><b>%d / %d</b><span>Functions covered</span></div>'
        '<div class=card><b>%d / %d</b><span>Branches covered</span></div>'
        '<div class=card><b>%d</b><span>Points never hit</span></div></div>'
        '<div class=panel><h2>Files</h2><table><thead><tr><th>File</th><th>Coverage</th><th class=num>%%</th>'
        '<th class=num>Functions</th><th class=num>Branches</th></tr></thead><tbody>%s</tbody></table></div>'
        % (_cls(overall), overall, overall, len(files), total["function"][1], total["branch"][1],
           total["function"][0], total["function"][1], total["branch"][0], total["branch"][1],
           uncovered_total, "".join(rows)))
    with open(os.path.join(out_dir, "index.html"), "w", encoding="utf-8") as handle:
        handle.write(_page("Bankah coverage", body))


def _html_file_page(path, rel, entry, value, include_dir, state_dir):
    original = os.path.join(state_dir, "originals", rel)
    source_path = original if os.path.exists(original) else os.path.join(include_dir, rel)
    lines = read_text(source_path)[0].splitlines() if os.path.exists(source_path) else []

    by_line = {}
    for point in entry["points"]:
        by_line.setdefault(point["line"], []).append(point)

    functions = OrderedDict()
    for point in entry["points"]:
        functions.setdefault(point["function"], []).append(point)
    function_rows = []
    for name, pts in functions.items():
        fn = [p for p in pts if p["kind"] == "function"]
        br = [p for p in pts if p["kind"] == "branch"]
        calls = fn[0]["hits"] if fn else 0
        line = fn[0]["line"] if fn else pts[0]["line"]
        covered = sum(1 for p in br if p["hits"] > 0)
        branch_value = percent(covered, len(br)) if br else 100.0
        function_rows.append(
            '<tr class=row><td><a href="#L%d"><code>%s</code></a></td><td class=num>%d</td><td class=num>%d</td>'
            '<td class=num>%d / %d</td><td>%s</td></tr>'
            % (line, html.escape(name), line, calls, covered, len(br), _meter(branch_value)))

    misses = [p for p in entry["points"] if p["hits"] == 0]
    chips = "".join('<a class="chip miss" href="#L%d">line %d &middot; %s%s</a>' % (
        p["line"], p["line"], html.escape(p["function"]),
        "" if p["kind"] == "function" else " (" + html.escape(p["label"]) + ")") for p in misses)
    missing_panel = ('<div class=panel><h2>Never executed (%d)</h2><div class=chips>%s</div></div>' % (len(misses), chips)
                     if misses else '<div class=panel><h2>Every instrumented point was executed</h2></div>')

    source_rows = []
    for number, text in enumerate(lines, 1):
        css, hits_text, title = "", "", ""
        if number in by_line:
            pts = by_line[number]
            flags = [pt["hits"] > 0 for pt in pts]
            css = "hit" if all(flags) else ("miss" if not any(flags) else "part")
            hits_text = "%dx" % max(pt["hits"] for pt in pts)
            title = "; ".join("%s %s: %d hits" % (pt["kind"], pt["label"], pt["hits"]) for pt in pts)
        source_rows.append('<tr id="L%d" class="%s" title=%s><td class=ln>%d</td><td class=hits>%s</td><td class=code>%s</td></tr>'
                           % (number, css, quoteattr(title), number, hits_text, html.escape(text) or " "))

    fc, ft = entry["function"]
    bc_, bt = entry["branch"]
    body = (
        '<div class=crumbs><a href="../index.html">&larr; All files</a></div>'
        '<div class="hero %s"><div class=ring style="--p:%.1f"><span>%.0f%%</span></div>'
        '<div><h1><code style="font-size:20px">%s</code></h1><p>Functions %d/%d &middot; Branches %d/%d</p></div></div>'
        '<div style="height:18px"></div>%s'
        '<div class=panel><h2>Functions</h2><table><thead><tr><th>Function</th><th class=num>Line</th><th class=num>Calls</th>'
        '<th class=num>Branches</th><th>Branch coverage</th></tr></thead><tbody>%s</tbody></table></div>'
        '<div class=panel><h2>Source</h2><div class=src-wrap><table class=src><tbody>%s</tbody></table></div></div>'
        % (_cls(value), value, value, html.escape(rel), fc, ft, bc_, bt, missing_panel,
           "".join(function_rows), "".join(source_rows)))
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(_page(rel, body))


def _counter(kind, covered, total):
    return '<counter type="%s" missed="%d" covered="%d"/>' % (kind, total - covered, covered)


def jacoco_xml_report(files, total, name="Bankah"):
    """JaCoCo-style XML: METHOD = instrumented functions, BRANCH = instrumented branches, LINE = lines with points."""
    out = ['<?xml version="1.0" encoding="UTF-8"?>', "<report name=%s>" % quoteattr(name)]
    packages = OrderedDict()
    for rel, entry in files.items():
        packages.setdefault(os.path.dirname(rel) or ".", []).append((rel, entry))
    for package, members in packages.items():
        out.append("  <package name=%s>" % quoteattr(package))
        for rel, entry in members:
            by_function = OrderedDict()
            for point in entry["points"]:
                by_function.setdefault(point["function"], []).append(point)
            out.append("    <class name=%s sourcefilename=%s>" % (
                quoteattr(os.path.splitext(rel)[0]), quoteattr(os.path.basename(rel))))
            for function, pts in by_function.items():
                fn = [p for p in pts if p["kind"] == "function"]
                br = [p for p in pts if p["kind"] == "branch"]
                line = fn[0]["line"] if fn else pts[0]["line"]
                out.append("      <method name=%s desc=\"()V\" line=\"%d\">" % (quoteattr(function), line))
                out.append("        " + _counter("BRANCH", sum(1 for p in br if p["hits"] > 0), len(br)))
                out.append("        " + _counter("METHOD", sum(1 for p in fn if p["hits"] > 0), len(fn)))
                out.append("      </method>")
            out.append("    </class>")
        for rel, entry in members:
            out.append("    <sourcefile name=%s>" % quoteattr(os.path.basename(rel)))
            lines = OrderedDict()
            for point in entry["points"]:
                lines.setdefault(point["line"], []).append(point)
            covered_lines = 0
            for number in sorted(lines):
                pts = lines[number]
                fn = [p for p in pts if p["kind"] == "function"]
                br = [p for p in pts if p["kind"] == "branch"]
                ci = sum(1 for p in fn if p["hits"] > 0)
                cb = sum(1 for p in br if p["hits"] > 0)
                if ci + cb > 0:
                    covered_lines += 1
                out.append('      <line nr="%d" mi="%d" ci="%d" mb="%d" cb="%d"/>' % (
                    number, len(fn) - ci, ci, len(br) - cb, cb))
            out.append("      " + _counter("LINE", covered_lines, len(lines)))
            out.append("    </sourcefile>")
        fn_c = sum(e["function"][0] for _, e in members)
        fn_t = sum(e["function"][1] for _, e in members)
        br_c = sum(e["branch"][0] for _, e in members)
        br_t = sum(e["branch"][1] for _, e in members)
        out.append("    " + _counter("BRANCH", br_c, br_t))
        out.append("    " + _counter("METHOD", fn_c, fn_t))
        out.append("  </package>")
    out.append("  " + _counter("BRANCH", total["branch"][0], total["branch"][1]))
    out.append("  " + _counter("METHOD", total["function"][0], total["function"][1]))
    out.append("</report>")
    return "\n".join(out) + "\n"


def default_data_candidates(name):
    candidates = [name]
    appdata = os.environ.get("APPDATA")
    if appdata:
        candidates.append(os.path.join(appdata, "MetaQuotes", "Terminal", "Common", "Files", name))
    return candidates


def cmd_report(args):
    include_dir = os.path.abspath(args.include_dir)
    state_dir = state_dir_for(include_dir)
    manifest_file = args.manifest_json or manifest_json_path(include_dir)
    if not os.path.exists(manifest_file):
        print("error: manifest.json not found (%s). Run 'instrument' first." % manifest_file)
        return 1
    data_file = args.data
    if not data_file or not os.path.exists(data_file):
        data_file = next((c for c in default_data_candidates(args.data or "bankah_coverage.csv")
                          if os.path.exists(c)), None)
    if not data_file:
        print("error: coverage data not found. Pass --data <path to bankah_coverage.csv>")
        return 1

    with open(manifest_file, encoding="utf-8") as handle:
        points = json.load(handle)["points"]
    files, total, overall = summarize(points, load_hits(data_file))
    formats = [f.strip() for f in args.format.split(",")]
    os.makedirs(args.out_dir, exist_ok=True)
    report_text = text_report(files, total, overall)
    print(report_text)
    if "text" in formats:
        with open(os.path.join(args.out_dir, "coverage.txt"), "w", encoding="utf-8") as handle:
            handle.write(report_text)
    if "xml" in formats:
        with open(os.path.join(args.out_dir, "jacoco.xml"), "w", encoding="utf-8") as handle:
            handle.write(jacoco_xml_report(files, total))
    if "html" in formats:
        html_report(files, total, overall, include_dir, state_dir, args.out_dir)
    print("reports written to " + os.path.abspath(args.out_dir))
    if args.fail_under is not None and overall < args.fail_under:
        print("FAIL: coverage %.2f%% is below %.2f%%" % (overall, args.fail_under))
        return 2
    return 0



def cmd_doctor(args):
    """Explains why a coverage csv is empty or missing - checks every step of the workflow."""
    include_dir = os.path.abspath(args.include_dir)
    mql5_root = os.path.dirname(include_dir)
    problems = []

    def good(message):
        print("  [ok]   " + message)

    def bad(message):
        print("  [FIX]  " + message)
        problems.append(message)

    print("Checking " + include_dir)
    if not os.path.isdir(os.path.join(include_dir, "Bankah")):
        bad("Include\\Bankah folder not found - is --include-dir the terminal's MQL5\\Include folder?")
        return 4
    good("Include\\Bankah found")

    state_file = os.path.join(state_dir_for(include_dir), "state.json")
    instrumented, newest = [], 0.0
    if os.path.exists(state_file):
        with open(state_file, encoding="utf-8") as handle:
            state = json.load(handle)
        instrumented = state["files"]
        good("instrument has been run (%d files)" % len(instrumented))
    else:
        bad("code is NOT instrumented -> the csv will be empty. Run: bankah_coverage.py instrument --include-dir ...")

    manifest_abs = os.path.join(include_dir, DEFAULT_MANIFEST_REL)
    if os.path.exists(manifest_abs):
        text, _ = read_text(manifest_abs)
        count = text.count("g_coverage.DefinePoint(")
        if "GENERATED by bankah_coverage.py" in text and count:
            good("manifest lists %d coverage points" % count)
            newest = max(newest, os.path.getmtime(manifest_abs))
        else:
            bad("BankahCoverageManifest.mqh is still the empty stub -> no points are registered, csv stays empty")
    else:
        bad("Bankah\\Test\\BankahCoverageManifest.mqh is missing - copy the latest framework files")

    for rel in instrumented:
        path = os.path.join(include_dir, rel)
        if os.path.exists(path):
            text, _ = read_text(path)
            if MARKER not in text:
                bad("%s has no coverage calls (was it restored or overwritten?)" % rel)
            newest = max(newest, os.path.getmtime(path))

    binaries = [os.path.join(mql5_root, "Scripts", "Tests", "RunAllTests.ex5"),
                os.path.join(mql5_root, "Experts", "Tests", "RunAllTestsEA.ex5")]
    existing = [b for b in binaries if os.path.exists(b)]
    if not existing:
        bad("no compiled RunAllTests.ex5 / RunAllTestsEA.ex5 found - open it in MetaEditor and press F7")
    elif newest and max(os.path.getmtime(b) for b in existing) < newest:
        bad("the test script/EA was compiled BEFORE the code was instrumented -> open it in MetaEditor and press F7 again")
    elif existing:
        good("test script/EA was compiled after instrumenting")

    data_file = args.data
    candidates = [data_file] if data_file else default_data_candidates("bankah_coverage.csv")
    found = next((c for c in candidates if c and os.path.exists(c)), None)
    if not found:
        bad("bankah_coverage.csv not found (looked in: %s). Run the tests after recompiling; check the Experts tab for a "
            "'BankahCoverage' message" % ", ".join(c for c in candidates if c))
    else:
        size = os.path.getsize(found)
        if size == 0:
            bad("%s is EMPTY: it was written by a run with no instrumented code. Delete it, instrument, recompile, run again" % found)
        elif newest and os.path.getmtime(found) < newest:
            bad("%s is older than the instrumentation - run the tests again" % found)
        else:
            good("%s has data (%d bytes)" % (found, size))

    print()
    print("All checks passed. Run 'report'." if not problems else "%d thing(s) to fix, then run the tests again." % len(problems))
    return 4 if problems else 0

# ---------------------------------------------------------------------------
def build_parser():
    parser = argparse.ArgumentParser(description="JaCoCo-style coverage for MQL5 (function + branch level).")
    sub = parser.add_subparsers(dest="command", required=True)

    inst = sub.add_parser("instrument", help="insert coverage calls into production code")
    inst.add_argument("--include-dir", required=True, help="path to the terminal's MQL5/Include folder")
    inst.add_argument("--source", action="append", help="folder/file under include-dir (default: Bankah)")
    inst.add_argument("--exclude", action="append", help="glob on the relative path, e.g. 'Bankah/Trading/Abstractions.mqh'")
    inst.add_argument("--no-default-excludes", action="store_true", help="also instrument Bankah/Test and Bankah/Tests")
    inst.add_argument("--manifest-path", help="manifest header path under include-dir (default %s)" % DEFAULT_MANIFEST_REL)
    inst.add_argument("--out-dir", help="write an overlay here instead of editing files in place")
    inst.set_defaults(func=cmd_instrument)

    rest = sub.add_parser("restore", help="put the original files back")
    rest.add_argument("--include-dir", required=True)
    rest.set_defaults(func=cmd_restore)

    stat = sub.add_parser("status", help="tell whether files are currently instrumented (exit 3 if yes)")
    stat.add_argument("--include-dir", required=True)
    stat.set_defaults(func=cmd_status)

    doc = sub.add_parser("doctor", help="diagnose why the coverage csv is empty or missing")
    doc.add_argument("--include-dir", required=True)
    doc.add_argument("--data", help="path to bankah_coverage.csv (default: search Common\\Files)")
    doc.set_defaults(func=cmd_doctor)

    rep = sub.add_parser("report", help="build reports from bankah_coverage.csv")
    rep.add_argument("--include-dir", required=True)
    rep.add_argument("--data", help="coverage csv written by the test runner (default: search Common\\Files)")
    rep.add_argument("--manifest-json", help="manifest.json (default: next to the include dir)")
    rep.add_argument("--out-dir", default="coverage_report")
    rep.add_argument("--format", default="html,xml,text", help="comma list of html, xml, text")
    rep.add_argument("--fail-under", type=float, help="exit code 2 if overall coverage is below this percent")
    rep.set_defaults(func=cmd_report)
    return parser


def main(argv=None):
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
