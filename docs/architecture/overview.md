# Architecture Overview

## 1. Hybrid Project Structure

Aurelix for macOS uses a **Standard Xcode Project + Local SwiftPM Package** layout:

- **`Packages/AurelixCore`** (SwiftPM, `platforms: [.macOS(.v13)]`):
  - `AurelixShared`: Shared value types, `AppPaths`, error definitions, IPC message structs.
  - `MihomoCore`: `MihomoProcessManager` (actor) + `MihomoClient` (actor over Unix Domain Socket).
  - `SystemProxyCore`: `SystemProxyManager` (actor) + active service discovery + atomic snapshot & crash recovery.
  - `AurelixService`: `AurelixAPIProtocol`, `LocalDevAurelixAPI`, `LiveAurelixAPI`, `KeychainStore`, `HWIDProvider`, `ProfileManager`.
  - `PrivilegedHelperClient`: `[M4]` `SMAppService.daemon` lifecycle & IPC client.
  - `AppState`: `@MainActor ObservableObject` stores consumed by SwiftUI.
- **`Aurelix.xcodeproj`**:
  - `Aurelix` app target (`link.aurelixes.macos`, non-sandboxed, Hardened Runtime, `aurelix://` URL Scheme, bundles Universal `mihomo` in `Contents/Helpers/mihomo`).
  - `AurelixHelper` target (`[M4]`, `link.aurelixes.macos.helper`, embedded launchd plist in `Contents/Library/LaunchDaemons/`).

## 2. State Management (macOS 13.0+)

Because the deployment target is **macOS 13.0+**, UI state uses `@MainActor` + `ObservableObject` (`@Published`), split by update frequency:

| Store | Responsibility | Update Cadence |
| :--- | :--- | :--- |
| `CoreStore` | Kernel lifecycle state, routing mode (`rule`/`global`/`direct`), System Proxy & TUN toggles | Low (user action / lifecycle) |
| `ProxyStore` | Proxy groups, nodes, current selection, delay test results | Low / on-demand |
| `TrafficStore` | `WS /traffic` up/down speeds & session totals (subscribed by `MenuBarExtra`) | High (1 Hz) |
| `ConnectionStore` | `WS /connections` active sessions & close actions | High (active only when page visible) |
| `LogStore` | `WS /logs` ring buffer (e.g. max 2000 entries) | High (buffered) |
| `AccountStore` | Auth status, user profile, plans, `SubscriptionUserInfo`, HWID, dev mode | Low |

## 3. Mihomo Lifecycle & UDS Control Plane

### Lifecycle State Machine
```text
stopped ──▶ starting ──▶ running(mode: .user | .privileged) ──▶ stopping ──▶ stopped
                │                 │  ▲
                ▼                 ▼  │
             failed ◀───────── reloading (PUT /configs?force=true)
```

- **Kernel Binary**: Official unmodified Mihomo `v1.19.35` (`darwin-arm64` + `darwin-amd64` merged via `lipo`).
- **Working Directory**: `~/Library/Application Support/Aurelix/` (`profiles/`, `config.runtime.yaml`, `mihomo.pid`, `proxy_snapshot.json`).
- **Socket Path** (kept well below macOS's 104-byte `sun_path` limit):
  - User mode: `/tmp/aurelix-mihomo-<uid>.sock` (`0600`)
  - Privileged TUN mode (M4): `/var/run/aurelix-mihomo.sock`
- **Transport**: `URLSession` does not support Unix Domain Sockets. `MihomoClient` uses Apple's `Network.framework` (`NWConnection` to `.unix(path:)`) with lightweight HTTP/1.1 framing and `NWProtocolWebSocket` exposed as `AsyncThrowingStream`.
- **Supported Endpoints**:
  - REST: `GET /version`, `GET /configs`, `PUT /configs?force=true`, `PATCH /configs`, `GET /proxies`, `PUT /proxies/:group`, `GET /proxies/:name/delay`, `GET /group/:name/delay`, `DELETE /connections`
  - WebSocket: `WS /traffic`, `WS /connections`, `WS /logs`

## 4. System Proxy & 4-Layer Crash Recovery

1. **Active Service Discovery**: Uses `SystemConfiguration` (`SCDynamicStore` `State:/Network/Global/IPv4` `PrimaryService` and `SCNetworkServiceCopyAll`) to target active network services.
2. **Pre-Mutation Atomic Snapshot**: Before enabling proxy (`127.0.0.1:<mixed-port>` + Bypass including LAN, `localhost`, `aurelixes.link`), reads original HTTP/HTTPS/SOCKS/Bypass settings and atomically writes `proxy_snapshot.json`.
3. **4 Restoration Paths**:
   - **Normal disable / App quit**: Synchronous restore in `applicationWillTerminate`, then remove snapshot.
   - **Signal exit (`SIGTERM`, `SIGINT`)**: `DispatchSource.makeSignalSource` restores proxy and terminates `mihomo` before exit.
   - **Crash / `SIGKILL` / power loss**: On next launch, if `proxy_snapshot.json` exists, checks whether system proxy still points to Aurelix's loopback port and restores original settings automatically.
   - **Network interface switch**: Observes `SCDynamicStore` primary service changes while proxy is active, snapshots the newly active service, and applies proxy; disabling restores all snapshotted services.
