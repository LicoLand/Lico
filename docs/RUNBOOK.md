# LicoUp Runbook

Operational procedures for building, running, and verifying the LicoUp desktop client.

## Quick Start

1. From the repository root on an Apple silicon Mac, prepare Flutter and stage the stable CLI matching Desktop’s `productVersion`:
   ```bash
   npm run client:get
   npm run client:stage:cli
   ```
   If the matching archive is unavailable, you can skip `client:stage:cli`
   and set `LICOUP_CLI_BIN` to a matching development binary for the local
   launch only. [Release packaging](releases/PROMOTION-GATES.md) requires the official archive.
2. Normal development and installed macOS launches use the saved data location or `~/.lico-up`. `npm run client:run:macos -- --data-home <dir>` overrides `LICOUP_HOME`; either explicit choice uses a dedicated directory with mode `0700`. Automated tests always use a fresh temporary `LICOUP_HOME` (`0700`), never the regular data directory.
   ```bash
   npm run client:run:macos
   ```
3. To build, install and open the application in one step, run `npm run client:install:macos -- --launch`.
4. Run the verification suite:
   ```bash
   npm run verify
   ```
