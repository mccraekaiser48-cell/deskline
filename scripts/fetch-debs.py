#!/usr/bin/env python3
"""Fetch and extract .deb packages + deps into ./deps-root without root.
Usage: python3 scripts/fetch-debs.py xvfb x11vnc x11-xkb-utils xkb-data
"""
import gzip, os, subprocess, sys, urllib.request
from collections import OrderedDict

MIRROR = "http://archive.ubuntu.com/ubuntu"
SUITE, ARCH = "noble", "amd64"
COMPS = ["main", "universe"]
ROOT = os.path.abspath("deps-root")
CACHE = "/tmp/debcache"
os.makedirs(CACHE, exist_ok=True)
os.makedirs(ROOT, exist_ok=True)

def fetch(url):
    with urllib.request.urlopen(url, timeout=120) as r:
        return r.read()

def installed():
    names = set()
    p = "/var/lib/dpkg/status"
    if os.path.exists(p):
        cur = {}
        for line in open(p, encoding="utf-8", errors="ignore"):
            if not line.strip():
                if cur.get("Status", "").endswith("installed") and "Package" in cur:
                    names.add(cur["Package"])
                cur = {}
            elif line.startswith("Package:"):
                cur["Package"] = line.split(":", 1)[1].strip()
            elif line.startswith("Status:"):
                cur["Status"] = line.split(":", 1)[1].strip()
        if cur.get("Status", "").endswith("installed") and "Package" in cur:
            names.add(cur["Package"])
    return names

def index():
    pkgs = {}
    for comp in COMPS:
        url = f"{MIRROR}/dists/{SUITE}/{comp}/binary-{ARCH}/Packages.gz"
        print(f"index {comp} ...", flush=True)
        text = gzip.decompress(fetch(url)).decode("utf-8", "ignore")
        for stanza in text.split("\n\n"):
            if not stanza.strip():
                continue
            d = {}
            for line in stanza.splitlines():
                if line.startswith(" "):
                    continue
                if ":" in line:
                    k, v = line.split(":", 1)
                    d[k] = v.strip()
            if "Package" in d and "Filename" in d:
                pkgs.setdefault(d["Package"], d)
    return pkgs

def clean(token):
    name = token.strip().split("(")[0].split(":")[0].strip()
    return name if name and not name.startswith("${") else None

def resolve(roots, pkgs, have):
    need, seen, queue = OrderedDict(), set(), list(roots)
    while queue:
        name = queue.pop(0)
        if name in seen:
            continue
        seen.add(name)
        if name in have:
            continue
        st = pkgs.get(name)
        if not st:
            print(f"  ! skipped (not in index): {name}")
            continue
        need[name] = st
        for field in ("Pre-Depends", "Depends"):
            for clause in st.get(field, "").split(","):
                alts = [clean(a) for a in clause.split("|")]
                alts = [a for a in alts if a]
                if not alts:
                    continue
                pick = next((a for a in alts if a in have or a in pkgs), alts[0])
                if pick not in seen and pick not in have:
                    queue.append(pick)
    return need

roots = sys.argv[1:] or ["xvfb"]
have = installed()
print(f"already installed: {len(have)} packages")
pkgs = index()
print(f"indexed: {len(pkgs)} packages")
need = resolve(roots, pkgs, have)
print(f"need {len(need)}: {', '.join(need)}")
libs = set()
for name, st in need.items():
    fn = os.path.basename(st["Filename"])
    dest = os.path.join(CACHE, fn)
    if not os.path.exists(dest):
        print(f"  get {fn} ({int(st.get('Size', 0))//1024} KiB)", flush=True)
        with open(dest, "wb") as fh:
            fh.write(fetch(f"{MIRROR}/{st['Filename']}"))
    subprocess.run(["dpkg-deb", "-x", dest, ROOT], check=True)

# record every lib dir present so LD_LIBRARY_PATH can point at all of them
libdirs = []
for base, dirs, files in os.walk(ROOT):
    if os.path.basename(base) in ("x86_64-linux-gnu", "lib", "xorg") and any(f.endswith(".so") or ".so." in f for f in files):
        libdirs.append(base)
ver = os.path.join(ROOT, "usr/lib/x86_64-linux-gnu")
env = ["#!/bin/sh", f'export LD_LIBRARY_PATH="{ROOT}/usr/lib/x86_64-linux-gnu:{ROOT}/usr/lib:{ROOT}/usr/lib/xorg"',
       f'export PATH="{ROOT}/usr/bin:{ROOT}/usr/sbin:$PATH"',
       f'export XKB_CONFIG_ROOT="{ROOT}/usr/share/X11/xkb"',
       f'export XLOCALEDIR="{ROOT}/usr/share/X11/locale"']
open("deps-root/env.sh", "w").write("\n".join(env) + "\n")
print("wrote deps-root/env.sh")
