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
2. Launch an isolated macOS development build (`LICOUP_HOME=~/.lico-up-dev`):
   ```bash
   npm run client:run:macos
   ```
3. Run the verification suite:
   ```bash
   npm run verify
   ```
