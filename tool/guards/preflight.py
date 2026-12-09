#!/usr/bin/env python3
"""Pre-commit architecture gate.

Runs the statically-checkable subset of `test/architecture/architecture_hygiene_test.dart`
without a Dart toolchain, so a violation is caught before it reaches a commit.

Exists because during remediation I twice pushed lib files over the 800-line
limit with explanatory comments and did not notice until the end of the wave.

Usage:
    python3 tool/guards/preflight.py           # report
    python3 tool/guards/preflight.py --strict  # non-zero exit on violation

This is a convenience net, NOT a replacement for the real guard test. It only
covers the rules that can be evaluated with grep-like checks. The authoritative
check is `flutter test test/architecture/`.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]

MAX_LINES = 800


def lib_dart_files() -> list[pathlib.Path]:
    out = subprocess.run(
        ["git", "ls-files", "lib"],
        cwd=REPO,
        capture_output=True,
        text=True,
        check=True,
    ).stdout.split()
    # `git ls-files` reports index entries, including paths staged as deleted
    # but not yet committed. Reading those raised FileNotFoundError mid-run
    # and aborted the whole guard check, so filter to what is on disk.
    return [REPO / f for f in out if f.endswith(".dart") and (REPO / f).is_file()]


def is_generated(p: pathlib.Path) -> bool:
    name = p.name
    rel = p.relative_to(REPO).as_posix()
    return (
        name.endswith(".g.dart")
        or name.endswith(".freezed.dart")
        or rel.startswith("lib/l10n/")
    )


def check_file_length(files: list[pathlib.Path]) -> list[str]:
    problems = []
    for f in files:
        if is_generated(f):
            continue
        n = len(f.read_text(encoding="utf-8", errors="replace").splitlines())
        if n > MAX_LINES:
            problems.append(
                f"{f.relative_to(REPO)} is {n} lines (limit {MAX_LINES})"
                " -- extract, do not trim comments and do not raise the limit"
            )
    return problems


def check_forbidden_patterns(files: list[pathlib.Path]) -> list[str]:
    """Checks the guard rules that are pure text patterns."""
    counts: dict[str, list[str]] = {
        "extendStateNotifier": [],
        "withOpacity": [],
        "print(": [],
        "catchBare": [],
    }
    for f in files:
        if is_generated(f):
            continue
        text = f.read_text(encoding="utf-8", errors="replace")
        rel = f.relative_to(REPO).as_posix()
        for lineno, line in enumerate(text.splitlines(), 1):
            stripped = line.strip()
            if re.search(r"\bextends\s+StateNotifier\b", line):
                counts["extendStateNotifier"].append(f"{rel}:{lineno}")
            if ".withOpacity(" in line:
                counts["withOpacity"].append(f"{rel}:{lineno}")
            if re.search(r"(?<![\w.])print\(", line) and not stripped.startswith("//"):
                counts["print("].append(f"{rel}:{lineno}")
            if stripped == "catch (_) {}":
                counts["catchBare"].append(f"{rel}:{lineno}")

    problems = []
    for rule, sites in counts.items():
        if sites:
            shown = "\n    ".join(sites[:10])
            more = "" if len(sites) <= 10 else f"\n    ... and {len(sites) - 10} more"
            problems.append(f"{rule}: {len(sites)} site(s)\n    {shown}{more}")
    return problems


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--strict", action="store_true")
    args = ap.parse_args()

    files = lib_dart_files()
    problems = check_file_length(files) + check_forbidden_patterns(files)

    print(f"scanned {len(files)} lib/**/*.dart files")
    if not problems:
        print("OK: no statically-checkable guard violation")
        return 0

    print(f"\n{len(problems)} guard violation group(s):\n")
    for p in problems:
        print(f"  - {p}\n")
    return 1 if args.strict else 0


if __name__ == "__main__":
    sys.exit(main())
