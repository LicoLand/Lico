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

## Updating the CLI pin

Run `npm run client:pin:cli` to verify and pin the latest stable CLI release.
Use `-- --version X.Y.Z --stage` to select a specific version and stage the
verified sidecar for the current host. The command requires a dual-signed stable
manifest and matching archive checksums, and refuses to drop an already pinned
target unless you pass `--allow-target-drop`. Review the pin diff before committing.

## Local macOS installation

Stage the pinned LicoUp-CLI sidecar and install the desktop client with:

```sh
npm run client:stage:cli
npm run client:install:macos -- --launch
```

The installer builds the macOS bundle, ad-hoc signs every bundle layer,
replaces `/Applications/LicoUp.app`, and smoke-checks the installed custody
helper against a throwaway data home. `LICOUP_CLI_BIN` pins an explicit CLI
binary; without it the sibling LicoUp-CLI checkout is rebuilt in release mode
so the installed app never bundles a stale sidecar. Installation preserves
personal histories, settings, keys, and other user data.

## macOS direct-distribution artifacts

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

1. Verify the bundle identifier, production entitlements, provisioning profile,
   and embedded privacy manifest. Sign nested code inside-out, then sign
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
would be published as. The release contract tests enumerate the committed
package directories and the declared sources so the set stays complete by
construction on both sides of the client/component split. Package payloads are
prepared and published in their own authorized step; they are not part of the
client release draft above, and nothing in the client build signs or publishes
them.
