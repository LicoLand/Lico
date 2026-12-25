# Entity Configuration Layout

[Documentation](README.md)

This document maps configuration responsibilities to their canonical repository
owners. It does not record deployment values, workstation paths, credentials,
private addresses, or runtime data. The `crates/` paths
below live in the Lico-CLI repository, which owns the Rust workspace.

| Entity | Canonical authority | Projection or consumer |
| --- | --- | --- |
| Product version | `tools/client-version.json` and synchronized package manifests | `package.json`, Cargo and Flutter package metadata |
| Release targets | `tools/client-release-targets.json` | packaging and release verification tools |
| Platform capability status | `tools/client-support-matrix.json` | platform status documentation and release checks |
| Desktop package composition | `apps/desktop/packaging.modules.json` | platform packagers and architecture checks |
| Agent conversation drivers | `crates/lico/resources/agent-conversation-drivers.json` (Lico-CLI) | generated compatibility adapter table and desktop projections |
| Agent readiness | `crates/lico/resources/agent-conversation-readiness.json` (Lico-CLI) and its reducer | composer availability and verification summaries |
| Subagent MCP tool contract | `schemas/subagent_mcp/subagent_mcp.schema.json` (Lico-CLI) | the local MCP entrypoint and its optional service |
| Public client DTOs | JSON Schemas under `packages/contracts/client/` | generated or validated Rust, Flutter, fixture, and protocol consumers |
| Native client protocol DTOs | `schemas/client_bridge/` and the Lico-CLI method registry | Dart types and the desktop JSON-RPC client |
| [Devices peer-transfer preview](protocols/licoarc-station-adapter.md) | native `devices` domain and `cordinary-client` | endpoint-protected transfers over the candidate `cordinary.mailbox.v1` subprotocol; Cordinary owns the wire protocol |
| Appearance presets | `apps/desktop/assets/appearance-presets/` and the Flutter appearance contract | desktop theme projections |
| Local persisted state roots | `crates/lico-foundation/src/platform/paths.rs` and `crates/lico/src/platform/client_state/` (both Lico-CLI) | platform-specific resolved locations at runtime |

## Generated projections

`tools/agent-conversation-readiness.json` is generated from the native driver
and readiness catalogs owned by the Lico-CLI repository. Do not edit it by
hand.

## Runtime values

Runtime configuration belongs to the client-owned platform state selected by
the path and state implementations above. Documentation and examples use
placeholders only. No real endpoint, identity, secret, local path, history,
diagnostic record, or user data belongs in Git or a release artifact.
