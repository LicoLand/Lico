# Contributing to Lico

Thank you for contributing to Lico! Please follow these guidelines:

1. **Keep Changes Minimal & Focused**: Implement the requested scope cleanly without adding extraneous files, test bureaucracy, or legacy wrappers.
2. **Verify Locally**: Always run `npm run verify` before submitting changes.
3. **No Legacy Retention**: Superseded tools and documentation are removed immediately.

## Verification scope

From the repository root, preview the affected checks with
`npm run verify:scoped -- --base origin/nightly --plan`; replace `--plan` with
`--run` to execute them. `npm run verify` runs the source guard, Dart format
check, Flutter analysis, and desktop tests. See the [desktop development guide](apps/desktop/README.md)
for packaging. Normal development and installed macOS launches use the saved data location or `~/.lico`. `npm run client:run:macos -- --data-home <dir>` selects a dedicated directory with mode `0700`. The desktop entry point accepts `LICO_HOME` and then `LICO_PORTABLE_DIR` only as compatibility fallbacks (legacy `LICOUP_*` aliases remain accepted). Tests use a fresh private data directory (`0700`), never the regular data directory.

Use `npm run client:install:macos -- --launch` to build, install and launch locally.

On macOS arm64, use `npm run client:package -- --platform macos --mode release`
for a local bundle. To install and open it locally, follow the
[macOS installation steps](docs/releases/PROMOTION-GATES.md#local-macos-installation).
Neither operation publishes a release.

Target `nightly` for development. Promotion fast-forwards the protected `release`
branch to the same commit after `verify` passes; it does not publish a release.
Release preflight uses `node tools/scripts/macos-release/gate-source.mjs` and
`node tools/scripts/macos-release/gate-release-policy.mjs`. Follow the
[macOS release guide](docs/releases/PROMOTION-GATES.md) for the tests, build,
signing, notarization, and publication steps.
