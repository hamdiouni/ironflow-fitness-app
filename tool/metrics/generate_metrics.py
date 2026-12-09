#!/usr/bin/env python3
"""IronFlow single-source-of-truth metrics generator.

P2-8 (remediation): the repository carried three mutually inconsistent
coverage numbers — README said 71.73 %, docs/audit/SCORECARD.md said 63.40 %,
and docs/quality/coverage_baseline.json said 69.27 %. Nothing generated any of
them, so nothing could refute any of them.

This script reads the machine artifacts produced by a real build and writes:

    docs/quality/METRICS.json   machine-readable
    docs/quality/METRICS.md     human-readable, linked from README

Every number published in README/CHANGELOG/docs must come from this file.
CI runs it after the test step; humans never hand-type these values.

Inputs (all optional — missing inputs are reported as "unavailable" rather
than guessed, because a missing number must never silently become a claim):

    coverage/lcov.info                                  test coverage
    build/test-results/android.xml (or *.xml)           test counts (JUnit)
    build/analyzer.txt                                  analyzer output

Usage:
    python3 tool/metrics/generate_metrics.py
    python3 tool/metrics/generate_metrics.py --repo-root . --require-coverage
"""

from __future__ import annotations

import argparse
import datetime as _dt
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from xml.etree import ElementTree

EXIT_OK = 0
EXIT_MISSING_REQUIRED = 1


# --------------------------------------------------------------------------- #
# helpers
# --------------------------------------------------------------------------- #

def _git(repo: Path, *args: str) -> str | None:
    try:
        out = subprocess.run(
            ["git", *args],
            cwd=repo,
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )
        return out.stdout.strip() or None
    except (OSError, subprocess.SubprocessError):
        return None


def read_lcov(path: Path) -> dict | None:
    """Overall line coverage from an lcov.info file."""
    if not path.is_file():
        return None
    found = 0
    hit = 0
    files = 0
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("LF:"):
            found += int(line[3:] or 0)
        elif line.startswith("LH:"):
            hit += int(line[3:] or 0)
        elif line == "end_of_record":
            files += 1
    if found == 0:
        return None
    return {
        "lines_found": found,
        "lines_hit": hit,
        "percent": round(hit / found * 100.0, 2),
        "files": files,
    }


def read_junit(path: Path) -> dict | None:
    """Aggregate test counts from a JUnit XML report."""
    if not path.is_file():
        return None
    try:
        root = ElementTree.parse(path).getroot()
    except ElementTree.ParseError:
        return None
    suites = [root] if root.tag == "testsuite" else list(root.iter("testsuite"))
    if not suites:
        return None
    total = failures = errors = skipped = 0
    for s in suites:
        total += int(s.get("tests", 0) or 0)
        failures += int(s.get("failures", 0) or 0)
        errors += int(s.get("errors", 0) or 0)
        skipped += int(s.get("skipped", 0) or 0)
    return {
        "total": total,
        "passed": total - failures - errors - skipped,
        "failed": failures + errors,
        "skipped": skipped,
    }


def read_analyzer(path: Path) -> dict | None:
    """Counts from `flutter analyze` output."""
    if not path.is_file():
        return None
    text = path.read_text(encoding="utf-8", errors="replace")
    patterns = {
        "errors": r"(\d+)\s+error",
        "warnings": r"(\d+)\s+warning",
        "infos": r"(\d+)\s+info",
    }
    result = {"raw_lines": len(text.splitlines())}
    for key, pat in patterns.items():
        m = re.search(pat, text)
        result[key] = int(m.group(1)) if m else 0
    result["clean"] = result["errors"] == 0 and result["warnings"] == 0
    return result


def count_guard_baseline(repo: Path) -> dict:
    """Cheap greps that must trend down. Reported, never gated here."""
    lib = repo / "lib"
    if not lib.is_dir():
        return {}
    dart = list(lib.rglob("*.dart"))
    gen = {".freezed.dart", ".g.dart"}
    hand = [
        p
        for p in dart
        if not p.name.endswith(tuple(gen))
        and not p.name.startswith("app_localizations")
    ]

    def count(pattern: str) -> int:
        total = 0
        rx = re.compile(pattern)
        for p in hand:
            try:
                total += len(rx.findall(p.read_text(encoding="utf-8", errors="replace")))
            except OSError:
                continue
        return total

    largest = 0
    largest_name = ""
    for p in hand:
        try:
            # Must match the architecture guard, which uses
            # `file.readAsLinesSync().length`. splitlines() has identical
            # semantics and does not invent a trailing empty line.
            n = len(p.read_text(encoding="utf-8", errors="replace").splitlines())
        except OSError:
            continue
        if n > largest:
            largest, largest_name = n, str(p.relative_to(repo))

    return {
        "hand_written_files": len(hand),
        "largest_hand_written_file": {"path": largest_name, "lines": largest},
        "autodispose_or_keepalive": count(r"autoDispose|keepAlive"),
        "bare_catch": count(r"catch \(_\)"),
        "applogger_error_calls": count(r"AppLogger\.error"),
        "applogger_debug_calls": count(r"AppLogger\.debug"),
        "word_dynamic": count(r"\bdynamic\b"),
        "statnotifier": count(r"\bStateNotifier\b"),
        "with_opacity": count(r"\.withOpacity\("),
    }


def collect(repo: Path) -> dict:
    return {
        "schema_version": 1,
        "generated_at_utc": _dt.datetime.now(_dt.timezone.utc)
        .replace(microsecond=0)
        .isoformat()
        .replace("+00:00", "Z"),
        "commit": _git(repo, "rev-parse", "HEAD"),
        "commit_short": _git(repo, "rev-parse", "--short", "HEAD"),
        "branch": _git(repo, "rev-parse", "--abbrev-ref", "HEAD"),
        "dirty": bool(_git(repo, "status", "--porcelain")),
        "coverage": read_lcov(repo / "coverage/lcov.info"),
        "tests": read_junit(repo / "build/test-results/junit.xml"),
        "analyzer": read_analyzer(repo / "build/analyzer.txt"),
        "guard_baseline": count_guard_baseline(repo),
    }


def render_md(m: dict) -> str:
    def fmt(v, suffix=""):
        return "unavailable" if v is None else f"{v}{suffix}"

    cov = m["coverage"]
    tests = m["tests"]
    ana = m["analyzer"]
    gb = m.get("guard_baseline") or {}

    lines = [
        "# IronFlow Metrics",
        "",
        "> **Generated file — do not edit by hand.**",
        "> Regenerate with `python3 tool/metrics/generate_metrics.py`.",
        "> Any number published in README, CHANGELOG or docs must come from here.",
        "",
        "| Field | Value |",
        "|:---|:---|",
        f"| Commit | `{m.get('commit_short') or 'unknown'}` |",
        f"| Branch | `{m.get('branch') or 'unknown'}` |",
        f"| Generated (UTC) | {m['generated_at_utc']} |",
        f"| Working tree dirty | {m.get('dirty')} |",
        "",
        "## Tests",
        "",
    ]
    if tests:
        lines += [
            "| Metric | Count |",
            "|:---|---:|",
            f"| Total | {tests['total']} |",
            f"| Passed | {tests['passed']} |",
            f"| Failed | {tests['failed']} |",
            f"| Skipped | {tests['skipped']} |",
        ]
    else:
        lines.append("_Unavailable: no JUnit report was produced by this run._")
        lines.append("")
        lines.append("The suite has not been executed, so the test count is **not** a claim.")

    lines += ["", "## Coverage", ""]
    if cov:
        lines += [
            f"Line coverage: **{cov['percent']} %** "
            f"({cov['lines_hit']} / {cov['lines_found']} lines across {cov['files']} files).",
        ]
    else:
        lines.append("_Unavailable: no `coverage/lcov.info` in this run._")

    lines += ["", "## Static analysis", ""]
    if ana:
        verdict = "clean" if ana["clean"] else "**not clean**"
        lines.append(
            f"`flutter analyze` reported {ana['errors']} errors and "
            f"{ana['warnings']} warnings — {verdict}."
        )
    else:
        lines.append("_Unavailable: `flutter analyze` output was not captured._")

    lines += [
        "",
        "## Guard baseline (must trend down)",
        "",
        "| Counter | Value |",
        "|:---|---:|",
    ]
    labels = {
        "hand_written_files": "Hand-written files in `lib/`",
        "autodispose_or_keepalive": "`autoDispose` / `keepAlive` occurrences",
        "bare_catch": "Bare `catch (_)`",
        "applogger_error_calls": "`AppLogger.error` calls",
        "applogger_debug_calls": "`AppLogger.debug` calls",
        "word_dynamic": "Word `dynamic`",
        "statnotifier": "`StateNotifier` (must stay 0)",
        "with_opacity": "`.withOpacity(` (must stay 0)",
    }
    for key, label in labels.items():
        if key in gb:
            lines.append(f"| {label} | {gb[key]} |")
    big = gb.get("largest_hand_written_file")
    if big:
        lines.append(
            f"| Largest hand-written file | `{big['path']}` ({big['lines']} lines) |"
        )

    lines += [
        "",
        "---",
        "",
        "## Why some values are `unavailable`",
        "",
        "A missing measurement is reported as unavailable rather than carried over",
        "from a previous run. An unmeasured number that looks precise is exactly the",
        "failure mode this file exists to prevent.",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo-root", type=Path, default=Path("."))
    ap.add_argument("--out-json", type=Path, default=Path("docs/quality/METRICS.json"))
    ap.add_argument("--out-md", type=Path, default=Path("docs/quality/METRICS.md"))
    ap.add_argument(
        "--require-coverage",
        action="store_true",
        help="Exit non-zero when coverage/lcov.info is missing (use in CI).",
    )
    args = ap.parse_args()

    repo = args.repo_root.resolve()
    metrics = collect(repo)

    out_json = repo / args.out_json if not args.out_json.is_absolute() else args.out_json
    out_md = repo / args.out_md if not args.out_md.is_absolute() else args.out_md
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_md.parent.mkdir(parents=True, exist_ok=True)

    out_json.write_text(json.dumps(metrics, indent=2) + "\n", encoding="utf-8")
    out_md.write_text(render_md(metrics), encoding="utf-8")

    print(f"wrote {out_json}")
    print(f"wrote {out_md}")

    cov = metrics["coverage"]
    tests = metrics["tests"]
    print(
        "coverage:",
        f"{cov['percent']}%" if cov else "unavailable",
        "| tests:",
        tests["total"] if tests else "unavailable",
    )

    if args.require_coverage and cov is None:
        print("ERROR: --require-coverage set but coverage/lcov.info is missing", file=sys.stderr)
        return EXIT_MISSING_REQUIRED
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
