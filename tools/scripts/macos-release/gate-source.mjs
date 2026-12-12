import { execFileSync } from "node:child_process";
import { loadCliReleaseKeys } from "../../../apps/desktop/scripts/package-client/cli-release/signed-release.mjs";
import {
  cliReleaseTargetFor,
  cliReleaseVersion,
} from "../../../apps/desktop/scripts/package-client/cli-release/targets.mjs";
import { workspace } from "./profile.mjs";

execFileSync("npm", ["run", "guard:no-slop"], { cwd: workspace, stdio: "inherit" });
cliReleaseVersion(workspace);
cliReleaseTargetFor("macos", "arm64");
loadCliReleaseKeys(workspace);
