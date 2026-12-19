# Milestones & Implementation Roadmap

## M1 — Kernel & System Proxy Closed Loop
**Goal**: Build the non-sandboxed `link.aurelixes.macos` project, bundle official Mihomo `v1.19.35`, control it over Unix Domain Socket, toggle macOS System Proxy with crash-safe restoration, and browse the internet through an imported Mihomo YAML.

- [x] Initialize local SwiftPM package `Packages/AurelixCore` (`AurelixShared`, `MihomoCore`, `SystemProxyCore`, `AppState`) targeting `macOS 13.0+`.
- [x] Create non-sandboxed `Aurelix.xcodeproj` (`link.aurelixes.macos`, `aurelix://` URL Scheme, Hardened Runtime).
- [x] Add `Scripts/fetch-mihomo.sh` to fetch & SHA256-verify official Mihomo `v1.19.35` (`darwin-arm64` + `darwin-amd64`) and build Universal Binary into `Contents/Helpers/mihomo`.
- [x] Implement `MihomoCore`: UDS HTTP/1.1 + WebSocket `MihomoClient` (all required REST & WS endpoints) and `MihomoProcessManager` (orphan cleanup, `/version` readiness probe, graceful stop, crash restart).
- [x] Implement `SystemProxyCore`: active service detection, HTTP/HTTPS/SOCKS + Bypass (`aurelixes.link`, LAN, `localhost`), atomic `proxy_snapshot.json`, normal/signal/crash restoration.
- [x] Implement minimal YAML validation + runtime config injection (`external-controller-unix`, `mixed-port`) and minimal M1 debug UI + `MenuBarExtra` skeleton.
- [ ] Verify with real-world subscription YAML traffic + `kill -9` proxy restoration on device (`swift test` & `xcodebuild` already passing).

## M2 — Aurelix Business Layer & Local Dev Mode
**Goal**: Complete account, device, and subscription management with both live contract mapping and offline/manual-URL dev mode.

- [x] Implement `KeychainStore` (`ThisDeviceOnly`) and `HWIDProvider` (`IOPlatformUUID` + salt SHA-256 + device metadata).
- [x] Implement `AuthSessionManager` (native password/Apple/PKCE `ASWebAuthenticationSession` skeleton).
- [x] Implement `AurelixAPIProtocol`, `LocalDevAurelixAPI` (Mock + manual subscription URL), and `LiveAurelixAPI` aligned with `Contracts/client-schemas.json`.
- [x] Implement `ProfileManager`: download YAML to `~/Library/Application Support/Aurelix/profiles/`, parse HTTP `subscription-userinfo` header, validate YAML, and hot-reload via `PUT /configs?force=true`.

## M3 — Full Native macOS UI
**Goal**: Deliver polished native SwiftUI experience across Light & Dark modes.

- [x] Complete `MenuBarExtra`: live up/down speed, System Proxy / TUN toggles, routing mode switcher, plan & favorite node switcher, open window / quit.
- [x] Complete `NavigationSplitView` main window with 5 pages:
  1. **Overview** (account, plan, traffic quota progress, one-click toggle)
  2. **Proxies** (group list, selection, single/group latency tests)
  3. **Connections & Traffic** (real-time throughput, active connections search & close)
  4. **Logs** (real-time streaming logs with level filter & search)
  5. **Settings** (Launch at Login via `SMAppService.mainApp`, TUN Helper status, updates, HWID, logout)

## M4 — Privileged TUN & Release Engineering
**Goal**: Passwordless TUN mode and signed, notarized public distribution.

- [x] Implement `Helper/` (`SMAppService.daemon`, `link.aurelixes.macos.helper`) with code-signing peer verification to host Mihomo with root privileges for `utun` & routing.
- [x] Integrate Sparkle 2 auto-update framework.
- [x] Add `Scripts/package-dmg.sh` for Developer ID signing, `notarytool` notarization, stapling, and DMG packaging.
