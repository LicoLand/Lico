# Entity Configuration Layout

[Documentation](README.md)

This document maps configuration responsibilities to their canonical repository
owners. It does not record deployment values, workstation paths, credentials,
private addresses, or runtime data. The `crates/` paths
below live in the LicoUp-CLI repository, which owns the Rust workspace.

| Entity | Canonical authority | Projection or consumer |
| --- | --- | --- |
| Product version | `tools/client-version.json` and synchronized package manifests | `package.json`, Cargo and Flutter package metadata |
| Release targets | `tools/client-release-targets.json` | packaging and release verification tools |
| Platform capability status | `tools/client-support-matrix.json` | platform status documentation and release checks |
| Desktop package composition | `apps/desktop/packaging.modules.json` | platform packagers and architecture checks |
| Agent conversation drivers | `crates/licoup/resources/agent-conversation-drivers.json` (LicoUp-CLI) | generated compatibility adapter table and desktop projections |
| Agent readiness | `crates/licoup/resources/agent-conversation-readiness.json` (LicoUp-CLI) and its reducer | composer availability and verification summaries |
| Subagent MCP tool contract | `schemas/subagent_mcp/subagent_mcp.schema.json` (LicoUp-CLI) | the local MCP entrypoint and its optional service |
| Public client DTOs | JSON Schemas under `packages/contracts/client/` | generated or validated Rust, Flutter, fixture, and protocol consumers |
| Native client protocol DTOs | `schemas/client_bridge/` and the LicoUp-CLI method registry | Dart types and the desktop JSON-RPC client |
| [Devices peer-transfer preview](protocols/licoarc-station-adapter.md) | native `devices` domain and `licoarc-client` | endpoint-protected transfers over the candidate `licoarc.mailbox.v1` subprotocol; Lico Arc owns the wire protocol |
| Appearance presets | `apps/desktop/assets/appearance-presets/` and the Flutter appearance contract | desktop theme projections |
| Local persisted state roots | `crates/licoup-foundation/src/platform/paths.rs` and `crates/licoup/src/platform/client_state/` (both LicoUp-CLI) | platform-specific resolved locations at runtime |

## Generated projections

`tools/agent-conversation-readiness.json` is generated from the native driver
and readiness catalogs owned by the LicoUp-CLI repository. Do not edit it by
hand.

## Runtime values

Runtime configuration belongs to the client-owned platform state selected by
the path and state implementations above. Documentation and examples use
placeholders only. No real endpoint, identity, secret, local path, history,
diagnostic record, or user data belongs in Git or a release artifact.
