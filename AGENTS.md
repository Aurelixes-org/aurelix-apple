# AGENTS.md — Aurelix for macOS

Engineering rules, architectural boundaries, and verification gates for `aurelix-apple`.

## 0. Mandatory Execution Gate (No Unapproved Code Changes)

- **Never create, edit, or delete files or start implementing code without explicit user authorization.**
- When the user asks a question, reports a symptom/screenshot, discusses design/UI/architecture, or explores an option:
  1. Investigate read-only as needed, explain the root cause / options clearly, and propose a concrete plan.
  2. **Stop and wait** for the user's explicit go-ahead (e.g., "改", "确认", "实现", "开始") before modifying any file or writing code.

## 1. Project Identity & Hard Constraints

- **Product**: **Aurelix for macOS** — native macOS proxy client powered by the official unmodified **Mihomo `v1.19.35`** kernel, bundled as a Universal Binary at `Contents/Helpers/aurelix-core`.
- **Bundle ID**: `link.aurelixes.macos` (Privileged Helper: `link.aurelixes.macos.helper`).
- **Distribution**: Non-sandboxed independent distribution (`com.apple.security.app-sandbox = false`, Hardened Runtime, Developer ID signing + notarization + DMG + Sparkle 2; **not** Mac App Store).
- **Platform & Stack**: **macOS 13.0+**, Universal Binary (`arm64` + `x86_64`), pure native **Swift + SwiftUI + Swift Concurrency (`async/await`)**. No Electron, Tauri, WebView, or JS-based UI shells.
- **v1 Scope Boundaries (Do NOT build in v1)**: No JS/YAML chained override engine (Merge/Script), CSS theme injection, WebDAV sync, multi-kernel version switcher, or complex rule editor.

## 2. Core Technical Rules

1. **macOS 13.0 Compatibility**: Use `ObservableObject` + `@Published` + `@MainActor` (no unguarded macOS 14+ `@Observable`). Keep high-frequency streams (`WS /traffic`, `WS /connections`, `WS /logs`) in isolated stores so 1Hz updates do not re-render the main window.
2. **Mihomo Control Plane (`MihomoCore`)**: Communicate over **Unix Domain Socket** (`external-controller-unix`) via `Network.framework` (`NWConnection` + `NWProtocolWebSocket`), keeping UDS paths well under macOS's 104-byte `sun_path` limit (`/tmp/aurelix-mihomo-<uid>.sock`, Helper `/var/run/aurelix-mihomo.sock`).
3. **System Proxy Safety (`SystemProxyCore` + `Watchdog`)**: **Never leave the user offline.** Atomically persist `proxy_snapshot.json` *before* mutating network proxy/DNS settings; always restore on disable, quit, `SIGTERM`/`SIGINT`, helper exit, and crash recovery. Default Bypass list must always include local/LAN ranges and `aurelixes.link`.
4. **Privileged TUN Mode (`Helper/`)**: Use `SMAppService.daemon` (macOS 13+); validate peer code signature (`SecCodeCheckValidity`) on every Helper IPC connection; app must remain fully usable in System Proxy mode without the Helper.
5. **Auth & Security (`AurelixService`)**: Store credentials in Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`); OAuth uses `ASWebAuthenticationSession` (`aurelix://auth/callback`) with **PKCE (S256)** + random `state` + single-use `code`; HWID (`SHA-256(IOPlatformUUID + appSalt)`) is a device-slot identifier, not a standalone auth secret.
6. **Centralized i18n**: **Never** hardcode user-facing Chinese/English copy or error messages in business logic or views. Emit typed enums (`AppNotice`, `AurelixServiceError`, `AurelixError`, `HelperServiceInstallError`) and resolve all copy via `App/UI/i18n/` (`I18nStore` / `I18nCatalog`, `zh-Hans` / `en`).

## 3. UI & Design System (Vantage)

- Align `App/UI/` with Aurelix's dark-first **Vantage** design system (Light Mode adaptive), centralized in `App/UI/Theme/AurelixTheme.swift` — **never** scatter raw hex colors across views.
- Use restrained typography, `1px` hairline borders, pill primary CTAs, `.monospacedDigit()` / monospaced fonts for all telemetry/latency/ports/timestamps, and strictly native macOS styling for `MenuBarExtra`.
- For new visual work or token reference, consult `App/UI/Theme/AurelixTheme.swift`, `/Users/danielssun/Projects/aurelix/apps/web/src/styles/portal/tokens.css`, or the `hallmark` skill's Vantage theme.

## 4. Contract SSOT & Release Guardrails

- **Contracts**: Canonical source is `/Users/danielssun/Projects/aurelix/packages/contracts` (`@aurelix/contracts`). **Never** hand-edit `Contracts/`; sync with `./Scripts/sync-contracts.sh` and check with `./Scripts/sync-contracts.sh --check`. Keep `AurelixAPIProtocol` decoupled from raw wire DTOs so `LocalDevAurelixAPI` stays functional.
- **Git & GitHub**: Follow the `git-operations` skill (`.agents/skills/git-operations/SKILL.md`) for branch policy (`main` as SSOT, promote via `git push origin main:release`, no direct commits or unapproved force-pushes to `release`) and GitHub operations.
- **Releases**: `version.json` (`version` + `build`) is the version SSOT; production releases trigger exclusively on `release` branch when `version.json.version` changes. **Never** commit Apple `.p12`, notarization credentials, `SPARKLE_PRIVATE_ED_KEY`, or R2 credentials. Follow the `release-macos` skill (`.agents/skills/release-macos/SKILL.md`) and `docs/release-runbook.md`.

## 5. Configuration SSOT, Constant Reuse & File Organization

1. **External Endpoints & Configuration SSOT (Zero Scattered Hardcoding)**:
   - Manage all external domains, API Base URL, OAuth authorize/callback endpoints, Portal/register/pricing URLs, Sparkle update feed (`SUFeedURL`), VPN self-domain bypass/DNS filter whitelists, and release default origins from the single configuration source: `Config/Endpoints.xcconfig` (injected into `App/Support/Info.plist` via `$(AURELIX_*)`) and `Packages/AurelixCore/Sources/AurelixShared/AppEndpoints.swift`.
   - **Never** scatter raw production domains or URLs across Swift business logic, SwiftUI views, `Info.plist`, Xcode target overrides, or release scripts. When adding or changing an external endpoint, update the single source only and ensure all consumers (client code, `Info.plist`, CI/release scripts) stay in sync.
   - Derive proxy bypass domains, Mihomo `fake-ip-filter`, and `nameserver-policy` entries automatically from `AppEndpoints` rather than hand-maintaining duplicate lists.
2. **Type Ownership & Discoverable File Organization**:
   - Tightly cohesive small models may share a file, but **never** place unrelated domain types (e.g., app preference enums such as language or appearance modes) inside unrelated aggregate files (e.g., `CoreModels.swift` or proxy model files).
   - Give public types with distinct semantics a domain-appropriate file so developers can locate them directly by type/file name.
3. **Shared Base Instances, Protocol Constants & Build Settings (No Copy-Paste Boilerplate)**:
   - Centralize shared stateless helpers/instances (e.g., `ContractJSONCoding`, `URLSessionHTTPTransport`) and recurring network, protocol, routing, and timing defaults in `Packages/AurelixCore/Sources/AurelixShared/AppDefaults.swift` (default port `7890`, upstream DNS/DoH, Fake-IP range, TUN DNS IP, `generate_204`, `X-Contract-Version`, `aurelix://auth/callback`, `PROXY`/`DIRECT`/`REJECT`, heartbeat/sync/HTTP/kernel timeouts) — **never** duplicate magic strings or ad-hoc instances across modules.
   - Centralize shared build configuration (`MACOSX_DEPLOYMENT_TARGET`, `SWIFT_VERSION`, endpoint build settings) in `Config/Endpoints.xcconfig`, project-level `Aurelix.xcodeproj` settings, and `Packages/AurelixCore/Package.swift` rather than copy-pasting across targets.
   - **Never** alter persisted compatibility identifiers (`link.aurelixes.macos`, `link.aurelixes.macos.helper`, Keychain service names, HWID salt, or existing `UserDefaults` keys).
4. **Preserve Existing Centralized Boundaries**:
   - Keep all user-facing copy in `App/UI/i18n/` (`I18nStore` / `I18nCatalog`); never hardcode Chinese/English strings in business logic or views.
   - Keep all visual tokens (colors, corner radii, hairline borders, typography) in `App/UI/Theme/AurelixTheme.swift`; never scatter raw hex values or ad-hoc styling constants in views.

## 6. Repository Layout

- `App/` — macOS SwiftUI app (`MenuBarExtra` + `NavigationSplitView`).
- `Config/` — Build-time `.xcconfig` SSOT (`Endpoints.xcconfig`) feeding `App/Support/Info.plist`.
- `Packages/AurelixCore/` — SwiftPM core (`AurelixShared`, `MihomoCore`, `SystemProxyCore`, `AurelixService`, `PrivilegedHelperClient`, `AppState`).
- `Helper/` — `SMAppService.daemon` privileged root helper for TUN mode.
- `Watchdog/` — Crash-safe proxy watchdog (`Contents/Helpers/aurelix-watchdog`).
- `Contracts/` & `Scripts/` — Generated contract schemas, contract sync, DMG packaging, and R2 release scripts.
- `docs/` — Specs (`architecture/overview.md`, `contracts/sync-and-mapping.md`, `security/auth-and-hwid.md`, `milestones/roadmap.md`, `release-runbook.md`).

## 7. Verification Before Finishing Any Task

- Run `swift test --package-path Packages/AurelixCore` when Swift core code changes.
- Run `node Scripts/publish-release-r2.mjs --self-test` when release publishing scripts change.
- Run `./Scripts/sync-contracts.sh --check` when contract files or sync scripts change.
- Never skip error handling on proxy restoration paths.
