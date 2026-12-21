# AGENTS.md — Aurelix for macOS

This file defines the engineering rules, architectural boundaries, and workflows for AI agents and developers working in `aurelix-apple`.

## 0. Mandatory Execution Gate (No Unapproved Code Changes)

- **Never create, edit, or delete files or start implementing code without explicit user authorization.**
- When the user asks a question, reports a symptom/screenshot, discusses design/UI/architecture, or explores an option:
  1. Investigate read-only as needed, explain the root cause / options clearly, and propose a concrete plan.
  2. **Stop and wait** for the user's explicit go-ahead (e.g., "改", "确认", "实现", "开始") before modifying any file or writing code.

## 1. Project Identity & Hard Constraints

- **Product**: **Aurelix for macOS** — native macOS proxy client powered by the official unmodified **Mihomo** kernel.
- **Bundle ID**: `link.aurelixes.macos` (Privileged Helper: `link.aurelixes.macos.helper`).
- **Distribution**: Non-sandboxed independent distribution (`com.apple.security.app-sandbox = false`, Hardened Runtime enabled; Developer ID signing + notarization + DMG + Sparkle; **not** Mac App Store).
- **Platform Target**: **macOS 13.0+ (Ventura and later)**, Universal Binary (`arm64` + `x86_64`).
- **Tech Stack**: Pure native **Swift + SwiftUI + Swift Concurrency (`async/await`)**.
  - **Forbidden**: Electron, Tauri, WebView, or JS-based UI shells.
- **Kernel**: Official unmodified **Mihomo `v1.19.35`** (`https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.35`), bundled as a Universal Binary inside `Contents/Helpers/mihomo`.
- **v1 Scope Boundaries (Do NOT build in v1)**:
  - No JS/YAML chained override engine (Merge/Script)
  - No CSS theme injection
  - No WebDAV sync
  - No multi-kernel version switcher
  - No complex rule editor

## 2. Core Technical Rules

1. **macOS 13.0 Compatibility**:
   - Use `ObservableObject` + `@Published` + `@MainActor` for SwiftUI state (do **not** use macOS 14+ `@Observable` unless guarded or target is raised).
   - Keep high-frequency streams (`WS /traffic`, `WS /connections`, `WS /logs`) in isolated stores so 1Hz traffic ticks do not invalidate the entire main window.
2. **Mihomo Control Plane (`MihomoCore`)**:
   - Communicate over **Unix Domain Socket** (`external-controller-unix`) via `Network.framework` (`NWConnection` + `NWProtocolWebSocket`), avoiding local TCP port conflicts.
   - Keep UDS paths well under macOS's 104-byte `sockaddr_un.sun_path` limit (e.g. `/tmp/aurelix-mihomo-<uid>.sock`, Helper `/var/run/aurelix-mihomo.sock`).
3. **System Proxy Safety (`SystemProxyCore`)**:
   - **Never leave the user offline.** Always atomically persist `proxy_snapshot.json` *before* mutating network service proxy settings.
   - Restore on disable, normal quit (`applicationWillTerminate`), `SIGTERM`/`SIGINT`, and stale-snapshot recovery on next launch after a crash or `SIGKILL`.
   - Default Bypass list must always include local/LAN ranges and `aurelixes.link`.
4. **Privileged TUN Mode (`Helper/`, M4)**:
   - Use `SMAppService.daemon` (macOS 13+) for one-time user authorization.
   - Validate peer code signature (`SecCodeCheckValidity`) on every Helper IPC connection.
   - App must remain fully usable in System Proxy mode when the Helper is not installed.
5. **Authentication & Security (`AurelixService`, M2)**:
   - Store credentials in macOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
   - OAuth / third-party login must use `ASWebAuthenticationSession` (`aurelix://auth/callback`) with **PKCE (S256)** + random `state` + short-lived single-use `code`.
   - HWID is `SHA-256(IOPlatformUUID + appSalt)` — treat it as a stable device identifier for device-slot binding, not a standalone authentication secret.
6. **Centralized i18n & Zero Hardcoded User-Facing Copy**:
   - **Never** hardcode user-facing Chinese or English error messages, status notices, or UI copy inside business logic (`AppState`, `AurelixService`, `MihomoCore`, `SystemProxyCore`, `PrivilegedHelperClient`) or individual SwiftUI views.
   - Business logic must emit **typed notice/error enums** (`AppNotice`, `AurelixServiceError`, `AurelixError`, `HelperServiceInstallError`).
   - All user-visible text (error banners, auto-disconnect reasons, dialogs, labels, localized event notices) must be resolved centrally through `App/UI/i18n/` (`I18nStore` / `I18nCatalog`) according to the active app language (`zh-Hans` / `en`).

## 3. Visual Design System — Vantage (Aligned with Aurelix Web)

All macOS UI views under `App/UI/` must align with the Aurelix main site's **Vantage** design system (canonical web reference: `/Users/danielssun/Projects/aurelix/apps/web/src/styles/portal/tokens.css`), adapted cleanly for native macOS SwiftUI:

- **Brand Posture**: Restrained, high-contrast, dark-first modern minimal (`Vantage`, chromatic-lime accent on obsidian surfaces), while remaining legible and adaptive in Light Mode.
- **Core Dark Palette (Primary / Default Vantage Surface)**:
  - Canvas / Window Backdrop: `#000000` (`paper`) / `#050506` (`ac-canvas`)
  - Elevated Surfaces: `#0A0A0A` (`paper-2`) / `#141518` (`ac-surface-2`) / `#161616` (`paper-3`)
  - Hairline Borders: `1px` crisp strokes `#262626` (`rule`), strong border `#32353E` / `#3A3A3A`
  - Typography Ink: Primary `#EDEDED`, Secondary `#BDBDBD`, Muted `#9B9B9B`
  - Brand Accent: Chromatic Lime `#C2EF74` (hover `#D1F59A`, active telemetry glow `#D0F39B`), with deep forest ink `#1C3012` on accent-filled controls
- **Semantic Status Colors**:
  - Success / Connected / Low Latency: `#2BD99C` on `#001C12` tint
  - Warning / Medium Latency / Approval Needed: `#EFC35B` on `#2B2005` tint
  - Danger / Error / Disconnect / High Latency: `#FF858D` on `#2D0C10` tint
  - Info / Download Telemetry: `#64B5FF` on `#001B33` tint
- **Geometry, Controls & Typography**:
  - Primary CTA buttons use pill geometry (`Capsule`, height `34–36pt`) with `#C2EF74` fill + `#1C3012` semibold text; secondary buttons use `#161616` surface + `#3A3A3A` hairline border + `#EDEDED` text.
  - Panels use `10–14pt` corner radius with subtle `1px` hairline borders (avoid heavy drop shadows or glossy gradients).
  - Headings stay restrained (`.light` / `.regular` / `.medium` weights, never oversized heavy marketing banners inside utility views); all telemetry, latency, rates, byte counts, ports, and timestamps use `.monospacedDigit()` or monospaced font.
  - Keep `MenuBarExtra` strictly native macOS menu styling while reflecting live status cleanly.
  - Centralize all palette & component tokens in `App/UI/Theme/AurelixTheme.swift` — do not scatter hardcoded raw hex colors across individual views.

## 4. Contract Single Source of Truth (SSOT)

- **Canonical Source**: `/Users/danielssun/Projects/aurelix/packages/contracts` (`@aurelix/contracts`, Zod v4).
- **Generated Output**: `Contracts/` (`manifest.json`, `client-schemas.json`, `schemas.json`, `README.md`).
- **Rules**:
  - **Never** manually edit files under `Contracts/`.
  - Whenever Control contracts change, re-sync via:
    ```bash
    ./Scripts/sync-contracts.sh
    ```
  - Verify zero drift before committing or in CI via:
    ```bash
    ./Scripts/sync-contracts.sh --check
    ```
  - Keep `AurelixAPIProtocol` decoupled from raw wire DTOs so `LocalDevAurelixAPI` (Mock / manual Mihomo subscription URL mode) works identically during M1–M3 without depending on live Control endpoints.

## 5. Repository Layout & Documentation Map

- `Scripts/sync-contracts.sh` / `Scripts/sync-contracts.mjs` — Syncs JSON Schema SSOT from `@aurelix/contracts`.
- `Contracts/` — Generated SSOT contract schemas & manifest.
- `Packages/AurelixCore/` — Local SwiftPM package containing `AurelixShared`, `MihomoCore`, `SystemProxyCore`, `AurelixService`, `PrivilegedHelperClient`, `AppState`.
- `App/` — macOS SwiftUI host app (`MenuBarExtra` + `NavigationSplitView`).
- `Helper/` — `[M4]` `SMAppService.daemon` root helper for TUN mode.
- `docs/` — Project specifications by namespace:
  - `docs/architecture/overview.md` — Module boundaries, state stores, process lifecycle, UDS transport, proxy recovery.
  - `docs/contracts/sync-and-mapping.md` — SSOT contract sync workflow & Swift mapping conventions.
  - `docs/security/auth-and-hwid.md` — Login flows, PKCE, Keychain, Refresh Token Rotation, HWID threat model.
  - `docs/milestones/roadmap.md` — M1–M4 milestones and acceptance checklists.
  - `docs/requirements/control-client-api-prompt.md` — Ready-to-use specification & prompt for Control backend implementation.

## 6. Release & Distribution Standard

- **Release Branch & Trigger Gate**:
  - Production releases run exclusively from the `release` branch via `.github/workflows/release.yml` (plus manual `workflow_dispatch` fallback).
  - A push to `release` triggers build & publish **only when `version.json`'s `version` field changes** compared to the previous commit (or on initial `release` branch creation). Non-version edits are automatically skipped by the `check-version` job.
  - `version.json` (`version` + numeric `build`) is the single version source of truth; CI automatically syncs it into `Aurelix.xcodeproj/project.pbxproj` (`MARKETING_VERSION` & `CURRENT_PROJECT_VERSION`) before building.
- **Universal macOS Build, Signing & Sparkle 2**:
  - Builds a Universal Binary (`arm64` + `x86_64`) `Aurelix.app` embedding `Contents/Helpers/aurelix-core` (official unmodified Mihomo `v1.19.35`), `link.aurelixes.macos.helper` (`SMAppService.daemon`), and bundled `GeoSite.dat` / `GeoIP.dat`, packaged via `Scripts/package-dmg.sh` into both `Aurelix-<version>-universal.dmg` (manual installer) and `Aurelix-<version>-universal.zip` (Sparkle 2 updater archive).
  - Developer ID certificate, Apple notarization credentials, and Sparkle EdDSA private key (`SPARKLE_PRIVATE_ED_KEY`) are injected strictly via GitHub Repository Secrets — **never** committed to Git. When signing secrets are not yet configured, CI falls back to `--ad-hoc` signing with explicit warnings.
- **Cloudflare R2 Primary Hosting & Retention**:
  - Installers, Sparkle archives, and `.sha256` checksums are uploaded to Cloudflare R2 under `macos/v<version>/<filename>` (`Cache-Control: public, max-age=31536000, immutable`) and exposed via `https://releases.aurelixes.com/macos/v<version>/<filename>`.
  - `macos/appcast.xml` (`Cache-Control: no-cache, no-store, must-revalidate`) is generated and uploaded atomically with all enclosure URLs pointing directly to R2 and signed with `sparkle:edSignature` (matching `Info.plist` `SUFeedURL` & `SUPublicEDKey`).
  - R2 automatically retains only the **latest 10 SemVer versions** under `macos/v*/` and prunes older version directories via `Scripts/publish-release-r2.mjs --keep 10`.
  - GitHub Release `v<version>` is published in parallel on the `release` commit for release history and notes.
- **Full Runbook**: Always follow `docs/release-runbook.md` for version bumps, secret rotation, verification, and rollback.

## 7. Verification Before Finishing Any Task

- Run `swift test --package-path Packages/AurelixCore` when Swift core code exists/changes.
- Run `node Scripts/publish-release-r2.mjs --self-test` if release publishing scripts were touched.
- Run `./Scripts/sync-contracts.sh --check` if contract files or sync scripts were touched.
- Do not introduce undocumented workarounds or skip error handling on proxy restoration paths.
