import { existsSync } from "node:fs";
import path from "node:path";
import process from "node:process";

import { packageClientRuntime, packageFailure } from "../cli-policy.mjs";
import { cliReleaseRuntimeTargetIdFor } from "../cli-release/targets.mjs";
import { stageCliRelease } from "../cli-release/stage.mjs";

/**
 * Native sidecar binaries are produced by the LicoUp-CLI repository and arrive
 * in this workspace as the signed release matching the Desktop version.
 * Desktop never compiles them: packaging stages the verified release into
 * `build/native-artifacts/<runtime-target-id>` (overridable via
 * `LICO_CLI_ARTIFACTS_DIR` only for debug builds), and every later
 * stage (Xcode bundling, resource assembly) reads that same directory.
 */
export function nativeArtifactsDirectory(
  options,
  environment = process.env,
  hostArch = process.arch,
) {
  const override = String(environment.LICO_CLI_ARTIFACTS_DIR || "").trim();
  if (options.mode === "debug" && override) return path.resolve(override);
  return path.join(
    packageClientRuntime.nativeArtifactsRoot,
    cliReleaseRuntimeTargetIdFor(options.platform, hostArch),
  );
}

/**
 * The sidecar program names this packaging selection requires.
 */
function requiredSidecarBins(selected) {
  return [
    ...new Set(
      selected.flatMap((item) =>
        [item.cargoBin, item.embeddedCargoBin].filter(Boolean),
      ),
    ),
  ];
}

/**
 * Stages the verified CLI release and confirms it carries every sidecar the
 * selected packaging modules require. Returns the public release record, or
 * null when this run builds no native sidecars.
 */
export async function stageNativeSidecars(
  selected,
  options,
  {
    exists = existsSync,
    environment = process.env,
    stage = stageCliRelease,
  } = {},
) {
  const bins = requiredSidecarBins(selected);
  if (bins.length === 0 || options.skipNativeBuild || options.dryRun) return null;
  const directory = nativeArtifactsDirectory(options, environment);
  const release = await stage({
    platform: options.platform,
    stagingDirectory: directory,
    mode: options.mode,
    environment,
  });
  const suffix = binarySuffix(options.platform);
  for (const bin of bins) {
    if (!release.members.includes(bin) || !exists(path.join(directory, `${bin}${suffix}`))) {
      packageFailure("native_sidecar_artifacts_missing");
    }
  }
  return release;
}

export function binarySuffix(platform) {
  return platform === "windows" ? ".exe" : "";
}
