# Notes formerly inside `lib/`

These 8 markdown files were committed under `lib/` at `6653df1` (P2-14). They are
build/summary artefacts — implementation notes, upload guides, and a
`TASK_5_1_SUMMARY.md` — that have no business in the source tree: they ship in
the repo, appear in IDE source listings, and are counted by any tool that audits
`lib/`.

They were moved here rather than deleted because two of them
(`features_workout_data_EXERCISE_UPLOAD_GUIDE.md`,
`features_nutrition_data_datasources_FOOD_UPLOAD_README.md`) describe the
catalog ingestion workflow and are still the only written record of it.

The filename prefix keeps the original path recognisable. None of them are
referenced from code, and the references in `.kiro/EXERCISE_UPLOAD_IMPLEMENTATION.md`
now point at a stale path — that file is itself historical.
