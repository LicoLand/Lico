import path from "node:path";
import { fileURLToPath } from "node:url";
import { CLIENT_RELEASE_TARGET_CATALOG_PATH, loadClientReleaseTargetCatalog } from "../lib/client-release-targets.mjs";

export const workspace = fileURLToPath(new URL("../../../", import.meta.url));

export function releaseProfile(track, root = workspace) {
  if (track !== "stable" && track !== "nightly") throw new Error("Invalid release track");
  const nightly = track === "nightly";
  const catalog = loadClientReleaseTargetCatalog(path.join(root, CLIENT_RELEASE_TARGET_CATALOG_PATH));
  const target = catalog.targets.find((t) => t.id === "macos-direct-arm64");
  if (target?.update.kind !== "signed-http-manifest" || target.update.artifactRole !== "update") {
    throw new Error("Expected a signed macOS update archive");
  }
  function file(role, forRole) {
    const entry = target.artifacts.find((a) => a.role === role && a.for === forRole);
    if (!entry) throw new Error(`Missing macOS artifact: ${role} ${forRole ?? ""}`);
    return entry.file;
  }
  return {
    track, target,
    source: { branch: nightly ? "nightly" : "release", remote: "origin", requiredChecks: ["verify"] },
    build: {
      app: "build/apps/desktop/runnable/macos/release/LicoUp.app",
      materials: [
        { path: "LICENSE", publicName: "LicoUp License.txt" },
        { path: "NOTICE", publicName: "LicoUp Open Source Notice.txt" },
        { path: "apps/desktop/packaging/macos/LicoUp Privacy Policy.html", publicName: "LicoUp Privacy Policy.html" },
      ],
    },
    apple: {
      bundleIdentifier: "land.lico.licoup",
      entitlements: "apps/desktop/macos/Runner/ProductionRelease.entitlements",
      privacyManifest: "apps/desktop/packaging/macos/PrivacyInfo.xcprivacy",
    },
    github: { repository: "LicoLand/LicoUp", tagTemplate: nightly ? "nightly" : "v{version}" },
    artifacts: [
      ["installer", file("installer")],
      ["installer-digest", file("checksum", "installer")],
      ["update-archive", file("update")],
      ["update-digest", file("checksum", "update")],
      ["update-manifest", "LicoUp-update-manifest.json"],
    ].map(([role, publicName]) => ({ role, publicName, path: `build/macos-release/${publicName}` })),
  };
}

export function profileForBranch(branch) {
  if (branch === "nightly") return releaseProfile("nightly");
  if (branch === "release") return releaseProfile("stable");
  throw new Error("Build requires the configured source branch");
}
