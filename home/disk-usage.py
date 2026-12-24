"""Measure what fills the disk and write it as JSON for the Quickshell bar.

Usage: disk-usage.py OUTPUT_JSON
Scanning takes minutes, so a timer runs this in the background and the bar
only reads the result. Sizes are bytes. `entries` are the biggest folders of
the home directory, the Nix store and the rest of the system, biggest first;
the larger ones carry their own biggest `children`. The Nix store's children
say how much of it a garbage collection would free.
"""

import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ENTRIES = 7
CHILDREN = 6
# Folders below this are not worth a line of their own.
SMALLEST = 1 << 30


def run(*command):
    return subprocess.run(command, capture_output=True, text=True).stdout


def home_sizes(home):
    """Every folder one and two levels below home, from one pass over it."""
    sizes = {}
    for line in run("du", "-x", "-B1", "-d2", str(home)).splitlines():
        size, _, path = line.partition("\t")
        if size.isdigit():
            sizes[Path(path)] = int(size)
    return sizes


def nix_store():
    """The store's size, and what of it no garbage collector root holds."""
    sizes = {}
    for line in run("nix", "path-info", "--all", "--size").splitlines():
        path, _, size = line.rpartition("\t")
        if not path:
            path, _, size = line.rpartition(" ")
        if size.strip().isdigit():
            sizes[path.strip()] = int(size)
    dead = sum(sizes.get(path, 0) for path in run("nix-store", "--gc", "--print-dead").splitlines())
    total = sum(sizes.values())
    return total, dead


def main():
    output = Path(sys.argv[1])
    home = Path.home()
    disk = os.statvfs(home)
    total, free = disk.f_blocks * disk.f_frsize, disk.f_bavail * disk.f_frsize
    used = total - disk.f_bfree * disk.f_frsize

    sizes = home_sizes(home)
    top = sorted(((size, path) for path, size in sizes.items() if path.parent == home), reverse=True)
    entries = []
    for size, path in top[:ENTRIES]:
        if size < SMALLEST:
            break
        inside = sorted(((s, p) for p, s in sizes.items() if p.parent == path), reverse=True)
        entries.append({
            "name": path.name,
            "path": str(path),
            "bytes": size,
            "children": [{"name": p.name, "path": str(p), "bytes": s} for s, p in inside[:CHILDREN] if s >= SMALLEST],
        })

    store, dead = nix_store()
    entries.append({
        "name": "Nix store",
        "path": "/nix/store",
        "bytes": store,
        "children": [{"name": "in use", "bytes": store - dead}, {"name": "collectable", "bytes": dead}],
    })

    # What neither the home directory nor the store accounts for.
    rest = used - sizes.get(home, 0) - store
    if rest >= SMALLEST:
        entries.append({"name": "System", "path": "/", "bytes": rest, "children": []})
    other = sizes.get(home, 0) - sum(e["bytes"] for e in entries if e["path"].startswith(str(home)))
    if other >= SMALLEST:
        entries.append({"name": "Other in home", "path": str(home), "bytes": other, "children": []})
    entries.sort(key=lambda entry: entry["bytes"], reverse=True)

    output.parent.mkdir(parents=True, exist_ok=True)
    handle, temporary = tempfile.mkstemp(dir=output.parent, prefix=".disk-")
    with os.fdopen(handle, "w") as file:
        json.dump({"scanned": int(time.time()), "total": total, "used": used, "free": free, "entries": entries}, file)
    os.replace(temporary, output)


if __name__ == "__main__":
    main()
