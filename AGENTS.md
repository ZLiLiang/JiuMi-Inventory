# JiuMi-Inventory — Repository Guidelines

## Git Branching & PR Policy

- **Protected branches**: `master` (release) and `dev` (integration) MUST NOT be pushed to directly. Direct pushes, force pushes, and branch deletion are blocked.
- **Development branch**: All changes MUST branch from the latest `dev` (`git fetch origin && git checkout -b <feat|fix|docs|chore>/<name> origin/dev`).
- **Day-to-day development flow**: Work branch → open a Pull Request targeting `dev`.
- **Release flow**: `master` ONLY accepts Pull Requests from `dev` (enforced by `.github/workflows/enforce-master-pr-from-dev.yml` and GitHub branch protection rules). Merging `dev -> master` with an unreleased `pubspec.yaml` version automatically triggers `.github/workflows/auto-release-on-master.yml` to create the `v<semver>` GitHub Release (using the `dev -> master` PR body as release notes, or auto-generated notes if empty) and run all three platform release build workflows; no manual `master -> dev` reverse merge is required.
- **Human-only merge boundary**: Agents are strictly limited to opening Pull Requests and returning the PR URL. **Only a human may merge PRs** — agents MUST NEVER execute `gh pr merge` or call any Merge API.
- **PR descriptions**: Follow the `pr` skill (`## Summary`, `## Evidence`, and `## Merge Danger`) for feature/fix PRs targeting `dev`. For `dev -> master` release PRs, write the PR body directly in user-facing Chinese release notes format (per the `release-notes` skill) so `auto-release-on-master.yml` publishes it cleanly as the GitHub Release notes.

## Agent skills

### Issue tracker

Issues and specs are tracked in GitHub Issues (`ZLiLiang/JiuMi-Inventory`) via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five canonical triage labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` and `docs/adr/` at repo root). See `docs/agents/domain.md`.

### Testing & QA

When the user asks to test or verify the app (for example, "测试一下", "测一下软件", "跑测试", "验收", or "test the app") without specifying a test mode or scope, **do not guess or jump straight into `flutter test`**. Proactively offer the interactive testing mode menu defined in `.agents/skills/ai-e2e-test/SKILL.md` (Quick E2E Regression, Full 3-Platform Release QA, Targeted Exploratory Testing via Loopback Bridge, iOS CI Visual Review Only, or Unit/Widget Tests Only) and wait for their choice.

## Development Environment & Toolchain

- See [README.md](README.md#development-environment--toolchain) for the verified local toolchain and exact versions (`Flutter 3.50.3` / `Dart 3.14.3`, `Visual Studio 2022 17.14.25` with C++ desktop workload, `Temurin JDK 17.0.21.1+2`, CLI-only `Android SDK 36.0.0`, `Inno Setup 7.1.1`).
- Keep `PUB_CACHE` and `GRADLE_USER_HOME` pointed outside `C:` (`D:\Tools\cache\...`) when running `flutter`, `dart`, or Gradle commands.

