# Lico Desktop Client

English (normative) · [简体中文](README.zh-CN.md)

See the desktop feature reference in
[`CLIENT-DESKTOP.md`](../../docs/functionality/CLIENT-DESKTOP.md). This tree
contains the desktop shell for macOS, Windows, and Ubuntu.

## Local verification

From the repository root, preview a scope with `npm run --silent verify:scoped -- --plan`.
Pass `--base <ref>` or `--files path1,path2` to select changes; add `--cli-repo <path>`
for a separate CLI checkout (`--cli-base` defaults to `HEAD`). `--run` executes the plan.
Dart edits select importing tests in their own packages. Cargo edits select owning
packages and local dependents; standalone components use their own manifests.
Adapter changes compare each recorded Desktop frame projection with the real Rust
parser, including cancellation and error states. Replay needs a sibling CLI checkout
or `--cli-repo`. To use an already-built matching CLI library test executable,
set `LICOUP_REPLAY_HARNESS`; otherwise Cargo runs the CLI's test-only recorder
on temporary fixture copies (`LICO_CLI_REPO` selects the checkout for a standalone run).

For a real conversation check, start Ollama on `127.0.0.1:11434` with the
`gemma4:e4b` model installed, then add `--live-local-llm`. Desktop sends a receipt prompt
through its controller and `lico conversation serve --stdio` to the built-in Lico Agent. A private
loopback gateway forwards to Ollama `gemma4:e4b` with `think: false`; both the model
response and Desktop's completed turn must contain the receipt. No remote provider
or credentials are used, and the verifier leaves your running Ollama service untouched.

`--smoke-adapters` also probes the selected executable over its native read-only
interface. A missing executable, unsupported identity exchange or mismatched
response cannot produce a pass. The verification entry point accepts a private `mktemp -d` directory via the compatibility input `LICO_HOME` (legacy `LICOUP_*` aliases remain accepted) to retain
successful checks for the same executable, version and adapter source; subprocess
state always gets a fresh private directory.

`LICO_CLI_BIN` selects an explicit development CLI (`LICO_CLIENT_PATH` is the legacy
alias). Otherwise development verification and the macOS launcher prefer the newer
of the staged release and a sibling debug/release build in Cargo's effective target
directory, including `CARGO_TARGET_DIR`. Installed bundles use their own helper.

## Default Product Scope

The client includes four foundation capabilities:

- a lightweight local Rust task queue;
- ACP adaptation for local-agent execution and protected remote carriage;
- MCP request and response adaptation; and
- platform adaptation for macOS, Windows, and Ubuntu.

The default interface contains only these user scenarios:

- `Agents`: concurrently discover local agents and create, list, or continue
  native conversations with local or explicitly configured OpenClaw or Hermes
  virtual-machine targets;
- `Conversations`: search, manage, and back up all native conversations or
  those matching a keyword;
- `Skill Hub`: discover and display skills already present in local agent roots,
  inspect usage frequency, and move a selected skill to the system Trash;
- `Usage`: report token use by agent or model, with the most recent 30 days as
  the default window;
- `Devices`: enroll and pair desktop endpoints and exchange protected session
  messages over the client-owned `cordinary-client` line; and
- `Settings`: manage local settings, platform authorization, and approval for
  external transfers.

ACP and MCP are built-in protocol-adaptation foundations, not separate
navigation entries.

`Devices` sessions use `cordinary-client` to connect to an explicitly configured
`BadTower.js` station over the candidate `cordinary.mailbox.v1` subprotocol.
Cordinary Protocol owns stable wire-observable Pairwise Protection, Generic
Message, Reliable Exchange, negotiation, and Transport Profile semantics while
Lico continues to own its private keys, Provider configuration, plaintext,
history, backups, trust decisions, approvals, and local effects.

Packaged targets currently include Antigravity, Claude Code, Codex,
DeepSeek Harness, Copilot, Hermes, Kilo Code, Kimi Code, Lico Agent, OpenClaw,
OpenCode, and Pi Agent.
Discovery, readable history, or a synthetic check does not establish
conversation support. Send remains enabled only for an adapter that passes
native-conversation parity acceptance. Native drivers and the readiness
catalog own current adapter state in
[`tools/agent-conversation-readiness.json`](../../tools/agent-conversation-readiness.json); an unready
adapter fails closed.

## Local Data Boundary

Local paths, configuration, conversations, usage, diagnostics, device facts,
and files remain in client-owned local storage by default. Any transfer beyond
the current device must be initiated or directly approved for that single
operation, remain cancellable before commit, and never reuse historical
approval.

Pressing Send for one explicitly addressed end-to-end protected message
authorizes only that message and destination. For a manually configured
virtual-machine target, the conversation view continues to show the SSH
destination; pressing Send authorizes only delivery of that prompt to the
selected agent inside the virtual machine.

## Agent Conversations

Conversations use an agent's official protocol, SDK, or structured CLI to
create and continue the same native session. An adapter preserves native
session identity, effective model and permission settings, event order, final
result, and error semantics. If the native interface cannot accept guidance
during a turn, the client may project live progress but waits for that turn to
finish before starting the next one.

Every packaged desktop adapter runs accepted turns in one client-local CLI
host per portable data root. Closing Lico removes only the GUI observer: it
does not cancel, steer, truncate, or time out the active turn. A replacement
client or stdio proxy attaches to the same Conversation-scoped turn handle
with its process-local cursor (zero after a full GUI restart), replays committed
frames in order, and then continues live. The host uses private client-local IPC
only. Canonical Conversation events own durable replay; a disposable 16 MiB
cache per active turn serves the hot suffix and a cursor below its floor
falls back to indexed Conversation storage. The host exits after its final
client is gone and every accepted turn is terminal.

Each user message is followed by one turn lifecycle that merges with contiguous
reasoning and tool activity. Generic provider bookkeeping is grouped into a
quiet runtime-log row instead of appearing as another process card. Expanded
details still contain only redacted summaries, never raw chain-of-thought,
tool arguments, credentials, native identifiers, or local paths.

The desktop client can add OpenClaw or Hermes virtual-machine targets over
SSH. It stores only the host, optional port and user, in-VM executable, and
absolute in-VM working directory; passwords and private keys are rejected.
Rust invokes the fixed `openclaw acp` or `hermes acp` command through system
OpenSSH with strict host verification and non-interactive authentication, then
lists, loads, and continues sessions through ACP. It neither reads nor copies
the VM history database and does not forward local MCP service descriptions
into the VM.

## Development

```bash
npm run client:get
npm run client:analyze
npm run client:test
```

Run the desktop client:

```bash
npm run client:run:macos
```

Dependency and Flutter caches stay outside the source tree. When a
cache location must be overridden, use the supported `LICO_CLIENT_*_CACHE`
environment variables and placeholder paths such as `<cache-root>`; never put
a workstation path in documentation, logs, or evidence.

## Verification

From the repository root, use `npm run verify:scoped -- --base origin/nightly --plan`
to list the checks affected by your changes. Replace `--plan` with `--run` to
execute them. Before submitting, run `npm run verify`: it runs `guard:no-slop`,
`client:format:check`, `client:analyze`, and `client:test`.

## Build And Packaging

```bash
npm run client:package -- --platform macos --mode release --dry-run
npm run client:package -- --platform macos --mode release
```

Select `windows` or `linux` instead on the corresponding host. A local package
is not a signed release. For the macOS preflight, signing, and publication
steps, follow the [release guide](../../docs/releases/PROMOTION-GATES.md).

Builds for macOS, Windows, and Ubuntu; ordinary verification;
GitHub Release; and each platform store are independent claims. Missing
publisher identity or signing conditions for one store block only that
channel, not source development, ordinary builds, or another verified
platform.

Public artifacts contain only the minimum digest, signature or proof, and
public verification material needed by consumers; they exclude user and
client runtime information.
