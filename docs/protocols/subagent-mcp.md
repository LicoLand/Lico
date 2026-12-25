# Lico Subagent MCP

Updated: 2026-11-14

| Reference | Document |
| --- | --- |
| Localization | [简体中文](subagent-mcp.zh-CN.md) |
| Native façade | [Native CLI](../architecture/NATIVE-CLI.md) |
| Provider execution and registration | [Agent adapters](../architecture/AGENT-ADAPTERS-ARCHITECTURE.md) |
| Public schema | `schemas/subagent_mcp/subagent_mcp.schema.json` (Lico-CLI) |

## Module boundary

`crates/lico-public-gateway` owns the optional public MCP service and stdio connector.
It is independently buildable using published Rust dependencies and the neutral
`lico-foundation` crate for shared data-root resolution and process access leases.
It has no native, Flutter, or domain-crate dependency. The service starts `lico serve --stdio` and sends JSON-RPC 2.0
`cli.execute` requests to the installed CLI. The outbound MCP client adapter remains a separate native capability.

MCP transport credentials retain their independent `private_state` owner. They
are not a facade over Foundation's generic private-file helpers. In particular,
Windows credential files require current-user ownership, an exact protected
current-user DACL, and reparse-point rejection. Sharing data-root coordination
does not replace or relax these credential guards.

The native `domain/subagents` application owns caller Membership checks,
provider execution admission, durable dispatch claims, continuation, cancellation,
and receipts. Canonical Conversation and PersistentTurn retain their existing
stores, scheduler, history, runtime bindings, and protected-effect authority.
The MCP module owns no second copy of those authorities.

```mermaid
flowchart LR
  Agent[Configured MCP caller] --> Connector[Independent stdio connector]
  Connector --> Service[Authenticated loopback MCP process]
  Service --> CLI[Public native CLI sessions]
  CLI --> Core[Native Subagents and PersistentTurn]
  Local[Local CLI and desktop] --> Core
```

## Remote interface

The server is `lico-up-subagents` version `0.14.0`. It negotiates revision
`2025-06-18` or `2025-11-25`. Its complete ordered tool allowlist is:

| Tool | Operation |
| --- | --- |
| `lico_subagents_list` | Read admitted target inventory |
| `lico_subagent_probe` | Read one target's readiness and capability projection |
| `lico_subagent_delegate` | Admit a new Membership-scoped turn |
| `lico_subagent_continue` | Continue through the private native runtime binding |
| `lico_subagent_cancel` | Request cancellation of the exact active claim |

Tool schemas come from `lico subagents catalog`; the independent adapter
selects exactly these five names and rejects every other operation. All input
schemas are closed. The connector declares its provider with `--caller` or
`LICO_MCP_CALLER_PROVIDER` (legacy `LICOUP_MCP_CALLER_PROVIDER` remains accepted). The native adapter registry supplies the admitted
caller set; neither the MCP process nor its connector maintains a provider list.

Assistant Profiles, Assistant workflows, full Conversation operations, and all
other native capabilities remain available through the [local CLI](../architecture/NATIVE-CLI.md).
They are not remotely exposed by this MCP service. The bundled `licoup-guide`
routes callers to the appropriate interface.

## Independent lifecycle and development

Codex and other external MCP callers use the generic local MCP entrypoint.
They do not need a provider-specific plugin:

1. **Generic local stdio entrypoint (`lico mcp stdio`)**: serves the closed
   five-tool Subagent MCP surface directly over local stdio through the
   installed `lico` binary, requiring no separate plugin package or background
   listener.
2. **Optional `org.licoland.feature.mcp` service (`lico-subagent-mcp`)**: the
   executable `lico-subagent-mcp` is the payload of the optional
   `org.licoland.feature.mcp` package, not a bundled part of the client. The
   client neither ships a copy nor starts the service on its own: the package
   declares `on-demand` activation, so a caller starts it, and an absent or
   switched-off package starts no process and publishes no endpoint.
   `lico mcp start`, `stop`, `status`, and `reload` remain the local native
   façade for that process; `start` and `reload` accept `--binary` to select a
   separately built module executable. They ensure the native host is available
   without requiring Flutter.

For independent module development (the Rust workspace lives in the
Lico-CLI repository):

```sh
cargo build -p lico-public-gateway --bin lico-subagent-mcp
lico mcp reload --binary <built-lico-subagent-mcp>
```

A release fills the package's declared native entry in the delivered
`.licopkg` payload, which the Lico-CLI repository's packaging lane produces.
This repository selects the delivered payload through
`tools/client-release-package-set.json`.

The module also accepts `service start|stop|status|reload` directly. Its native
CLI executable is supplied with `--cli-path <file>`. Managed startup binds
the approved executable with `--approved-digest <sha256-hex>`. Desktop CLI launches
use `--data-home <dir>` for an explicit root and `--owner-pid <pid>` before the
domain. A reusable bounded pool of public CLI sessions carries
admissions. Cancellation has its own reserved transport session, so a slow
inventory or admission request cannot occupy its channel.

Stop authenticates a private control request, stops accepting new frames, and
drains accepted requests before releasing the service lease. Reload then starts
the selected executable. A connector renews its MCP handshake when discovery
changes; it never replays a tool call with an uncertain effect. Native turns,
claims, workflows, and history survive module stop or reload. No module timer
cancels a turn. OS lease liveness settles stale discovery after a service crash,
without killing a process by an untrusted PID.

## Authority and lineage

Every effect requires an authenticated caller and exact same-Conversation
active Agent Memberships. The native store commits a durable claim before
provider work starts. It rejects self-calls, duplicate active edges,
cross-Conversation calls, repeated ancestors, cycles, and depth above four.
Continue resolves the private adapter-owned native identity; callers do not
supply or receive a native session or path. Uncertain cancellation remains
`reconciliation-required`.

Delegate, continue, and cancel record `subagent_mcp_inbound` evidence on the
Canonical Conversation together with dispatch claims and the owning
PersistentTurn. These durable event names remain native data-format contracts.
Read-only list and probe do not launch a provider, inject prompts, refresh
history, or create another runtime authority.

## Local security and privacy

The service binds only numeric loopback. Each request must use the exact Host,
omit browser Origin, and authenticate before session lookup or any effect.
Private discovery contains one ephemeral bearer token for each admitted caller
and a separate control token. Tool callers cannot use the control endpoint.
The control token never enters public tool output or connector diagnostics.
Discovery writes are private and atomic; shutdown removes only its own generation.

Connection, session, and admitted-request counts are bounded. HTTP input framing
and health checks may bound transport I/O; accepted native work has no adapter
execution deadline. Protocol cancellation ends observation only; the explicit
`lico_subagent_cancel` operation is required to interrupt an Agent.

Provider registration still requires its existing digest-bound, single-use
approval. Namespaced entries, foreign-content checks, platform authentication,
OS permissions, native key custody, and protected-effect approvals remain in
the native owners. Remote suitability grants no authority to open a public
listener, change an endpoint, weaken authentication, or transfer additional data.
Configured connectors use the existing authenticated local transport under
their existing authority.

## Verification

| Scope | Maintained route |
| --- | --- |
| Declared tools and transport contract | `schemas/subagent_mcp/subagent_mcp.schema.json` and `tests/contract/client/lico-subagent-mcp.test.mjs` (Lico-CLI) |
| Native dispatch authority and session admission | `crates/lico-conversation-host/src/domain/subagents/tests_dispatch_authority.rs` and `tests_session_admission.rs` (Lico-CLI) |
| Independent process lifecycle, recovery and cancellation isolation | `crates/lico-public-gateway/tests/lifecycle.rs` (Lico-CLI) |
