# JiuMi-Inventory — Repository Guidelines

## Git Branching & PR Policy

- **Protected branches**: `master` (release) and `dev` (integration) MUST NOT be pushed to directly. Direct pushes, force pushes, and branch deletion are blocked.
- **Development branch**: All changes MUST branch from the latest `dev` (`git fetch origin && git checkout -b <feat|fix|docs|chore>/<name> origin/dev`).
- **Day-to-day development flow**: Work branch → open a Pull Request targeting `dev`.
- **Release flow**: `master` ONLY accepts Pull Requests from `dev` (enforced by `.github/workflows/enforce-master-pr-from-dev.yml` and GitHub branch protection rules). Merge `dev -> master` with a merge commit so the two long-lived branches stay in sync.
- **Human-only merge boundary**: Agents are strictly limited to opening Pull Requests and returning the PR URL. **Only a human may merge PRs** — agents MUST NEVER execute `gh pr merge` or call any Merge API.
- **PR descriptions**: Follow the `pr` skill (`## Summary`, `## Evidence`, and `## Merge Danger`) whenever drafting or updating a Pull Request body.
