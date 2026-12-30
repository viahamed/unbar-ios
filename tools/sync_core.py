#!/usr/bin/env python3
"""Keep the shared Go core in sync with the Android repository.

`core/`, `third_party/soar/` and `third_party/psiphon-dtls/` in this
repository are byte-identical copies of the same directories in
viahamed/unbar (the Android app); `core/go.mod` resolves its Soar
dependency through
`replace github.com/getlantern/soar => ../third_party/soar` and the
Psiphon-patched pion/dtls through
`replace github.com/pion/dtls/v2 => ../third_party/psiphon-dtls`, so
both vendored copies must be present for the core to build at all.

The committed manifest `tools/core-manifest.sha256` records the
SHA-256 of every file under `core/`, `third_party/soar/` and
`third_party/psiphon-dtls/`. Modes:

  python3 tools/sync_core.py --check
      Verify the working tree against the manifest (default mode).
      Fails on changed, missing or extra files. This is what CI and
      ios/tools/verify_ios.py run; it needs no sibling checkout.

  python3 tools/sync_core.py --write-manifest
      Regenerate the manifest from the current working tree. Run this
      after an intentional core update, and commit the result.

  python3 tools/sync_core.py --sync [--from ../unbar]
      Replace `core/`, `third_party/soar/` and
      `third_party/psiphon-dtls/` with the copies from a
      sibling checkout of viahamed/unbar (default: ../unbar next to
      this repository), then regenerate the manifest. Files that exist
      only here are deleted, so the result is byte-identical to the
      source. Review `git status`/`git diff` before committing.

  python3 tools/sync_core.py --check-sibling [--from ../unbar]
      Report any drift between this repository and the sibling
      checkout without changing anything.

Standard library only.
"""
import argparse
import hashlib
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(ROOT, "tools", "core-manifest.sha256")
TREES = ("core", os.path.join("third_party", "soar"),
         os.path.join("third_party", "psiphon-dtls"))
SKIP_DIRS = {".git", "__pycache__"}
SKIP_FILES = {".DS_Store"}
# The Android build leaves a sources jar in core/; iOS does not use it
# and it is not committed here, so sync/manifest skip it.
SKIP_SUFFIXES = (".jar",)


def iter_files(base):
    """Yield repo-relative paths of every file under the synced trees."""
    for tree in TREES:
        top = os.path.join(base, tree)
        if not os.path.isdir(top):
            continue
        for dirpath, dirnames, filenames in os.walk(top):
            dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
            for name in sorted(filenames):
                if name in SKIP_FILES or name.endswith(SKIP_SUFFIXES):
                    continue
                full = os.path.join(dirpath, name)
                yield os.path.relpath(full, base).replace(os.sep, "/")


def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def current_hashes(base):
    return {rel: digest(os.path.join(base, rel)) for rel in iter_files(base)}


def read_manifest():
    entries = {}
    if not os.path.exists(MANIFEST):
        return entries
    with open(MANIFEST, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            sha, _, rel = line.partition("  ")
            entries[rel.strip()] = sha.strip()
    return entries


def write_manifest():
    hashes = current_hashes(ROOT)
    if not hashes:
        print("error: no files under core/, third_party/soar/ or "
              "third_party/psiphon-dtls/", file=sys.stderr)
        return 1
    with open(MANIFEST, "w", encoding="utf-8", newline="\n") as f:
        for rel in sorted(hashes):
            f.write("%s  %s\n" % (hashes[rel], rel))
    print("wrote %s (%d files)" % (os.path.relpath(MANIFEST, ROOT), len(hashes)))
    return 0


def check():
    expected = read_manifest()
    if not expected:
        print("FAIL: %s missing or empty; run --write-manifest"
              % os.path.relpath(MANIFEST, ROOT))
        return 1
    actual = current_hashes(ROOT)
    problems = []
    for rel in sorted(set(expected) | set(actual)):
        if rel not in actual:
            problems.append("missing: %s" % rel)
        elif rel not in expected:
            problems.append("extra (not in manifest): %s" % rel)
        elif expected[rel] != actual[rel]:
            problems.append("changed: %s" % rel)
    if problems:
        print("FAIL: core manifest drift (%d problem(s)):" % len(problems))
        for p in problems:
            print("  " + p)
        print("If this change is intentional, sync from viahamed/unbar "
              "(--sync) or regenerate the manifest (--write-manifest).")
        return 1
    print("ok: core/ + third_party/soar + third_party/psiphon-dtls "
          "match the manifest (%d files)"
          % len(expected))
    return 0


def sibling_path(args):
    src = args.source
    if src is None:
        src = os.path.join(os.path.dirname(ROOT), "unbar")
    return os.path.abspath(src)


def check_sibling(args):
    src = sibling_path(args)
    if not os.path.isdir(os.path.join(src, "core")):
        print("FAIL: no core/ in sibling checkout %s" % src)
        return 1
    mine = current_hashes(ROOT)
    theirs = current_hashes(src)
    drift = [rel for rel in sorted(set(mine) | set(theirs))
             if mine.get(rel) != theirs.get(rel)]
    if drift:
        print("drift vs %s (%d file(s)):" % (src, len(drift)))
        for rel in drift:
            state = ("only here" if rel not in theirs
                     else "only in sibling" if rel not in mine else "differs")
            print("  %s (%s)" % (rel, state))
        return 1
    print("ok: core/ + third_party/soar + third_party/psiphon-dtls "
          "identical to %s (%d files)"
          % (src, len(mine)))
    return 0


def sync(args):
    src = sibling_path(args)
    for tree in TREES:
        if not os.path.isdir(os.path.join(src, tree)):
            print("error: %s not found in sibling checkout %s"
                  % (tree, src), file=sys.stderr)
            return 1
    if os.path.abspath(src) == ROOT:
        print("error: source is this repository", file=sys.stderr)
        return 1
    for tree in TREES:
        dst = os.path.join(ROOT, tree)
        if os.path.isdir(dst):
            shutil.rmtree(dst)
        shutil.copytree(os.path.join(src, tree), dst,
                        ignore=shutil.ignore_patterns(".git", "__pycache__",
                                                      ".DS_Store", "*.jar"))
        print("synced %s from %s" % (tree, src))
    return write_manifest()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true",
                       help="verify against the manifest (default)")
    group.add_argument("--write-manifest", action="store_true",
                       help="regenerate tools/core-manifest.sha256")
    group.add_argument("--sync", action="store_true",
                       help="copy core/ + third_party/soar + "
                            "third_party/psiphon-dtls from the sibling "
                            "viahamed/unbar checkout, then regenerate the manifest")
    group.add_argument("--check-sibling", action="store_true",
                       help="report drift vs the sibling checkout, change nothing")
    parser.add_argument("--from", dest="source", default=None,
                        help="sibling viahamed/unbar checkout (default: ../unbar)")
    args = parser.parse_args()
    if args.write_manifest:
        return write_manifest()
    if args.sync:
        return sync(args)
    if args.check_sibling:
        return check_sibling(args)
    return check()


if __name__ == "__main__":
    sys.exit(main())
