import { mkdirSync, readFileSync } from "node:fs";
import path from "node:path";
import process from "node:process";

import { assertCliReleaseEnvironment, packageClientRuntime, packageFailure } from "../cli-policy.mjs";
import { readArchiveMembers, writeArtifact } from "./release-archive.mjs";
import { signedCliArchive } from "./signed-release.mjs";
import { CLI_RELEASE_BINARIES, cliReleaseTargetFor, cliReleaseVersion } from "./targets.mjs";

const CONTRACT_MEMBER = "contract.json";

export async function stageCliRelease({
  platform,
  stagingDirectory,
  mode = "release",
  environment = process.env,
  hostArch = process.arch,
  repositoryRoot = packageClientRuntime.workspaceRoot,
  fetchImpl = globalThis.fetch,
  now = Date.now,
} = {}) {
  assertCliReleaseEnvironment(mode, environment);
  const target = cliReleaseTargetFor(platform, hostArch);
  const version = cliReleaseVersion(repositoryRoot);
  const localArchive = environment.LICO_CLI_RELEASE_ARCHIVE?.trim();
  const { archive, digest } = localArchive
    ? { archive: readLocalArchive(localArchive), digest: null }
    : await signedCliArchive({
        repositoryRoot,
        version,
        target,
        fetchImpl,
        now,
        metadataToken: environment.GITHUB_ACTIONS === "true" ? environment.CLI_RELEASE_METADATA_TOKEN : undefined,
      });
  const suffix = platform === "windows" ? ".exe" : "";
  const members = readArchiveMembers(archive, [
    ...CLI_RELEASE_BINARIES.map((name) => `${name}${suffix}`),
    CONTRACT_MEMBER,
  ]);
  const contract = parseContract(members.get(CONTRACT_MEMBER));
  if (contract.cliVersion !== version) packageFailure("cli_release_version_mismatch");
  if (contract.target !== target) packageFailure("cli_release_target_mismatch");

  mkdirSync(stagingDirectory, { recursive: true });
  for (const [name, bytes] of members) {
    writeArtifact(path.join(stagingDirectory, name), bytes, name === CONTRACT_MEMBER ? 0o644 : 0o755);
  }
  return Object.freeze({
    cliVersion: contract.cliVersion,
    target,
    source: localArchive ? "local-archive" : "signed-release",
    sha256: digest,
    digestVerified: !localArchive,
    members: CLI_RELEASE_BINARIES,
  });
}

function parseContract(bytes) {
  let contract;
  try {
    contract = JSON.parse(bytes.toString("utf8"));
  } catch {
    packageFailure("cli_release_contract_invalid");
  }
  if (
    !contract ||
    typeof contract !== "object" ||
    typeof contract.cliVersion !== "string" ||
    typeof contract.target !== "string"
  ) {
    packageFailure("cli_release_contract_invalid");
  }
  return contract;
}

function readLocalArchive(archivePath) {
  try {
    return readFileSync(path.resolve(archivePath));
  } catch {
    packageFailure("cli_release_local_archive_unreadable");
  }
}
