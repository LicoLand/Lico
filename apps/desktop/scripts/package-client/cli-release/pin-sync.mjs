import { createHash, createPublicKey, randomUUID, verify } from "node:crypto";
import { readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import process from "node:process";

import { validateUpdateKeys } from "../../../../../tools/scripts/client-update-manifest.mjs";
import { canonicalJson } from "../../../../../tools/scripts/lib/client-release-artifact-digest/helpers.mjs";
import { normalizePlatform, packageClientRuntime, packageFailure } from "../cli-policy.mjs";
import {
  CLI_RELEASE_PIN_REF,
  cliReleaseArchiveName,
  cliReleaseRuntimeTargetIdFor,
  cliReleaseTargetFor,
  loadCliReleasePin,
  validateCliReleasePin,
} from "./release-pin.mjs";
import { stageCliRelease, verifyCliReleaseArchive } from "./stage.mjs";

const MANIFEST = "licoup-update-manifest.json";
const MANIFEST_SCHEMA = "licoup-cli-update-1";
const REQUIRED_KEYS = ["offline-root-2026-08-r2", "online-channel-stable-2026-08-r2"];
const VERSION = /^(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)$/u;
const DIGEST = /^[a-f0-9]{64}$/iu;
const MAX_ARCHIVE_BYTES = 512 * 1024 * 1024;
const ASSET_HOSTS = new Set(["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]);

async function fetchResponse(fetchImpl, url, options) {
  try {
    return await fetchImpl(url, { ...options, credentials: "omit" });
  } catch {
    packageFailure("cli_release_pin_download_failed");
  }
}

async function assetBytes(fetchImpl, url, maxBytes) {
  for (let redirects = 0; redirects <= 5; redirects += 1) {
    const response = await fetchResponse(fetchImpl, url, { redirect: "manual" });
    if ([301, 302, 303, 307, 308].includes(response.status)) {
      await response.body?.cancel();
      const location = response.headers.get("location");
      if (!location) break;
      url = new URL(location, url);
      if (url.protocol !== "https:" || url.port || url.username || url.password ||
          !ASSET_HOSTS.has(url.hostname)) break;
      continue;
    }
    if (response.status !== 200 || !response.body) break;
    const chunks = [];
    let length = 0;
    for await (const chunk of response.body) {
      length += chunk.byteLength;
      if (length > maxBytes) packageFailure("cli_release_pin_asset_size_mismatch");
      chunks.push(chunk);
    }
    return Buffer.concat(chunks, length);
  }
  packageFailure("cli_release_pin_asset_download_failed");
}

function verifyManifest(manifest, version, keys, now) {
  if (manifest?.schemaVersion !== MANIFEST_SCHEMA ||
      manifest.version !== version || !Number.isSafeInteger(manifest.sequence) ||
      manifest.sequence < 1 || typeof manifest.expiresAt !== "string" ||
      !(Date.parse(manifest.expiresAt) > now) || !Array.isArray(manifest.artifacts) ||
      Object.keys(manifest).length !== 6) {
    packageFailure("cli_release_pin_manifest_invalid");
  }
  const { signatures, ...unsigned } = manifest;
  if (!Array.isArray(signatures) || signatures.length !== REQUIRED_KEYS.length) {
    packageFailure("cli_release_pin_signature_invalid");
  }
  const payload = Buffer.from(canonicalJson(unsigned), "utf8");
  for (const keyId of REQUIRED_KEYS) {
    const matches = signatures.filter((entry) => entry?.keyId === keyId);
    const entry = matches[0];
    const raw = keys.get(keyId);
    if (matches.length !== 1 || entry.algorithm !== "Ed25519" ||
        Object.keys(entry).length !== 3 || typeof entry.signature !== "string" || !raw) {
      packageFailure("cli_release_pin_signature_invalid");
    }
    const signature = Buffer.from(entry.signature, "base64");
    const publicKey = createPublicKey({
      key: { kty: "OKP", crv: "Ed25519", x: Buffer.from(raw, "base64").toString("base64url") },
      format: "jwk",
    });
    if (signature.length !== 64 ||
        (signature.toString("base64") !== entry.signature &&
         signature.toString("base64url") !== entry.signature) ||
        !verify(null, payload, publicKey, signature)) {
      packageFailure("cli_release_pin_signature_invalid");
    }
  }
}

function replacePin(pinPath, pin) {
  const temporary = `${pinPath}.${randomUUID()}.tmp`;
  try {
    writeFileSync(temporary, JSON.stringify(pin, null, 2) + "\n", { flag: "wx" });
    renameSync(temporary, pinPath);
  } finally {
    rmSync(temporary, { force: true });
  }
}

export async function syncCliReleasePin({
  version,
  repo,
  stage = false,
  allowTargetDrop = false,
  repositoryRoot = packageClientRuntime.workspaceRoot,
  apiBaseUrl = "https://api.github.com/",
  fetchImpl = globalThis.fetch,
  now = Date.now,
} = {}) {
  const pinPath = path.join(repositoryRoot, CLI_RELEASE_PIN_REF);
  const previous = loadCliReleasePin(pinPath);
  repo ??= previous.repo;
  validateCliReleasePin({ ...previous, repo });
  if (typeof repo !== "string" || (version !== undefined &&
      (typeof version !== "string" || !VERSION.test(version)))) {
    packageFailure("cli_release_pin_argument_invalid");
  }
  const api = new URL(apiBaseUrl);
  if (api.protocol !== "https:" || api.username || api.password) {
    packageFailure("cli_release_pin_argument_invalid");
  }
  api.pathname = `${api.pathname.replace(/\/$/u, "")}/repos/${repo}/releases/` +
    (version === undefined ? "latest" : `tags/v${version}`);
  const metadata = await fetchResponse(fetchImpl, api, {
    headers: { Accept: "application/vnd.github+json" },
    redirect: "error",
  });
  if (metadata.status !== 200) packageFailure("cli_release_pin_release_unavailable");
  const release = await metadata.json();
  const resolved = version ?? (typeof release?.tag_name === "string" ? release.tag_name.slice(1) : "");
  if (!VERSION.test(resolved) || release?.tag_name !== `v${resolved}` ||
      release.draft !== false || release.prerelease !== false || !Array.isArray(release.assets)) {
    packageFailure("cli_release_pin_release_invalid");
  }

  const base = `https://github.com/${repo}/releases/download/v${resolved}/`;
  function asset(name) {
    const url = new URL(name, base);
    const matches = release.assets.filter((entry) => entry?.name === name);
    if (matches.length !== 1 || matches[0].browser_download_url !== url.href) {
      packageFailure("cli_release_pin_asset_missing");
    }
    return url;
  }
  const manifest = JSON.parse((await assetBytes(fetchImpl, asset(MANIFEST), 256 * 1024)).toString("utf8"));
  const trusted = validateUpdateKeys(JSON.parse(readFileSync(
    path.join(repositoryRoot, "tools/client-update-public-keys.json"), "utf8",
  )));
  const keys = new Map([...trusted].map(([raw, id]) => [id, raw]));
  verifyManifest(manifest, resolved, keys, typeof now === "function" ? now() : now);

  const artifacts = new Map();
  for (const entry of manifest.artifacts) {
    const target = entry?.targetId;
    if (typeof target !== "string" || !Object.hasOwn(previous.sha256, target) || artifacts.has(target)) {
      packageFailure("cli_release_pin_target_invalid");
    }
    const name = cliReleaseArchiveName(resolved, target);
    if (Object.keys(entry).length !== 4 || entry.fileName !== name ||
        typeof entry.sha256 !== "string" || !DIGEST.test(entry.sha256) ||
        !Number.isSafeInteger(entry.size) || entry.size < 1 || entry.size > MAX_ARCHIVE_BYTES) {
      packageFailure("cli_release_pin_manifest_artifact_invalid");
    }
    artifacts.set(target, { ...entry, archive: asset(name), sidecar: asset(`${name}.sha256`) });
  }
  if (!artifacts.has(cliReleaseTargetFor("macos", "arm64"))) {
    packageFailure("cli_release_pin_macos_arm64_required");
  }
  for (const [target, digest] of Object.entries(previous.sha256)) {
    if (digest !== null && !artifacts.has(target) && !allowTargetDrop) {
      packageFailure("cli_release_pin_target_drop_refused");
    }
  }
  const platform = stage ? normalizePlatform(process.platform) : null;
  const hostTarget = stage ? cliReleaseTargetFor(platform) : null;
  if (stage && !artifacts.has(hostTarget)) packageFailure("cli_release_pin_stage_target_missing");

  const sha256 = Object.fromEntries(Object.keys(previous.sha256).map((target) => [target, null]));
  const pin = { ...previous, repo, version: resolved, sha256 };
  let hostArchive;
  for (const [target, entry] of artifacts) {
    const sidecar = (await assetBytes(fetchImpl, entry.sidecar, 1024)).toString("utf8").trim();
    const match = /^([a-f0-9]{64})(?:[ \t]+\*?([^\r\n]+))?$/iu.exec(sidecar);
    const digest = entry.sha256.toLowerCase();
    if (!match || match[1].toLowerCase() !== digest || (match[2] && match[2] !== entry.fileName)) {
      packageFailure("cli_release_pin_sidecar_digest_mismatch");
    }
    const archive = await assetBytes(fetchImpl, entry.archive, entry.size);
    if (archive.length !== entry.size) packageFailure("cli_release_pin_asset_size_mismatch");
    if (createHash("sha256").update(archive).digest("hex") !== digest) {
      packageFailure("cli_release_pin_archive_digest_mismatch");
    }
    verifyCliReleaseArchive(archive, { pin, target });
    sha256[target] = digest;
    if (target === hostTarget) hostArchive = archive;
  }

  replacePin(pinPath, pin);
  if (!stage) return { ...pin, staged: false };
  const staged = stageCliRelease({
    platform,
    environment: {},
    mode: "release",
    repositoryRoot,
    stagingDirectory: path.join(repositoryRoot, "build", "native-artifacts", cliReleaseRuntimeTargetIdFor(platform)),
    // Reuse the downloaded bytes through the pinned path, not the local archive override.
    download: (_url, destination) => writeFileSync(destination, hostArchive),
  });
  if (staged.digestPinVerified !== true) packageFailure("cli_release_pin_stage_unverified");
  return { ...pin, staged };
}
