#!/usr/bin/env node
import process from "node:process";
import { parseArgs } from "node:util";

import { publicPackageFailure } from "./package-client/cli-policy.mjs";
import { syncCliReleasePin } from "./package-client/cli-release/pin-sync.mjs";

try {
  const { values } = parseArgs({
    options: {
      version: { type: "string" },
      repo: { type: "string" },
      stage: { type: "boolean" },
      "allow-target-drop": { type: "boolean" },
    },
  });
  const result = await syncCliReleasePin({
    version: values.version,
    repo: values.repo,
    stage: values.stage,
    allowTargetDrop: values["allow-target-drop"],
  });
  console.log(JSON.stringify({ ok: true, ...result }, null, 2));
} catch (error) {
  const failure = error.code?.startsWith("ERR_PARSE_ARGS_")
    ? { ok: false, error: "cli_release_pin_argument_invalid", privatePathsIncluded: false }
    : publicPackageFailure(error);
  console.error(JSON.stringify(failure, null, 2));
  process.exitCode = 1;
}
