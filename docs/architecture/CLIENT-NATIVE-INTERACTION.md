# Desktop client and native CLI

[Architecture](README.md)

The desktop shell runs `licoup` as an independent process. Flutter owns presentation, navigation, and transient UI state. The CLI owns native operations, local persistence, and admission rules. Do not link the native product core into the desktop process through FFI or `flutter_rust_bridge`. Platform window and operating-system integration stay separate from this boundary.

## Command and JSON-RPC 2.0 contract

Each native capability has one semantic operation with two symmetric interfaces: `licoup <subcommand> --json` for one-shot invocations, and standard JSON-RPC 2.0 (UTF-8 NDJSON over stdio) for persistent desktop sessions via `licoup serve --stdio`.

In `apps/desktop/lib/src/platform/native_client/`, a single `package:json_rpc_2` peer over `package:stream_channel` multiplexes concurrent requests, `licoup.stream.event` progress notifications (correlated by `params.requestId`), and in-flight cancellations (`rpc.cancel` and `agent.conversation.execution.detach`) by integer request ID. Exclusive data-home operations (`data.home.relocate`, `data.home.recover`, `data.home.cleanup`, and `backup export` / `backup import`) run in a dedicated `licoup serve --stdio --exclusive-data-home` child after quiescing the shared bridge. Secrets are passed only through private pipes, never as command-line arguments or diagnostic text. Feature widgets never construct process arguments or parse transport frames.

## Startup and recovery

`ClientShell` renders on the first frame with compiled layout, navigation, appearance, and language defaults. Resolving the data directory, acquiring the instance lock, admitting native state, restoring preferences, and loading feature data run asynchronously. None is a prerequisite for rendering the sidebar or entering Settings.

Riverpod coordinates hydration within each composition. Conversation and catalog reads share the state-admission prerequisite, not each other's completion. A failed feature displays a non-modal, localized action in its own destination; Retry repeats only the failed operation. A shared data-root failure offers Settings and data-directory recovery without replacing the shell. Only a confirmed change of data directory quiesces writers and rebuilds the composition.

Local stores initialize idempotently and preserve unrecognized fields and existing records on failure. Normal development and installed macOS launches use the saved data location or `~/.lico-up`. `npm run client:run:macos -- --data-home <dir>` overrides `LICOUP_HOME`; either explicit choice uses a dedicated directory with mode `0700`. Automated tests always use a fresh temporary `LICOUP_HOME` (`0700`), never the regular data directory. Without an override the launcher forwards no synthetic data directory to LaunchServices.
