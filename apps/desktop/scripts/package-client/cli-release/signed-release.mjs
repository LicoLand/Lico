import { createHash, createPublicKey, verify } from "node:crypto";
import { lstatSync, mkdirSync, readFileSync } from "node:fs";
import path from "node:path";

import { validateUpdateKeys } from "../../../../../tools/scripts/client-update-manifest.mjs";
import { canonicalJson } from "../../../../../tools/scripts/lib/client-release-artifact-digest/helpers.mjs";
import { packageClientRuntime, packageFailure } from "../cli-policy.mjs";
import { writeArtifact } from "./release-archive.mjs";
import { cliReleaseArchiveName, isCliReleaseTarget } from "./targets.mjs";

const REPO = "LicoLand/LicoUp-CLI";
const MANIFEST = "licoup-update-manifest.json";
const MANIFEST_SCHEMA = "licoup-cli-update-1";
const REQUIRED_KEYS = ["offline-root-2026-08-r2", "online-channel-stable-2026-08-r2"];
const DIGEST = /^[a-f0-9]{64}$/iu;
const MAX_ARCHIVE_BYTES = 512 * 1024 * 1024;
const ASSET_HOSTS = new Set([
  "github.com",
  "release-assets.githubusercontent.com",
  "objects.githubusercontent.com",
]);

async function fetchResponse(fetchImpl, url, options) {
  try {
    return await fetchImpl(url, { ...options, credentials: "omit" });
  } catch {
    packageFailure("cli_release_download_failed");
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
      if (
        url.protocol !== "https:" ||
        url.port ||
        url.username ||
        url.password ||
        !ASSET_HOSTS.has(url.hostname)
      )
        break;
      continue;
    }
    if (response.status !== 200 || !response.body) {
      await response.body?.cancel();
      break;
    }
    const chunks = [];
    let length = 0;
    for await (const chunk of response.body) {
      length += chunk.byteLength;
      if (length > maxBytes) packageFailure("cli_release_asset_size_mismatch");
      chunks.push(chunk);
    }
    return Buffer.concat(chunks, length);
  }
  packageFailure("cli_release_asset_download_failed");
}

function verifyManifest(manifest, version, keys, now) {
  if (
    manifest?.schemaVersion !== MANIFEST_SCHEMA ||
    manifest.version !== version ||
    !Number.isSafeInteger(manifest.sequence) ||
    manifest.sequence < 1 ||
    typeof manifest.expiresAt !== "string" ||
    !(Date.parse(manifest.expiresAt) > now) ||
    !Array.isArray(manifest.artifacts) ||
    Object.keys(manifest).length !== 6
  ) {
    packageFailure("cli_release_manifest_invalid");
  }
  const { signatures, ...unsigned } = manifest;
  if (!Array.isArray(signatures) || signatures.length !== REQUIRED_KEYS.length) {
    packageFailure("cli_release_signature_invalid");
  }
  const payload = Buffer.from(canonicalJson(unsigned), "utf8");
  for (const keyId of REQUIRED_KEYS) {
    const matches = signatures.filter((entry) => entry?.keyId === keyId);
    const entry = matches[0];
    const raw = keys.get(keyId);
    if (
      matches.length !== 1 ||
      entry.algorithm !== "Ed25519" ||
      Object.keys(entry).length !== 3 ||
      typeof entry.signature !== "string" ||
      !raw
    ) {
      packageFailure("cli_release_signature_invalid");
    }
    const signature = Buffer.from(entry.signature, "base64");
    const publicKey = createPublicKey({
      key: { kty: "OKP", crv: "Ed25519", x: Buffer.from(raw, "base64").toString("base64url") },
      format: "jwk",
    });
    if (
      signature.length !== 64 ||
      (signature.toString("base64") !== entry.signature &&
        signature.toString("base64url") !== entry.signature) ||
      !verify(null, payload, publicKey, signature)
    ) {
      packageFailure("cli_release_signature_invalid");
    }
  }
}

export function loadCliReleaseKeys(repositoryRoot = packageClientRuntime.workspaceRoot) {
  const file = path.join(repositoryRoot, "tools/client-update-public-keys.json");
  const trusted = validateUpdateKeys(JSON.parse(readFileSync(file, "utf8")));
  const keys = new Map([...trusted].map(([raw, id]) => [id, raw]));
  if (!REQUIRED_KEYS.every((id) => keys.has(id))) packageFailure("cli_release_keys_invalid");
  return keys;
}

function targetArtifact(manifest, target) {
  const artifacts = new Map();
  for (const entry of manifest.artifacts) {
    const id = entry?.targetId;
    if (!isCliReleaseTarget(id) || artifacts.has(id)) packageFailure("cli_release_target_invalid");
    if (
      Object.keys(entry).length !== 4 ||
      entry.fileName !== cliReleaseArchiveName(manifest.version, id) ||
      typeof entry.sha256 !== "string" ||
      !DIGEST.test(entry.sha256) ||
      !Number.isSafeInteger(entry.size) ||
      entry.size < 1 ||
      entry.size > MAX_ARCHIVE_BYTES
    ) {
      packageFailure("cli_release_manifest_artifact_invalid");
    }
    artifacts.set(id, entry);
  }
  if (!artifacts.has(target)) packageFailure("cli_release_target_missing");
  return artifacts.get(target);
}

function sha256(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}

export async function signedCliArchive({ repositoryRoot, version, target, fetchImpl, now, metadataToken }) {
  const keys = loadCliReleaseKeys(repositoryRoot);
  const api = new URL(`https://api.github.com/repos/${REPO}/releases/tags/v${version}`);
  const metadata = await fetchResponse(fetchImpl, api, {
    headers: {
      Accept: "application/vnd.github+json",
      ...(metadataToken ? { Authorization: `Bearer ${metadataToken}` } : {}),
    },
    redirect: "error",
  });
  if (metadata.status !== 200) {
    await metadata.body?.cancel();
    packageFailure("cli_release_unavailable", { httpStatus: metadata.status });
  }
  const release = await metadata.json();
  if (
    release?.tag_name !== `v${version}` ||
    release.draft !== false ||
    release.prerelease !== false ||
    !Array.isArray(release.assets)
  ) {
    packageFailure("cli_release_invalid");
  }

  const base = `https://github.com/${REPO}/releases/download/v${version}/`;
  function asset(name) {
    const url = new URL(name, base);
    const matches = release.assets.filter((entry) => entry?.name === name);
    if (matches.length !== 1 || matches[0].browser_download_url !== url.href) {
      packageFailure("cli_release_asset_missing");
    }
    return url;
  }

  const manifest = JSON.parse((await assetBytes(fetchImpl, asset(MANIFEST), 256 * 1024)).toString("utf8"));
  verifyManifest(manifest, version, keys, now());
  const entry = targetArtifact(manifest, target);
  const url = asset(entry.fileName);
  const sidecar = await assetBytes(fetchImpl, asset(`${entry.fileName}.sha256`), 1024);
  const match = /^([a-f0-9]{64})(?:[ \t]+\*?([^\r\n]+))?$/iu.exec(sidecar.toString("utf8").trim());
  const digest = entry.sha256.toLowerCase();
  if (!match || match[1].toLowerCase() !== digest || (match[2] && match[2] !== entry.fileName)) {
    packageFailure("cli_release_sidecar_digest_mismatch");
  }

  // The cache saves only the archive transfer, never the fresh signed metadata checks.
  const cached = path.join(repositoryRoot, "build", "cli-release", `v${version}`, entry.fileName);
  const stat = lstatSync(cached, { throwIfNoEntry: false });
  if (stat?.isFile() && stat.size === entry.size) {
    const archive = readFileSync(cached);
    if (archive.length === entry.size && sha256(archive) === digest) return { archive, digest };
  }
  const archive = await assetBytes(fetchImpl, url, entry.size);
  if (archive.length !== entry.size) packageFailure("cli_release_asset_size_mismatch");
  if (sha256(archive) !== digest) packageFailure("cli_release_archive_digest_mismatch");
  mkdirSync(path.dirname(cached), { recursive: true });
  writeArtifact(cached, archive, 0o644);
  return { archive, digest };
}
