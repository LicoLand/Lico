import path from "node:path";
import process from "node:process";

import { packageClientRuntime, packageFailure } from "../cli-policy.mjs";
import { clientProductIdentity } from "../product-identity.mjs";

/**
 * The staged sidecar binary name expected by Desktop packaging: it provides
 * the client CLI, the gateway service, the Lico Agent runtime and the
 * migration tool through its process entries.
 */
export const CLI_RELEASE_BINARIES = Object.freeze(["licoup"]);

/**
 * Archive executable member names accepted from a signed CLI release archive.
 * Current CLI releases ship `lico` (and legacy releases ship `licoup`);
 * staging validates that exactly one is present and writes it to the Desktop's
 * staged sidecar path.
 */
export const CLI_RELEASE_ARCHIVE_BINARY_NAMES = Object.freeze(["lico", "licoup"]);

/** The staged binary that provides `licoup migrate`, never bundled as a
 * separate migration-tool asset. */
export const CLI_RELEASE_MIGRATION_TOOL = "licoup";

/**
 * The CLI release targets the Desktop can consume, keyed by
 * `platform:architecture`. Each entry names the Rust target triple of the
 * signed release archive and the `runtimeTargetId` the client release
 * catalog and the staged sidecar directory share.
 */
const CLI_RELEASE_HOST_TARGETS = Object.freeze({
  "macos:arm64": Object.freeze({
    runtimeTargetId: "macos-arm64",
    rustTarget: "aarch64-apple-darwin",
  }),
  "linux:arm64": Object.freeze({
    runtimeTargetId: "linux-glibc-arm64",
    rustTarget: "aarch64-unknown-linux-gnu",
  }),
  "linux:x64": Object.freeze({
    runtimeTargetId: "linux-glibc-x64",
    rustTarget: "x86_64-unknown-linux-gnu",
  }),
  "windows:x64": Object.freeze({
    runtimeTargetId: "windows-x64",
    rustTarget: "x86_64-pc-windows-msvc",
  }),
});

/**
 * The Rust target triple of the CLI release one packaging run consumes.
 *
 * The Desktop packages each platform on its own build host, so the host
 * architecture selects the triple. A host without a mapping has no CLI
 * release to consume.
 */
export function cliReleaseTargetFor(platform, hostArch = process.arch) {
  const target = CLI_RELEASE_HOST_TARGETS[`${platform}:${hostArch}`];
  if (!target) packageFailure("cli_release_target_unsupported");
  return target.rustTarget;
}

/**
 * The client release catalog `runtimeTargetId` the staged sidecar directory
 * is named after. Single-architecture platforms resolve their catalog arch;
 * Linux derives it from the host because glibc targets build on matching
 * hosts. `Abi.current()` in the client maps onto the same ids.
 */
export function cliReleaseRuntimeTargetIdFor(platform, hostArch = process.arch) {
  const arch = platform === "macos" ? "arm64" : platform === "windows" ? "x64" : hostArch;
  const target = CLI_RELEASE_HOST_TARGETS[`${platform}:${arch}`];
  if (!target) packageFailure("cli_release_target_unsupported");
  return target.runtimeTargetId;
}

/**
 * Resolves a catalog `runtimeTargetId` back to its platform and
 * architecture; unknown ids fail closed.
 */
export function cliReleaseRuntimeTargetDescriptor(runtimeTargetId) {
  const entry = Object.entries(CLI_RELEASE_HOST_TARGETS).find(
    ([, target]) => target.runtimeTargetId === runtimeTargetId,
  );
  if (!entry) packageFailure("cli_release_target_unsupported");
  const [platform, arch] = entry[0].split(":");
  return Object.freeze({ platform, arch });
}

export function isCliReleaseTarget(target) {
  return Object.values(CLI_RELEASE_HOST_TARGETS).some(({ rustTarget }) => rustTarget === target);
}

export function cliReleaseVersion(repositoryRoot = packageClientRuntime.workspaceRoot) {
  const { productVersion } = clientProductIdentity(
    undefined,
    path.join(repositoryRoot, "tools/client-version.json"),
  );
  if (productVersion.includes("-")) packageFailure("cli_release_version_invalid");
  return productVersion;
}

export function cliReleaseArchiveName(version, target) {
  return `licoup-${version}-${target}.tar.gz`;
}
