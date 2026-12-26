#!/usr/bin/env python3
"""Checks and fetches what toolchain.toml pins.

usage: tools/pins.py doctor             verify blood, clang and gcc against the lock
       tools/pins.py fetch NAME...      fetch external suites into build/ext, verified by hash
       tools/pins.py path NAME          print where a fetched suite lives
"""
import hashlib, pathlib, re, shutil, subprocess, sys, tarfile, tomllib, urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOCK = tomllib.loads((ROOT / "toolchain.toml").read_text())
EXT = ROOT / "build" / "ext"

def out(*argv):
    try:
        return subprocess.run(argv, capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError) as e:
        sys.exit(f"pins: cannot run {argv[0]}: {e}")

def versions():
    blood = re.search(r"blood (\S+) \(#(\w+)", out("blood", "--version"))
    clang = re.search(r"version (\d+\.\d+\.\d+)", out("clang", "--version"))[1]
    gcc = re.search(r"(\d+\.\d+\.\d+)", out("gcc", "-dumpfullversion"))[1]
    return blood[1], blood[2], clang, gcc

def doctor():
    ver, build, clang, gcc = versions()
    b = LOCK["blood"]
    ok = (ver, build) == (b["version"], b["build"])
    host = next((h["name"] for h in LOCK["host"] if (h["clang"], h["gcc"]) == (clang, gcc)), None)
    print(f"{'ok  ' if ok else 'BAD '} blood {ver} #{build} (pinned {b['version']} #{b['build']})")
    print(f"{'ok  ' if host else 'BAD '} clang {clang}, gcc {gcc} (host profile: {host or 'none matches'})")
    return 0 if ok and host else 1

def path(name):
    if name not in LOCK["ext"]:
        sys.exit(f"pins: '{name}' is not pinned")
    return EXT / name

def fetch(name):
    dst, spec = path(name), LOCK["ext"][name]
    if "git" in spec:
        if not dst.exists():
            dst.parent.mkdir(parents=True, exist_ok=True)
            ref = ["--branch", spec["tag"]] if "tag" in spec else []
            subprocess.run(["git", "-c", "advice.detachedHead=false", "clone", "-q", "--depth", "1", *ref, spec["git"], str(dst)], check=True)
        got = out("git", "-C", str(dst), "rev-parse", "HEAD").strip()
        if got != spec["commit"] and "tag" not in spec:
            subprocess.run(["git", "-C", str(dst), "fetch", "-q", "--depth", "1", "origin", spec["commit"]], check=True)
            subprocess.run(["git", "-C", str(dst), "checkout", "-q", spec["commit"]], check=True)
            got = out("git", "-C", str(dst), "rev-parse", "HEAD").strip()
        if got != spec["commit"]:
            sys.exit(f"pins: {name} is at {got}, expected {spec['commit']}")
        if out("git", "-C", str(dst), "status", "--porcelain", "--untracked-files=no").strip():
            sys.exit(f"pins: {name} has local modifications")
    elif not dst.exists():
        dst.parent.mkdir(parents=True, exist_ok=True)
        data = urllib.request.urlopen(spec["url"], timeout=120).read()
        if hashlib.sha256(data).hexdigest() != spec["sha256"]:
            sys.exit(f"pins: {name} does not match its pinned sha256")
        arc, tmp = dst.with_suffix(".tgz"), dst.with_suffix(".tmp")
        arc.write_bytes(data)
        with tarfile.open(arc) as t:
            t.extractall(tmp, filter="data")
        arc.unlink()
        next(tmp.iterdir()).rename(dst)
        shutil.rmtree(tmp)
    print(f"ok   {name}: {dst}")

if __name__ == "__main__":
    a = sys.argv[1:]
    if a == ["doctor"]: sys.exit(doctor())
    elif len(a) > 1 and a[0] == "fetch": [fetch(n) for n in a[1:]]
    elif len(a) == 2 and a[0] == "path": print(path(a[1]))
    else: sys.exit(__doc__)
