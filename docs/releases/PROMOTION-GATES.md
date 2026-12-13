# Client branch promotion and macOS direct publication

[Documentation index](../README.md) · [简体中文](PROMOTION-GATES.zh-CN.md)

English is normative. The GitHub default branch remains `release`; default-branch
selection is independent from the direction in which verified source is promoted.

## Promotion model

`nightly` is the integration trunk for ongoing development. Source promotion has
one step: `nightly` → `release`. Fast-forward the protected `release` branch
directly to the verified `nightly` commit: do not squash, rebase, or create a
merge commit. `release` refuses deletion and non-fast-forward updates and
requires the `verify` check on that exact commit. If fast-forward is not
possible, stop; do not rewrite either branch.

Pushes and pull requests for `nightly` and `main` run `verify-core`. Before
promoting, run the full `verify` check on the exact commit by pushing it to
`macos-release-candidate` or a branch under `release-candidate/`.

Push each promotion from a clean local checkout only after pre-push verification
of the exact ref updates. Rulesets, required check names, and the default branch are
not changed during a release cut. Once a snapshot is cut, do not promote a
later `nightly` tip into the same in-flight publication.

## Matching Desktop and CLI releases

Publish the official stable `LicoLand/LicoUp-CLI` release `v<version>` before
packaging Desktop, where `<version>` is `productVersion` in
`tools/client-version.json`. Desktop and CLI share the product version but
number their builds independently. Both Stable and Nightly Desktop builds use
that exact CLI tag, never `latest`. No CLI digest file is maintained in source.

Run `npm run client:stage:cli` to stage the CLI for the current host. Staging
and release packaging require an unexpired `licoup-cli-update-1` manifest for
that version with two valid Ed25519 signatures (offline root and online
channel). The target archive’s SHA-256 must match both the signed manifest
and its `.sha256` sidecar. The embedded `contract.json` must match the
requested target and CLI version. If the release or target is missing or
verification fails, stop. Release packaging accepts no CLI overrides.

## Local macOS installation

For a local install on Apple silicon, build `licoup` from a LicoUp-CLI
checkout alongside this repository:

```sh
npm run client:install:macos -- --launch
```

The installer builds the macOS bundle, ad-hoc signs every bundle layer,
replaces `/Applications/LicoUp.app`, and smoke-checks the installed custody
helper against a throwaway data home. Without a sibling checkout, set
`LICOUP_CLI_BIN` to a built `licoup` binary outside the installer's staging
directory. `client:stage:cli` alone does not select the installer's input.
Installation preserves
personal histories, settings, keys, and other user data.

## macOS direct-distribution artifacts

The macOS Release build remaps native Rust source paths, strips Xcode debug
maps and gives the generated Flutter registrant a package URI. Stage only
the application, not adjacent Xcode build products. Packaging rejects build
paths in the assembled app before signing. This does not replace the final
release asset review.

For the Stable update track, build from a clean `release` checkout at the
accepted `origin/release` revision. For Nightly, use `nightly` at the accepted
`origin/nightly` revision. Confirm that `verify` passed on that exact commit,
using a candidate branch to run it for a Nightly publication.
Both manifests identify the track and migration frontier. A Nightly installation
can move to Stable only for a strictly newer, non-prerelease version.

From the repository root on macOS, run the local preflight and tests. Build the
bundle only after all three pass:

```sh
node tools/scripts/macos-release/gate-source.mjs &&
node tools/scripts/macos-release/gate-release-policy.mjs &&
node --test tools/scripts/macos-release/release.test.mjs &&
node tools/scripts/macos-release/build.mjs
```

1. Prepare the app and custody helper for distribution: verify their bundle
   identifiers and production entitlements and embed the matching provisioning
   profiles. Include `PrivacyInfo.xcprivacy`, the privacy policy, the license,
   and the project and third-party notices in the app before signing it.
   Sign nested code inside-out, then sign
   `LicoUp.app` using **Developer ID Application**, Hardened Runtime, and a
   secure timestamp. Verify all signatures. Notarize the app in a ZIP; after
   acceptance, review the log, staple and validate the ticket on the app, and
   require Gatekeeper to accept it.
2. Run `node tools/scripts/macos-release/package-artifacts.mjs` with a fresh
   `build/macos-release/` output directory. It archives the stapled app in
   `LicoUp-macos-arm64-update.zip` and puts the same app, license, notice, and
   privacy policy in `LicoUp-macos-arm64.dmg`. Use `--app <path>` if the
   stapled bundle is not at the build path. Sign and notarize the DMG; after
   acceptance, review the log, staple and validate its ticket, and assess it
   with Gatekeeper.
3. Run `node tools/scripts/macos-release/package-artifacts.mjs --checksums-only`
   to refresh both `.sha256` files without rebuilding either artifact. Set `version` to
   `productVersion` from `tools/client-version.json`, and `tag` to `v${version}`
   for Stable or `nightly` for Nightly. From the repository root, sign the
   manifest covering the update ZIP:

   ```sh
   node tools/scripts/macos-release/write-update-manifest.mjs --tag "$tag" --repository LicoLand/LicoUp --version "$version"
   ```

   Supply the offline-root and online-channel Ed25519 keys through
   `LICO_UPDATE_OFFLINE_ROOT_KEY` and `LICO_UPDATE_ONLINE_SIGNING_KEY`.
   The signer checks both against `tools/client-update-public-keys.json`.

Only after these steps, tag the frozen Stable commit with the immutable
`v{version}` and publish the GitHub Release `LicoUp {version}`. For Nightly,
move the rolling `refs/tags/nightly` tag to the exact verified `origin/nightly`
commit used for the build. Confirm the remote tag resolves to that commit
**before replacing** the five assets on the `nightly` GitHub prerelease.
For either track, attach exactly these files from `build/macos-release/`:

- `LicoUp-macos-arm64.dmg` and `LicoUp-macos-arm64.dmg.sha256`
- `LicoUp-macos-arm64-update.zip` and `LicoUp-macos-arm64-update.zip.sha256`
- `LicoUp-update-manifest.json`

Stop on a Stable tag or asset conflict; never replace a published version.
Download all five assets anonymously and compare their digests with the local
release record. Install from the downloaded DMG and confirm the app launches
and stays running. Record the frozen revision, digests, Apple results, and
install and launch checks in the receipt.
Exclude credentials, account and device identifiers, machine paths, raw command
output, and runtime data.

## Independent package assets

`tools/client-release-package-set.json` declares the first-party package set:
each entry names the package source and the release payload role its own asset
would be published as. Package payloads are
prepared and published in their own authorized step; they are not part of the
client release draft above, and nothing in the client build signs or publishes
them.
