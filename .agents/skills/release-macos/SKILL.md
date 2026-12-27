---
name: release-macos
description: >-
  Standard operating procedure for releasing, verifying, or rolling back Aurelix for macOS.
  Use when the user asks to release a new version ("发布新版本"), bump version.json, push the
  release branch, inspect GitHub Actions macOS release builds, verify Sparkle appcast.xml /
  Cloudflare R2 artifacts, or roll back a release.
---

# Release Aurelix for macOS

## Gate Before Mutating

Follow `AGENTS.md` Rule 0 and the `git-operations` skill (`.agents/skills/git-operations/SKILL.md`) before modifying `version.json` or pushing branches:
1. Read `version.json` and run `git status -sb`, `git fetch origin main release`, and `git log --oneline origin/release..main` to list unreleased commits.
2. Propose the target SemVer `version` (`X.Y.Z`) and incremented integer `build`, then wait for explicit user approval.

## Standard Release SOP

### 1. Pre-release Verification on `main`

```bash
swift test --package-path Packages/AurelixCore
node Scripts/publish-release-r2.mjs --self-test
./Scripts/sync-contracts.sh --check
```

- **Contract check note**: `sync-contracts.sh --check` compares against the local sibling repo `/Users/danielssun/Projects/aurelix`. If drift is reported **only** in `Contracts/manifest.json` and `Contracts/README.md` (i.e. `schemas.json` and `client-schemas.json` are unchanged), it only means the sibling repo's `HEAD` moved and does **not** block a macOS release.

### 2. Bump `version.json` & Push `main`

Update `version.json` (`version` = strict SemVer `X.Y.Z`, `build` = previous `build + 1`):

```bash
git add version.json
git commit -m "chore: bump version to <version> (build <build>)"
git push origin main
```

### 3. Promote `main` to `release` & Trigger CI

Follow the **Release Branch Policy** in `.agents/skills/git-operations/SKILL.md`. `.github/workflows/release.yml` runs automatically on push to `release` **only when `version.json.version` changes** (CI syncs `version.json` into `Aurelix.xcodeproj/project.pbxproj` automatically):

```bash
git push origin main:release
```

- Never commit directly to `release`, and never force-push to `release` without explicit authorization.
- If promotion fails due to branch divergence, stop and report the issue without automatically merging, rebasing, or overwriting `release`.

### 4. Verify Pipeline & Live Feed

```bash
gh run list --branch release --limit 3
```

After the workflow finishes:
- Confirm `curl -fsSL https://releases.aurelixes.com/macos/appcast.xml` serves the new `<sparkle:shortVersionString>`, `<sparkle:version>`, R2 `.zip` URL, `length`, `sha256`, and `sparkle:edSignature`, and `curl -fsSL https://releases.aurelixes.com/macos/latest.json` serves both `dmg` and `zip` artifacts with `url`, `size`, and `sha256`.
- R2 retains the latest 10 SemVer versions (`macos/v<version>/`) via `Scripts/publish-release-r2.mjs --keep 10`, and GitHub Release `v<version>` is published in parallel.

## Secrets, Architecture & Rollback

For GitHub Repository Secrets, Developer ID / notarization / Sparkle EdDSA key setup, R2 object layout, rollback steps, and QA first-launch reset (`Scripts/reset-first-launch.sh`), read [docs/release-runbook.md](../../../docs/release-runbook.md).
