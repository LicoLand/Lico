import assert from "node:assert/strict";
import { createHash, generateKeyPairSync, sign } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { gzipSync } from "node:zlib";

import { stageNativeSidecars } from "./build/native.mjs";
import { stageCliRelease } from "./cli-release/stage.mjs";
import { cliReleaseRuntimeTargetDescriptor } from "./cli-release/targets.mjs";

const version = "1.2.3";
const mac = "aarch64-apple-darwin";
const windows = "x86_64-pc-windows-msvc";
const now = Date.parse("2030-01-01T00:00:00Z");
const manifestName = "licoup-update-manifest.json";
const nameFor = (target) => `licoup-${version}-${target}.tar.gz`;
const api = `https://api.github.com/repos/LicoLand/Lico-CLI/releases/tags/v${version}`;
const downloadBase = `https://github.com/LicoLand/Lico-CLI/releases/download/v${version}/`;
const digest = (bytes) => createHash("sha256").update(bytes).digest("hex");
const defaultKeyIds = ["offline-root-fixture", "online-channel-stable-fixture"];

function tarMember(name, value) {
  const bytes = Buffer.from(value);
  const record = Buffer.alloc(512 + Math.ceil(bytes.length / 512) * 512);
  record.write(name);
  record.write(bytes.length.toString(8).padStart(11, "0"), 124);
  record[156] = 48;
  bytes.copy(record, 512);
  return record;
}

function fixture(
  t,
  {
    shipped = [mac],
    contract = {},
    keyIds = defaultKeyIds,
    binaryMembers = (targetId) => [targetId === windows ? "lico.exe" : "lico"],
  } = {},
) {
  const keys = keyIds.map((keyId) => ({ keyId, ...generateKeyPairSync("ed25519") }));
  const repositoryRoot = mkdtempSync(path.join(os.tmpdir(), "cli-release-test-"));
  t.after(() => rmSync(repositoryRoot, { force: true, recursive: true }));
  const tools = path.join(repositoryRoot, "tools");
  const stagingDirectory = path.join(repositoryRoot, "build", "stage");
  mkdirSync(tools);
  const inputs = {
    "client-version.json": JSON.stringify({
      schemaVersion: "v0.0.1:client-version-manifest-1",
      productVersion: version,
      buildNumber: 2,
    }),
    "client-update-public-keys.json": JSON.stringify({
      keys: Object.fromEntries(
        keys.map(({ keyId, publicKey }) => [
          keyId,
          { publicKey: Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64") },
        ]),
      ),
    }),
  };
  for (const [file, value] of Object.entries(inputs)) writeFileSync(path.join(tools, file), value);
  const assets = new Map();
  const artifacts = shipped.map((targetId) => {
    const fileName = nameFor(targetId);
    const archive = gzipSync(
      Buffer.concat([
        ...binaryMembers(targetId).map((memberName) => tarMember(memberName, "archive member bytes")),
        tarMember("contract.json", JSON.stringify({ cliVersion: version, target: targetId, ...contract })),
        Buffer.alloc(1024),
      ]),
    );
    const sha256 = digest(archive);
    assets.set(fileName, archive);
    assets.set(`${fileName}.sha256`, `${sha256}  ${fileName}\n`);
    return { fileName, sha256, size: archive.length, targetId };
  });
  const manifest = {
    artifacts,
    expiresAt: "2030-01-02T00:00:00Z",
    schemaVersion: "licoup-cli-update-1",
    sequence: 8,
    version,
  };
  function publish(signatures = (entries) => entries) {
    // The fixture declares keys in lexical order independently of the verifier.
    const payload = Buffer.from(JSON.stringify(manifest));
    const entries = keys.map(({ keyId, privateKey }) => ({
      keyId,
      algorithm: "Ed25519",
      signature: sign(null, payload, privateKey).toString("base64"),
    }));
    assets.set(manifestName, JSON.stringify({ ...manifest, signatures: signatures(entries) }));
  }
  publish();
  const release = {
    tag_name: `v${version}`,
    draft: false,
    prerelease: false,
    assets: [...assets.keys()].map((name) => ({ name, browser_download_url: downloadBase + name })),
  };
  const requests = [];
  const options = {
    repositoryRoot,
    stagingDirectory,
    environment: {},
    now: () => now,
    platform: "macos",
    hostArch: "arm64",
    mode: "release",
    fetchImpl: async (url, fetchOptions) => {
      requests.push(url.href);
      assert.equal(fetchOptions.credentials, "omit");
      if (url.href === api) {
        assert.equal(fetchOptions.redirect, "error");
        assert.equal(fetchOptions.headers.Accept, "application/vnd.github+json");
        return Response.json(release);
      }
      assert.equal(fetchOptions.redirect, "manual");
      assert.ok(url.href.startsWith(downloadBase));
      const name = url.href.slice(downloadBase.length);
      assert.ok(assets.has(name));
      const value = assets.get(name);
      return value instanceof Response ? value : new Response(value);
    },
  };
  function assertInputsUnchanged() {
    assert.deepEqual(readdirSync(tools).sort(), Object.keys(inputs).sort());
    for (const [file, value] of Object.entries(inputs)) {
      assert.equal(readFileSync(path.join(tools, file), "utf8"), value);
    }
  }
  return { assets, manifest, publish, release, requests, options, assertInputsUnchanged };
}

test("stages only the selected signed target for the exact Desktop version", async (t) => {
  const f = fixture(t, { shipped: [mac, windows] });
  const name = nameFor(windows);
  f.manifest.artifacts[1].sha256 = f.manifest.artifacts[1].sha256.toUpperCase();
  f.publish();
  const { platform, arch } = cliReleaseRuntimeTargetDescriptor("windows-x64");
  const result = await stageCliRelease({ ...f.options, platform, hostArch: arch });
  assert.deepEqual(result, {
    cliVersion: version,
    target: windows,
    source: "signed-release",
    sha256: digest(f.assets.get(name)),
    digestVerified: true,
    members: ["lico"],
  });
  assert.deepEqual(f.requests, [
    api,
    downloadBase + manifestName,
    downloadBase + name + ".sha256",
    downloadBase + name,
  ]);
  assert.deepEqual(readdirSync(f.options.stagingDirectory).sort(), ["contract.json", "lico.exe"]);
  f.assertInputsUnchanged();
});

test("reuses only cache bytes matching the fresh signed digest and verified sidecar", async (t) => {
  const f = fixture(t);
  const name = nameFor(mac);
  const cache = path.join(f.options.repositoryRoot, "build", "cli-release", `v${version}`, name);
  const first = await stageCliRelease(f.options);
  assert.deepEqual(await stageCliRelease(f.options), first);
  assert.deepEqual(f.requests.slice(4), [api, downloadBase + manifestName, downloadBase + name + ".sha256"]);
  writeFileSync(cache, Buffer.alloc(f.assets.get(name).length));
  assert.deepEqual(await stageCliRelease(f.options), first);
  assert.equal(f.requests.filter((url) => url === downloadBase + name).length, 2);
  assert.deepEqual(readFileSync(cache), f.assets.get(name));
  f.assets.set(`${name}.sha256`, "0".repeat(64));
  await assert.rejects(stageCliRelease(f.options), /cli_release_sidecar_digest_mismatch/u);
  f.publish(([offline]) => [offline]);
  await assert.rejects(stageCliRelease(f.options), /cli_release_signature_invalid/u);
  f.assertInputsUnchanged();
});

test("rejects unpublished or mismatched releases before fetching assets", async (t) => {
  for (const change of [{ draft: true }, { prerelease: true }, { tag_name: "v1.2.4" }]) {
    const f = fixture(t);
    Object.assign(f.release, change);
    await assert.rejects(stageCliRelease(f.options), /cli_release_invalid/u);
    assert.deepEqual(f.requests, [api]);
    f.assertInputsUnchanged();
  }
});

test("Actions authenticates only the exact release API request, never downloads or redirects", async (t) => {
  const f = fixture(t);
  const { fetchImpl } = f.options;
  const environment = { GITHUB_ACTIONS: "true", CLI_RELEASE_METADATA_TOKEN: "test-value" };
  const seen = [];
  const redirected = `https://release-assets.githubusercontent.com/${manifestName}`;
  await stageCliRelease({
    ...f.options,
    environment,
    fetchImpl: (url, options) => {
      seen.push([url.href, new Headers(options.headers).get("authorization"), options.redirect]);
      if (url.href === downloadBase + manifestName) return Response.redirect(redirected);
      if (url.href === redirected) return new Response(f.assets.get(manifestName));
      return fetchImpl(url, options);
    },
  });
  assert.deepEqual(seen, [
    [api, "Bearer test-value", "error"],
    [downloadBase + manifestName, null, "manual"],
    [redirected, null, "manual"],
    [downloadBase + nameFor(mac) + ".sha256", null, "manual"],
    [downloadBase + nameFor(mac), null, "manual"],
  ]);
});

test("metadata errors expose only the HTTP status and never send ambient credentials", async (t) => {
  const f = fixture(t);
  for (const httpStatus of [403, 404, 429, 503]) {
    const seen = [];
    await assert.rejects(stageCliRelease({
      ...f.options,
      environment: { CLI_RELEASE_METADATA_TOKEN: "unused", GITHUB_TOKEN: "unused" },
      fetchImpl: (url, options) => {
        seen.push([url.href, new Headers(options.headers).get("authorization")]);
        return new Response("sensitive response", { status: httpStatus });
      },
    }), { code: "cli_release_unavailable", details: { httpStatus } });
    assert.deepEqual(seen, [[api, null]]);
    assert.equal(existsSync(f.options.stagingDirectory), false);
  }
});

test("an unavailable exact tag never falls back to cached or staged bytes", async (t) => {
  const f = fixture(t);
  await stageCliRelease(f.options);
  const requests = [];
  await assert.rejects(
    stageCliRelease({
      ...f.options,
      fetchImpl: async (url) => {
        requests.push(url.href);
        return new Response(null, { status: 404 });
      },
    }),
    /cli_release_unavailable/u,
  );
  assert.deepEqual(requests, [api]);
});

test("invalid Desktop versions and unsupported hosts fail before network access", async (t) => {
  const f = fixture(t);
  await assert.rejects(stageCliRelease({ ...f.options, hostArch: "x64" }), /cli_release_target_unsupported/u);
  const file = path.join(f.options.repositoryRoot, "tools", "client-version.json");
  const manifest = JSON.parse(readFileSync(file, "utf8"));
  for (const productVersion of ["1.2.3-rc.1", "01.2.3", "1.2.3+1", "../invalid"]) {
    writeFileSync(file, JSON.stringify({ ...manifest, productVersion }));
    await assert.rejects(
      stageCliRelease(f.options),
      /cli_release_version_invalid|Invalid client version manifest/u,
    );
  }
  assert.deepEqual(f.requests, []);
});

test("accepts either trusted rotation in any order, but only one key per required role", async (t) => {
  const f = fixture(t, {
    keyIds: ["offline-root", "offline-root-next", "online-channel-stable-next", "unrelated"],
  });
  for (const indices of [[2, 1], [0, 2]]) {
    f.publish((entries) => indices.map((index) => entries[index]));
    assert.equal((await stageCliRelease(f.options)).digestVerified, true);
  }
  for (const indices of [[0, 1], [0, 3], [1, 2, 3]]) {
    const requests = f.requests.length;
    f.publish((entries) => indices.map((index) => entries[index]));
    await assert.rejects(stageCliRelease(f.options), { code: "cli_release_signature_invalid" });
    assert.equal(f.requests.length, requests + 2);
  }
});

test("rejects a key document missing either signing role before network access", async (t) => {
  for (const keyIds of [["offline-root"], ["offline-rooted", "online-channel-stable"]]) {
    const f = fixture(t, { keyIds });
    await assert.rejects(stageCliRelease(f.options), { code: "cli_release_keys_invalid" });
    assert.deepEqual(f.requests, []);
  }
});

test("rejects missing, duplicated and invalid role signatures", async (t) => {
  for (const mutate of [
    ([offline]) => [offline],
    ([offline]) => [offline, offline],
    ([offline, online]) => [offline, { ...online, keyId: "online-channel-stable-unknown" }],
    ([offline, online]) => [offline, { ...online, keyId: null }],
    ([offline]) => [offline, null],
    ([offline, online]) => [offline, { ...online, signature: offline.signature }],
  ]) {
    const f = fixture(t);
    f.publish(mutate);
    await assert.rejects(stageCliRelease(f.options), /cli_release_signature_invalid/u);
    assert.equal(f.requests.length, 2);
  }
});

test("rejects wrong versions, expired manifests, invalid sequences and invalid targets", async (t) => {
  for (const change of [
    { version: "1.2.4" },
    { expiresAt: new Date(now).toISOString() },
    { sequence: 0 },
    { sequence: 1.5 },
  ]) {
    const f = fixture(t);
    Object.assign(f.manifest, change);
    f.publish();
    await assert.rejects(stageCliRelease(f.options), /cli_release_manifest_invalid/u);
    assert.equal(f.requests.length, 2);
  }
  for (const shipped of [[windows], [mac, mac], ["unknown"]]) {
    const f = fixture(t, { shipped });
    await assert.rejects(stageCliRelease(f.options), /cli_release_target_(?:invalid|missing)/u);
    assert.equal(f.requests.length, 2);
  }
});

test("rejects missing or ambiguous assets and unsafe redirects", async (t) => {
  for (const change of [
    (assets) => assets.pop(),
    (assets) => assets.push(assets[0]),
    (assets) => {
      assets[0].browser_download_url = "https://example.test/archive";
    },
  ]) {
    const f = fixture(t);
    change(f.release.assets);
    await assert.rejects(stageCliRelease(f.options), /cli_release_asset_missing/u);
  }
  for (const location of [
    "https://example.test/archive",
    "http://github.com/path",
    "https://github.com:8080/path",
    "https://user@github.com/path",
  ]) {
    const f = fixture(t);
    f.assets.set(manifestName, Response.redirect(location));
    await assert.rejects(stageCliRelease(f.options), /cli_release_asset_download_failed/u);
    assert.equal(f.requests.length, 2);
  }
});

test("refuses mismatched checksums, sizes and contracts before staging", async (t) => {
  const name = nameFor(mac);
  for (const [mutate, error] of [
    [(f) => f.assets.set(`${name}.sha256`, "0".repeat(64)), /cli_release_sidecar_digest_mismatch/u],
    [
      (f) => f.assets.set(`${name}.sha256`, `${digest(f.assets.get(name))} wrong`),
      /cli_release_sidecar_digest_mismatch/u,
    ],
    [(f) => f.assets.get(name).fill(0), /cli_release_archive_digest_mismatch/u],
    [
      (f) => {
        f.manifest.artifacts[0].size++;
      },
      /cli_release_asset_size_mismatch/u,
    ],
    [
      (f) => {
        f.manifest.artifacts[0].size--;
      },
      /cli_release_asset_size_mismatch/u,
    ],
    [
      (f) => {
        f.manifest.artifacts[0].size = 2 ** 30;
      },
      /cli_release_manifest_artifact_invalid/u,
    ],
    [
      (f) => {
        f.manifest.artifacts[0].fileName = "../archive";
      },
      /cli_release_manifest_artifact_invalid/u,
    ],
  ]) {
    const f = fixture(t);
    mutate(f);
    f.publish();
    await assert.rejects(stageCliRelease(f.options), error);
    assert.equal(existsSync(f.options.stagingDirectory), false);
    f.assertInputsUnchanged();
  }
  for (const contract of [{ cliVersion: "1.2.4" }, { target: windows }]) {
    const f = fixture(t, { contract });
    await assert.rejects(stageCliRelease(f.options), /cli_release_(?:target|version)_mismatch/u);
    assert.equal(existsSync(f.options.stagingDirectory), false);
  }
});

test("debug archives skip network trust but must match the Desktop version and platform", async (t) => {
  for (const contract of [{}, { cliVersion: "1.0.0" }, { target: windows }]) {
    const f = fixture(t, { contract });
    const file = path.join(f.options.repositoryRoot, "local.tar.gz");
    writeFileSync(file, f.assets.get(nameFor(mac)));
    const environment = { LICO_CLI_RELEASE_ARCHIVE: file };
    const stage = stageCliRelease({ ...f.options, environment, mode: "debug" });
    if (Object.keys(contract).length) {
      await assert.rejects(stage, /cli_release_(?:version|target)_mismatch/u);
    } else {
      assert.deepEqual(await stage, {
        cliVersion: version,
        target: mac,
        source: "local-archive",
        sha256: null,
        digestVerified: false,
        members: ["lico"],
      });
    }
    assert.deepEqual(f.requests, []);
  }
});

test("rejects release and profile overrides before a download or file write", async (t) => {
  const f = fixture(t);
  for (const key of [
    "LICO_CLI_RELEASE_ARCHIVE",
    "LICO_CLI_ARTIFACTS_DIR",
    "LICO_CLI_BIN",
    "LICOUP_CLI_BIN",
    "LICO_CLIENT_PATH",
    "LICO_CLI_REPO",
    "LICOUP_CLI_REPO",
  ]) {
    for (const mode of ["release", "profile"]) {
      const environment = { [key]: "local" };
      await assert.rejects(
        stageCliRelease({ ...f.options, environment, mode }),
        /cli_release_(?:local_archive_release_refused|override_not_permitted)/u,
      );
    }
  }
  assert.equal(existsSync(f.options.stagingDirectory), false);
  assert.deepEqual(f.requests, []);
});

test("native packaging awaits verified staging before inspecting sidecars and propagates failures", async (t) => {
  const f = fixture(t);
  const stage = () =>
    stageNativeSidecars([{ cargoBin: "lico" }], f.options, {
      environment: {},
      stage: (options) =>
        stageCliRelease({ ...f.options, ...options, stagingDirectory: f.options.stagingDirectory }),
      exists: (file) => existsSync(path.join(f.options.stagingDirectory, path.basename(file))),
    });
  const result = await stage();
  assert.equal(result.sha256, digest(f.assets.get(nameFor(mac))));
  f.publish(() => []);
  await assert.rejects(stage(), /cli_release_signature_invalid/u);
});

test("stages signed lico, legacy licoup, and lico.exe archives and rejects missing or ambiguous binaries", async (t) => {
  const f = fixture(t, {
    shipped: [mac, windows],
    binaryMembers: (targetId) => [targetId === windows ? "lico.exe" : "lico"],
  });
  const macResult = await stageCliRelease(f.options);
  assert.equal(macResult.sha256, digest(f.assets.get(nameFor(mac))));
  assert.deepEqual(readdirSync(f.options.stagingDirectory).sort(), ["contract.json", "lico"]);
  assert.equal(readFileSync(path.join(f.options.stagingDirectory, "lico"), "utf8"), "archive member bytes");

  const legacyMac = fixture(t, {
    shipped: [mac],
    binaryMembers: () => ["licoup"],
  });
  await stageCliRelease(legacyMac.options);
  assert.deepEqual(readdirSync(legacyMac.options.stagingDirectory).sort(), ["contract.json", "lico"]);

  const winStageDir = path.join(f.options.repositoryRoot, "build", "stage-win");
  const { platform, arch } = cliReleaseRuntimeTargetDescriptor("windows-x64");
  const winResult = await stageCliRelease({
    ...f.options,
    platform,
    hostArch: arch,
    stagingDirectory: winStageDir,
  });
  assert.equal(winResult.sha256, digest(f.assets.get(nameFor(windows))));
  assert.deepEqual(readdirSync(winStageDir).sort(), ["contract.json", "lico.exe"]);

  const missing = fixture(t, { binaryMembers: () => [] });
  await assert.rejects(stageCliRelease(missing.options), /cli_release_archive_member_missing/u);
  assert.equal(existsSync(missing.options.stagingDirectory), false);

  const ambiguous = fixture(t, { binaryMembers: () => ["lico", "licoup"] });
  await assert.rejects(stageCliRelease(ambiguous.options), /cli_release_archive_invalid/u);
  assert.equal(existsSync(ambiguous.options.stagingDirectory), false);
});
