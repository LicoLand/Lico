# LicoUp development

- Render `ClientShell` on the first frame with compiled defaults. Hydrate storage, client state, and feature data asynchronously with Riverpod. Keep navigation and Settings interactive; scope feature failures and Retry actions to their own panels.
- Keep the desktop native core in the independent `licoup` process. Communicate symmetrically through `licoup <subcommand> --json` and standard JSON-RPC 2.0 over `licoup serve --stdio`, consumed with `package:json_rpc_2` and `package:stream_channel`. Do not introduce desktop FFI, `flutter_rust_bridge`, or custom Node bridge codegen. See [the interaction contract](docs/architecture/CLIENT-NATIVE-INTERACTION.md) for the transport boundary.
- Initialize local data idempotently and preserve existing data and unrecognized fields across reads and unrelated writes. Normal development and installed macOS launches use the saved data location or `~/.lico-up`. `npm run client:run:macos -- --data-home <dir>` overrides `LICOUP_HOME`; either explicit choice uses a dedicated directory with mode `0700`. Automated tests always use a fresh temporary `LICOUP_HOME` (`0700`), never the regular data directory.
- Build, install and open the local macOS application with `npm run client:install:macos -- --launch`.
- Test behavior through real unit, widget, and sandbox process contract assertions. Do not substitute reads of Dart implementation text for tests.

Run `npm run verify` for the source guard, Dart formatting check, strict Flutter analysis, and desktop test suite. Run individual checks with `npm run guard:no-slop`, `npm run client:format:check`, `npm run client:analyze`, and `npm run client:test`.
