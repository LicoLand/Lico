#!/usr/bin/env node
// Stages the same-version signed LicoUp-CLI release into
// build/native-artifacts/<runtime-target-id> for development builds
// (`flutter run`, `npm run client:run:macos`). Packaging performs the same
// stage itself.
//
//   node apps/desktop/scripts/stage-cli-release.mjs [--archive <path>] [--target <runtime-target-id>]
//
// `--archive` explicitly selects debug staging of a local archive. The
// version and target must still match. `--target` names an explicit
// client release catalog `runtimeTargetId` (`macos-arm64`, `windows-x64`,
// `linux-glibc-x64`, `linux-glibc-arm64`); without it the host platform and
// architecture select the runtime target.
import process from "node:process";

import {
  normalizePlatform,
  publicPackageFailure,
  publicWorkspacePath,
} from "./package-client/cli-policy.mjs";
import { nativeArtifactsDirectory } from "./package-client/build/native.mjs";
import { cliReleaseRuntimeTargetDescriptor } from "./package-client/cli-release/targets.mjs";
import { stageCliRelease } from "./package-client/cli-release/stage.mjs";

function parseArguments(argv) {
  const environment = { ...process.env };
  let runtimeTargetId = "";
  let mode = "release";
  for (let index = 0; index < argv.length; index += 1) {
    if (argv[index] === "--archive" && argv[index + 1]) {
      mode = "debug";
      environment.LICO_CLI_RELEASE_ARCHIVE = argv[index + 1];
      index += 1;
    } else if (argv[index] === "--target" && argv[index + 1]) {
      runtimeTargetId = argv[index + 1];
      index += 1;
    } else {
      throw new Error(`unknown argument: ${argv[index]}`);
    }
  }
  return { environment, runtimeTargetId, mode };
}

try {
  const { environment, runtimeTargetId, mode } = parseArguments(process.argv.slice(2));
  const { platform, arch } = runtimeTargetId
    ? cliReleaseRuntimeTargetDescriptor(runtimeTargetId)
    : { platform: normalizePlatform(process.platform), arch: process.arch };
  const stagingDirectory = nativeArtifactsDirectory(
    { platform, mode },
    environment,
    arch,
  );
  const release = await stageCliRelease({
    platform,
    mode,
    stagingDirectory,
    environment,
    hostArch: arch,
  });
  console.log(JSON.stringify({
    ok: true,
    ...release,
    stagingRef: publicWorkspacePath(stagingDirectory),
    privatePathsIncluded: false,
  }, null, 2));
} catch (error) {
  console.error(JSON.stringify(publicPackageFailure(error), null, 2));
  process.exitCode = 1;
}
