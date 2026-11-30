# Grimoire

This repo is public: tests, fixtures, sample data, docs and comments must be generic, with no personal data (real names, journal text, people, health, money, machine names).

- Before calling a change done, run `scripts/check` (format, lint, every test suite; CI runs the same script, plus release-mode performance budgets and the app builds). `scripts/check --fast` is format and lint only; `swiftformat .` fixes formatting. Rules: `.swiftformat`, `.swiftlint.yml` (tests may force-cast: `*/Tests/.swiftlint.yml`).
- Layout, build and test commands: `README.md`. Design spec: `docs/`.
- Machine-specific and personal details (device ids, hosts, the sync hub's setup) belong in a gitignored `CLAUDE.local.md`, never here.
