"""Static checks that can run without a Mac (stdlib only; `python -I tools/static_check.py`).

- every JSON file parses; catalog textures exist; BrandConfig fields present
- every path in project.yml exists (simple line scan for `path:` / config files)
- build process: git-commit build phase, Local.xcconfig include / example / ignore, tools/*.sh (LF, bash)
- Swift: (), [], {} balance outside strings/comments
- no network APIs in Swift; no brand constants (company name, WhatsApp number, color, price) in code
- lists every TODO(mac) as file:line
Exit code 1 on any failure.
"""

import json
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
failures = []


def rel(p):
    return os.path.relpath(p, REPO).replace(os.sep, "/")


def walk(exts, skip=(".build", ".swiftpm", ".git", "DerivedData")):
    for root, dirs, files in os.walk(REPO):
        dirs[:] = [d for d in dirs if d not in skip and not d.endswith(".xcodeproj")]
        for f in files:
            if f.endswith(exts):
                yield os.path.join(root, f)


# --- JSON -------------------------------------------------------------------
for p in walk((".json",)):
    try:
        with open(p, encoding="utf-8") as f:
            json.load(f)
    except Exception as e:  # noqa: BLE001
        failures.append(f"JSON invalid: {rel(p)}: {e}")

brand_path = os.path.join(REPO, "Resources", "Brand", "BrandConfig.json")
with open(brand_path, encoding="utf-8") as f:
    brand = json.load(f)
for key in ("company_name", "logo", "primary_color", "whatsapp_number", "currency", "default_price_per_m2"):
    if key not in brand:
        failures.append(f"BrandConfig missing {key}")
if not os.path.isfile(os.path.join(REPO, "Resources", "Brand", brand.get("logo", ""))):
    failures.append("BrandConfig logo file missing")

with open(os.path.join(REPO, "Resources", "Catalog", "catalog.json"), encoding="utf-8") as f:
    catalog = json.load(f)
ids = [i["id"] for i in catalog["items"]]
if len(ids) != len(set(ids)):
    failures.append("catalog ids not unique")
for item in catalog["items"]:
    for key in ("id", "brand", "name", "texture"):
        if key not in item:
            failures.append(f"catalog item missing {key}: {item}")
    if not os.path.isfile(os.path.join(REPO, "Resources", "Catalog", "Textures", item.get("texture", ""))):
        failures.append(f"texture missing: {item.get('texture')}")
print(f"JSON ok; catalog items: {len(ids)}, textures present")

# --- project.yml paths --------------------------------------------------------
with open(os.path.join(REPO, "project.yml"), encoding="utf-8") as f:
    yml = f.read()
paths = re.findall(r"^\s*-?\s*path:\s*(\S+)\s*$", yml, re.M)
paths += re.findall(r"^\s*(?:Debug|Release):\s*(Config/\S+)\s*$", yml, re.M)
generated = {"Config/Info.plist"}  # written by xcodegen


def optional_paths(text):
    """Source entries marked `optional: true` (e.g. the git-ignored SAM models)."""
    out = set()
    lines = text.splitlines()
    for i, line in enumerate(lines):
        m = re.match(r"^\s*-\s*path:\s*(\S+)\s*$", line)
        if not m:
            continue
        for nxt in lines[i + 1:i + 6]:
            if re.match(r"^\s*-\s", nxt) or not nxt.strip():
                break
            if re.match(r"^\s*optional:\s*true\s*$", nxt):
                out.add(m.group(1))
    return out


optional = optional_paths(yml)
for p in paths:
    if p in generated:
        continue
    if p in optional:
        if os.path.exists(os.path.join(REPO, p)):
            print(f"optional path present: {p}")
        continue
    if not os.path.exists(os.path.join(REPO, p)):
        failures.append(f"project.yml path missing: {p}")
print(f"project.yml paths checked: {len(paths)}")

# --- build process (QA-P1 / QA-P3) ---------------------------------------------
if "TezgahGitCommit" not in yml or "postBuildScripts:" not in yml:
    failures.append("project.yml: git commit build phase (TezgahGitCommit) missing")
with open(os.path.join(REPO, "Config", "Brand.xcconfig"), encoding="utf-8") as f:
    xcconfig_lines = [ln.strip() for ln in f.read().splitlines() if ln.strip()]
if not xcconfig_lines or xcconfig_lines[-1] != '#include? "Local.xcconfig"':
    failures.append('Config/Brand.xcconfig must end with #include? "Local.xcconfig"')
if not os.path.isfile(os.path.join(REPO, "Config", "Local.xcconfig.example")):
    failures.append("Config/Local.xcconfig.example missing")
with open(os.path.join(REPO, ".gitignore"), encoding="utf-8") as f:
    if "Config/Local.xcconfig" not in f.read().split():
        failures.append(".gitignore: Config/Local.xcconfig missing")
for script in ("fetch_models.sh", "update.sh"):
    path = os.path.join(REPO, "tools", script)
    if not os.path.isfile(path):
        failures.append(f"tools/{script} missing")
        continue
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    if "\r" in text:
        failures.append(f"CRLF line endings: tools/{script}")
    if not text.startswith("#!/usr/bin/env bash") or "set -euo pipefail" not in text:
        failures.append(f"tools/{script}: bash shebang / set -euo pipefail missing")
print("build process files checked (git commit phase, Local.xcconfig, scripts)")

# --- Swift --------------------------------------------------------------------
NETWORK = re.compile(r"\b(URLSession|URLRequest|NSURLConnection|dataTask|Network\.framework|NWConnection|WebSocket)\b")
brand_literals = [
    brand["company_name"],
    brand["whatsapp_number"],
    brand["primary_color"].lstrip("#"),
    str(brand["default_price_per_m2"]),
]


def strip_swift(src):
    """Removes comments and string literal contents (keeps quotes), handles nested /* */ and multi-line strings."""
    out = []
    i, n = 0, len(src)
    depth = 0
    while i < n:
        c = src[i]
        if depth:
            if src.startswith("/*", i):
                depth += 1
                i += 2
            elif src.startswith("*/", i):
                depth -= 1
                i += 2
            else:
                out.append("\n" if c == "\n" else " ")
                i += 1
            continue
        if src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        if src.startswith("/*", i):
            depth = 1
            i += 2
            continue
        if src.startswith('"""', i):
            j = src.find('"""', i + 3)
            seg = src[i:(n if j < 0 else j + 3)]
            out.append('""' + "\n" * seg.count("\n"))
            i = n if j < 0 else j + 3
            continue
        if c == '"':
            j = i + 1
            interp = 0
            while j < n:
                if src[j] == "\\" and j + 1 < n and src[j + 1] == "(":
                    # string interpolation: keep the expression for balance checks
                    k = j + 2
                    level = 1
                    while k < n and level:
                        if src[k] == "(":
                            level += 1
                        elif src[k] == ")":
                            level -= 1
                        k += 1
                    j = k
                    interp += 1
                    continue
                if src[j] == "\\":
                    j += 2
                    continue
                if src[j] == '"' or src[j] == "\n":
                    break
                j += 1
            out.append('""')
            i = j + 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


todos = []
swift_files = sorted(walk((".swift",)))
for p in swift_files:
    with open(p, encoding="utf-8") as f:
        src = f.read()
    if "\r" in src:
        failures.append(f"CRLF line endings: {rel(p)}")
    code = strip_swift(src)
    for open_c, close_c in ("()", "[]", "{}"):
        a, b = code.count(open_c), code.count(close_c)
        if a != b:
            failures.append(f"unbalanced {open_c}{close_c} in {rel(p)}: {a} vs {b}")
    for ln, line in enumerate(src.splitlines(), 1):
        if "TODO(mac)" in line:
            todos.append(f"{rel(p)}:{ln}: {line.strip().lstrip('/').strip()}")
    if NETWORK.search(code):
        failures.append(f"network API in {rel(p)}")
    is_test = "/Tests/" in rel(p)
    if not is_test:
        for lit in brand_literals:
            if lit and lit in src:
                failures.append(f"brand constant {lit!r} in {rel(p)}")
print(f"Swift files: {len(swift_files)} (balance, network, brand-constant checks)")

print(f"\nTODO(mac): {len(todos)}")
for t in todos:
    print("  " + t)

if failures:
    print("\nFAILURES:")
    for f in failures:
        print("  " + f)
    sys.exit(1)
print("\nALL STATIC CHECKS PASSED")
