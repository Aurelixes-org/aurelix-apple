# Aurelix for macOS

Native macOS (13.0+, Apple Silicon & Intel) proxy client built with **Swift + SwiftUI** and powered by the official unmodified **Mihomo (`v1.19.35`)** kernel.

- **Bundle ID**: `link.aurelixes.macos`
- **Distribution**: Non-sandboxed independent distribution (Developer ID + Notarization + DMG + Sparkle)

## Documentation

- [AGENTS.md](AGENTS.md) — Engineering rules, constraints, and agent workflow
- [docs/architecture/overview.md](docs/architecture/overview.md) — Architecture, module boundaries, UDS control plane, and proxy safety
- [docs/contracts/sync-and-mapping.md](docs/contracts/sync-and-mapping.md) — Control contracts SSOT sync & Swift mapping
- [docs/security/auth-and-hwid.md](docs/security/auth-and-hwid.md) — Authentication, PKCE, Keychain, and HWID model
- [docs/milestones/roadmap.md](docs/milestones/roadmap.md) — M1–M4 milestones and acceptance checklists
- [docs/requirements/control-client-api-prompt.md](docs/requirements/control-client-api-prompt.md) — Control backend API & contract prompt for macOS client integration

## Syncing Control Contracts (SSOT)

Contracts are synced from `/Users/danielssun/Projects/aurelix/packages/contracts` (`@aurelix/contracts`):

```bash
# Regenerate Contracts/ from Control contracts
./Scripts/sync-contracts.sh

# Check for contract drift without modifying files
./Scripts/sync-contracts.sh --check
```
