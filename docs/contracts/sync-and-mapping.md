# Contracts SSOT Sync & Swift Mapping

## 1. Single Source of Truth (SSOT)

The canonical protocol contract source for Aurelix is the Control monorepo's `@aurelix/contracts` package (Zod v4):

- **Canonical Path**: `/Users/danielssun/Projects/aurelix/packages/contracts`
- **Sync Script**: `Scripts/sync-contracts.sh` (wraps `Scripts/sync-contracts.mjs`, zero npm dependencies required in `aurelix-apple`)
- **Generated Artifacts**: `Contracts/`
  - `Contracts/manifest.json` — Source package version, Git commit SHA, dirty flag, schema counts, and SHA-256 hashes.
  - `Contracts/client-schemas.json` — Curated JSON Schema (Draft 2020-12) subset consumed by **Aurelix for macOS**.
  - `Contracts/schemas.json` — Full JSON Schema catalog exported from `@aurelix/contracts`.
  - `Contracts/README.md` — Auto-generated sync summary.

## 2. Standard Workflow

Whenever `@aurelix/contracts` changes in the Control repository:

```bash
# 1. Re-generate Contracts/ from /Users/danielssun/Projects/aurelix/packages/contracts
./Scripts/sync-contracts.sh

# 2. Verify zero drift (suitable for pre-commit / CI)
./Scripts/sync-contracts.sh --check
```

Optional flags:
- `--source <path>` or `AURELIX_CONTRACTS_DIR=<path>`: Override the canonical contracts path (e.g. in CI).
- `--build` / `--no-build`: Force or skip running `npm run build` inside `@aurelix/contracts` (default `auto` rebuilds only if `src/` is newer than `dist/`).

## 3. Client Subset Selection

`Scripts/sync-contracts.mjs` automatically includes:
- Explicitly curated account/subscription/plan/usage schemas (`accountCredentialsSchema`, `subscriptionCredentialsSchema`, `membershipConnectionCodeSchema`, `membershipSchema`, `publicPlanSchema`, `usageSummarySchema`, `subscriptionClientSchema`, `subscriptionProtocolSchema`, etc.).
- Any future schema whose export name starts with `client*`, `desktop*`, `device*`, `auth*`, `oauth*`, or `hwid*`.

## 4. Swift Anti-Corruption Layer (`AurelixAPIProtocol`)

To keep client UI and core logic resilient against backend evolution:

1. **Wire DTOs** mirror `Contracts/client-schemas.json` strictly (with unknown-enum fallbacks like `case unknown(String)` so older clients never crash when Control adds new enum values).
2. **`AurelixAPIProtocol`** exposes clean Swift domain types (`AuthTokens`, `DeviceMetadata`, `UserProfile`, `SubscriptionPlan`, `SubscriptionUserInfo`, `SubscriptionPayload`).
3. **Dual Implementations**:
   - `LiveAurelixAPI`: Talks to Control endpoints using the synced contract schemas.
   - `LocalDevAurelixAPI`: M1–M3 development mode supporting Mock account data + real HTTP download of any standard Mihomo YAML subscription URL (including real `subscription-userinfo` header parsing).
4. **Version Headers**: All live Control requests include `X-Client-Version` and `X-Contract-Version`; `426 Upgrade Required` triggers an in-app update prompt.
