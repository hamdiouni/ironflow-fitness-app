# Developer scratch removed from `scripts/` (P2-18)

These six files were committed under `scripts/` at `6653df1`. They are one-off
developer aids, not part of any build, test, or deploy path — no workflow, tool,
or Makefile references any of them. They are archived here rather than deleted
because they document how earlier contributors worked.

| File | Why it was removed |
|:---|:---|
| `fix_freezed.ps1`, `remove_freezed.ps1` | One-off PowerShell migrations for a `freezed` dependency this project no longer uses. |
| `run_web.ps1` | Windows-only local web runner; superseded by the documented `flutter run -d chrome`. |
| `test_gemini_api.dart` | Standalone API smoke script. Reads `GEMINI_API_KEY` from `.env`, which is the correct pattern, but it is unrelated to the app and was never in CI. |
| `test_openai_api.dart` | Same for OpenAI. This project does not use OpenAI. |
| `setup_wave1_worktrees.ps1` | Wave-1 worktree setup. It references `backend/ai_proxy/`, which was **deleted** in `0c25376` (P1-14: the second AI proxy with a JWT verification bypass), so it is now actively misleading. |

If one of these is ever needed again, it belongs in a `tool/` directory with a
test, not in `scripts/` alongside the scripts CI actually runs.

**Kept in `scripts/`:** `check_coverage.py` and `check_perf_budgets.py` (both
invoked by CI), `pre-commit-secrets-check.sh` (invoked by the guard tooling), and
the catalog generators (`gen_db.py`, `gen_foods.py`, `generate_foods.py`,
`generate_sync_code.sh`, `generate_verified_foods_json.dart`,
`verify_youtube_oembed.py`, `serve_web_nocache.py`).
