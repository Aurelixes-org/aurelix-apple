# Aurelix for macOS Release Runbook

Standard operating procedure for building, signing, notarizing, publishing, and rolling back **Aurelix for macOS** (Universal Binary: `arm64` + `x86_64`, macOS 13.0+).

---

## 1. Release Model & Single Source of Truth

- **Development branch**: `main`
- **Production release branch**: `release`
- **Version source of truth**: `version.json` at repo root:
  ```json
  {
    "version": "0.1.0",
    "build": 1
  }
  ```
  - `version`: strict SemVer `X.Y.Z` (no leading `v`), synced into `MARKETING_VERSION` (`CFBundleShortVersionString`).
  - `build`: monotonically increasing integer, synced into `CURRENT_PROJECT_VERSION` (`CFBundleVersion`) and used by Sparkle 2 `<sparkle:version>` for update comparison.
- **Automated trigger**: `.github/workflows/release.yml` listens to `push` on `release` when `version.json` is modified, and runs a `check-version` gate:
  - Only when `version.json`'s `version` field actually changes compared to `github.event.before` (or on the initial push creating `release`) does the pipeline run `verify` + `build` (in parallel) → `publish`.
  - Pushing commits to `release` without changing `version.json.version` skips release jobs cleanly.
  - During CI build, `version.json` is automatically synced into `Aurelix.xcodeproj/project.pbxproj` (`MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`).
- **Manual fallback**: GitHub Actions → **Release macOS (Universal)** → **Run workflow** (`workflow_dispatch`, optional `version` and `build` overrides; defaults to `version.json`).

---

## 2. Build Artifacts & Bundled Assets

| Target | Runner | Installers | Sparkle 2 Updater Artifact |
|---|---|---|---|
| `macos-universal` (`arm64` + `x86_64`) | `macos-15` | `Aurelix-<version>-universal.dmg` (+ `.sha256`) | `Aurelix-<version>-universal.zip` (+ `.sha256` & `sparkle:edSignature` in `appcast.xml`) |

Every bundle automatically includes:
- `Contents/Helpers/aurelix-core` — Official unmodified Mihomo `v1.19.35` Universal Binary fetched & SHA-256 verified by `Scripts/fetch-mihomo.sh`.
- `Contents/Helpers/aurelix-watchdog` — Crash-safe system proxy watchdog compiled from `Watchdog/`.
- `Contents/Library/LaunchDaemons/link.aurelixes.macos.helper` — `SMAppService.daemon` privileged TUN helper compiled from `Helper/`.
- `Contents/Resources/GeoSite.dat` & `GeoIP.dat` — Official MetaCubeX geodata seeded atomically into the data directory on first launch for offline instant startup.

---

## 3. Required GitHub Repository Secrets & Variables

Configure under **GitHub Repo → Settings → Secrets and variables → Actions → Repository secrets** (do **not** place in an Environment unless the workflow is updated to reference that environment):

### Cloudflare R2 Hosting (Shared with `aurelix-desktop`)

| Name | Kind | Required | Purpose |
|---|---|---|---|
| `R2_ACCOUNT_ID` | Secret | Yes | Cloudflare Account ID for `https://<id>.r2.cloudflarestorage.com` |
| `R2_BUCKET` | Secret | Yes | Cloudflare R2 bucket name (bound to custom domain `releases.aurelixes.com`) |
| `R2_ACCESS_KEY_ID` | Secret | Yes | R2 S3 API Token Access Key ID (`Object Read & Write` scoped to `R2_BUCKET`) |
| `R2_SECRET_ACCESS_KEY` | Secret | Yes | R2 S3 API Token Secret Access Key |
| `R2_PUBLIC_BASE_URL` | Variable | Optional | Public download base URL (defaults to `https://releases.aurelixes.com`) |

### Apple Code Signing, Notarization & Sparkle 2

| Name | Kind | Required | Purpose |
|---|---|---|---|
| `APPLE_CERTIFICATE_BASE64` | Secret | Production | Base64-encoded `.p12` export of the **Developer ID Application** certificate (`base64 -i cert.p12 \| pbcopy`) |
| `APPLE_CERTIFICATE_PASSWORD` | Secret | Production | Password protecting the exported `.p12` file |
| `APPLE_SIGN_IDENTITY` | Secret | Production | Signing identity string, e.g. `Developer ID Application: Name (TEAMID)` |
| `APPLE_ID` | Secret | Production | Apple ID email used for `xcrun notarytool` notarization |
| `APPLE_TEAM_ID` | Secret | Production | 10-character Apple Developer Team ID |
| `APPLE_APP_SPECIFIC_PASSWORD` | Secret | Production | App-Specific Password generated at `account.apple.com` for `notarytool` |
| `SPARKLE_PRIVATE_ED_KEY` | Secret | Production | Sparkle 2 Ed25519 private key (32/64-byte base64 seed from `generate_keys -x`, or PKCS#8 PEM) matching `Info.plist` `SUPublicEDKey` |
| `AURELIX_API_BASE_URL` | Variable | Optional | Production Control API base URL embedded at build time (defaults to `https://portal.aurelixes.com`) |

> **Graceful Fallback**: If `APPLE_CERTIFICATE_BASE64` / `APPLE_CERTIFICATE_PASSWORD` / `APPLE_SIGN_IDENTITY` are not configured yet, CI logs a warning and falls back to `--ad-hoc` signing (skipping notarization). If `SPARKLE_PRIVATE_ED_KEY` is omitted, `appcast.xml` is published without `sparkle:edSignature` (Sparkle will refuse to auto-install unsigned updates in production).
>
> **Security Rule**: Never commit `.p12` certificates, Apple credentials, `SPARKLE_PRIVATE_ED_KEY`, or R2 credentials into Git.

---

## 4. Cloudflare R2 Object Layout & Retention Policy

All release artifacts are hosted on **Cloudflare R2** alongside `aurelix-desktop`:

```text
<R2_BUCKET>/
└── macos/
    ├── appcast.xml                          # Cache-Control: no-cache, no-store, must-revalidate (Sparkle 2 .zip)
    ├── latest.json                          # Cache-Control: no-cache, no-store, must-revalidate (.dmg + .zip metadata)
    ├── v0.1.0/
    │   ├── Aurelix-0.1.0-universal.dmg      # Cache-Control: public, max-age=31536000, immutable
    │   ├── Aurelix-0.1.0-universal.dmg.sha256
    │   ├── Aurelix-0.1.0-universal.zip
    │   └── Aurelix-0.1.0-universal.zip.sha256
    └── v0.1.1/
        └── ...
```

- **Public URLs**:
  - Sparkle 2 feed (`Info.plist` `SUFeedURL`): `https://releases.aurelixes.com/macos/appcast.xml`
  - Latest download manifest (`.dmg` + `.zip` with `sha256` & `size`): `https://releases.aurelixes.com/macos/latest.json`
  - Versioned installers & archives: `https://releases.aurelixes.com/macos/v<version>/<filename>`
- **Retention**: `Scripts/publish-release-r2.mjs --keep 10` lists all `macos/v*/` folders, sorts by SemVer descending, keeps the **latest 10 versions**, and deletes all objects belonging to older versions (`macos/appcast.xml` and `macos/latest.json` are never pruned).
- **GitHub Release**: Published in parallel with tag `v<version>` pointing to the `release` branch commit.

---

## 5. Standard Release Procedure (SOP)

### Step 1: Pre-release Checks on `main`
```bash
swift test --package-path Packages/AurelixCore
node Scripts/publish-release-r2.mjs --self-test
./Scripts/sync-contracts.sh --check
```
*(Note: If `sync-contracts.sh --check` reports drift **only** in `Contracts/manifest.json` and `Contracts/README.md` with no diff in `schemas.json` / `client-schemas.json`, it simply means the local sibling `aurelix` repo's `HEAD` advanced and does not block a macOS release.)*

### Step 2: Bump Version in `version.json`
Increment `"version"` and `"build"` in `version.json` on `main` (e.g., `0.1.0` / `1` → `0.1.1` / `2`), commit, and push to `origin/main`:
```bash
git add version.json
git commit -m "chore: bump version to 0.1.1 (build 2)"
git push origin main
```

### Step 3: Promote `main` to `release`
Follow the **Release Branch Policy** (`.agents/skills/git-operations/SKILL.md`): `main` is the single source of truth; never commit directly to `release` or force-push without explicit authorization.
```bash
git push origin main:release
```
*(If the promotion fails due to branch divergence, stop and report the issue — do not automatically merge, rebase, or overwrite `release`.)*

### Step 4: Monitor CI & Verify Live Endpoints
1. Watch **GitHub Actions → Release macOS (Universal)** until `check-version`, `verify`, `build`, and `publish` all turn green.
2. Verify the live Sparkle appcast feed and latest download manifest:
   ```bash
   curl -fsSL https://releases.aurelixes.com/macos/appcast.xml
   curl -fsSL https://releases.aurelixes.com/macos/latest.json
   ```
   Confirm `appcast.xml` has `<sparkle:shortVersionString>`, `<sparkle:version>`, `url`, `length`, `sha256`, and `sparkle:edSignature`, and `latest.json` lists both `dmg` and `zip` with `url`, `size`, and `sha256`.
3. Spot-check downloading `Aurelix-<version>-universal.dmg` from R2, verify Gatekeeper acceptance (`spctl --assess --type open --context context:primary-signature --verbose=2`), and confirm an older installed build detects the update via **Menu Bar → Check for Updates…**.

---

## 6. Rollback Procedure

Because R2 retains the previous 9 versions under `macos/v<prev>/`:
1. **Immediate Sparkle Rollback**: Re-run `Scripts/publish-release-r2.mjs` with the previous version's artifacts (downloaded from its GitHub Release `v<prev>`) and `--version v<prev> --build <prev_build>`, which overwrites `macos/appcast.xml` (`Cache-Control: no-cache`). Clients will immediately stop being offered the broken version.
2. **Forward Fix (Preferred)**: Fix the regression on `main`, bump `version.json` (`X.Y.(Z+1)` and `build + 1`), push `main`, and promote to `release` via `git push origin main:release` to publish a clean replacement release.

---

## 7. Local First-Launch Reset for QA

Before testing an installer or dev build from a clean slate:
```bash
./Scripts/reset-first-launch.sh                # Resets user prefs, Keychain tokens, profiles & geodata
./Scripts/reset-first-launch.sh --with-helper  # Also stops root helper Mihomo & clears /var/run sockets
```
