import { execFileSync } from "node:child_process";
import { chmodSync, copyFileSync, existsSync, lstatSync, mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { resolveContainedExistingPath, stableHashFileSnapshot } from "../lib/client-release-artifact-digest.mjs";
import { releaseProfile, workspace } from "./profile.mjs";

export function packageArtifacts(argv, root = workspace) {
  const { values } = parseArgs({ args: argv, options: {
    app: { type: "string" }, "checksums-only": { type: "boolean" },
  } });
  const checksumsOnly = values["checksums-only"];
  if (checksumsOnly && values.app !== undefined) throw new Error("Use --app or --checksums-only, not both");

  // Both update tracks distribute the same filenames, bundle layout and notices.
  const profile = releaseProfile("stable", root);
  const assets = new Map(profile.artifacts.map((a) => [a.role, a]));
  const relativeDir = path.dirname(assets.get("installer").path);
  const directory = path.join(root, relativeDir);
  if (!checksumsOnly) {
    mkdirSync(path.dirname(directory), { recursive: true });
    resolveContainedExistingPath(root, path.dirname(directory), { expectedKind: "directory" });
    if (!existsSync(directory)) {
      mkdirSync(directory, { mode: 0o755 });
      chmodSync(directory, 0o755);
    }
  }
  resolveContainedExistingPath(root, directory, { expectedKind: "directory" });
  if (existsSync(path.join(root, assets.get("update-manifest").path))) {
    throw new Error("A signed manifest already exists; use a fresh release output directory");
  }

  const temp = mkdtempSync(path.join(directory, ".package-"));
  const name = (role) => assets.get(role).publicName;
  const pending = [];
  try {
    if (!checksumsOnly) {
      const app = path.resolve(values.app ?? path.join(root, profile.build.app));
      if (path.extname(app) !== ".app" || !lstatSync(app).isDirectory()) {
        throw new Error("Expected a .app bundle directory");
      }
      const stage = path.join(temp, "volume");
      mkdirSync(stage);
      chmodSync(stage, 0o755);
      const bundle = path.join(stage, path.basename(profile.build.app));
      execFileSync("/usr/bin/ditto", ["--noextattr", "--norsrc", "--noqtn", app, bundle]);
      for (const material of profile.build.materials) {
        copyFileSync(path.join(root, material.path), path.join(stage, material.publicName));
      }
      execFileSync("/usr/bin/ditto", ["-c", "-k", "--noextattr", "--norsrc", "--keepParent", bundle, path.join(temp, name("update-archive"))]);
      execFileSync("/usr/bin/hdiutil", ["create", "-volname", "LicoUp", "-srcfolder", stage, "-ov", "-format", "UDZO",
        path.join(temp, name("installer"))]);
      pending.push("installer", "update-archive");
    }
    for (const [role, sidecar] of [["installer", "installer-digest"], ["update-archive", "update-digest"]]) {
      const { size, digest } = stableHashFileSnapshot(path.join(checksumsOnly ? directory : temp, name(role)));
      if (!size) throw new Error(`Empty artifact: ${name(role)}`);
      writeFileSync(path.join(temp, name(sidecar)), `${digest.slice("sha256:".length)}  ${name(role)}\n`);
      pending.push(sidecar);
    }
    for (const role of pending) renameSync(path.join(temp, name(role)), path.join(directory, name(role)));
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}

if (fileURLToPath(import.meta.url) === path.resolve(process.argv[1] || "")) {
  packageArtifacts(process.argv.slice(2));
}
