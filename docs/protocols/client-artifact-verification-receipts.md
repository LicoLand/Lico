# Client Artifact Consumer Verification Receipts

[Documentation](../README.md)

This receipt records what consumers can verify about macOS direct-distribution
artifacts. See the [macOS release guide](../releases/PROMOTION-GATES.md) for
the packaging and publication steps.

## Declared contract

Identify the track, exact commit that passed `verify` (`origin/release` for
Stable, `origin/nightly` for Nightly), and version and build number from
`tools/client-version.json`. The `macos-direct-arm64` target in
`tools/client-release-targets.json` identifies the installer and update archive.
The receipt binds all five files from `build/macos-release/`: the notarized DMG,
the ZIP containing the stapled app, a SHA-256 sidecar for each, and the signed
update manifest. The manifest's archive digest and size must match the
downloaded ZIP; the sidecar digests must match the final DMG and ZIP bytes.

## Gates and policy suite

Two side-effect-free gates run before any packaging:

```bash
node tools/scripts/macos-release/gate-source.mjs
node tools/scripts/macos-release/gate-release-policy.mjs
```

`gate-source.mjs` runs the source guard, derives the product identity,
requires a digest-pinned LicoUp-CLI release
(`tools/licoup-cli-release.json`), and validates the update public keys
(`tools/client-update-public-keys.json`).

`gate-release-policy.mjs` asserts, for both the stable and nightly profiles,
that production entitlements carry the exact application identifier and
keychain access group, that library validation is never disabled, that debug
entitlements stay out of every build, that local entitlements carry no
application identifier, and that the privacy manifest declares no tracking,
no tracking domains, and no collected data types.

The policy and negative test suite runs with:

```bash
node --test tools/scripts/macos-release/release.test.mjs
```

It exercises bundle metadata stamping, the portable manifest, custody helper
verification, and update manifest signing for both release tracks against
synthetic fixtures. The suite writes only to temporary directories and never
touches the Keychain, notarization credentials, or GitHub.

## Verification boundary

The accepted local-install boundary is:

| Target | Required local evidence | Publication boundary |
| --- | --- | --- |
| `macos-direct-arm64` | The DMG and update ZIP contain the same stapled `.app`. Verify Developer ID Application signatures, Hardened Runtime, and secure timestamps on the nested code and app; validate notarization tickets and Gatekeeper acceptance on the app and DMG. The updater requires the installed designated requirement and team before replacement. | Direct distribution outside the Mac App Store; a local build does not prove publication. |

Android and iOS artifact receipts are owned by the sibling LicoUp-Android and
LicoUp-iOS repositories; this receipt surface does not select mobile targets.

## Receipt hygiene

The release receipt binds the immutable release source, the five
public artifact digests, Apple notarization and Gatekeeper results, and the
anonymous public download, install, and stable launch proof. Public output
excludes absolute paths, runtime or device identity, device model, signing
identity, key material, certificates, and raw command output.

The signed update manifest is produced by
`tools/scripts/macos-release/write-update-manifest.mjs` with the offline-root
and online-channel Ed25519 roles verified against `tools/client-update-public-keys.json`.
Like the other four assets, the manifest is downloaded anonymously and its
digest is checked against the receipt.
