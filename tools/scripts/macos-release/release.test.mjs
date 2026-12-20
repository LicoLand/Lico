import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { createHash, createPrivateKey, generateKeyPairSync, sign, verify } from "node:crypto";
import { appendFileSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { stampLocalMacosBundle, macosCustodyHelperPaths } from "../../../apps/desktop/scripts/package-client/macos/metadata.mjs";
import { signMacosBundle } from "../../../apps/desktop/scripts/package-client/macos/signing.mjs";
import { publicPackageFailure } from "../../../apps/desktop/scripts/package-client/cli-policy.mjs";
import { pathToFileURL } from "node:url";
import { preparePortableManifest } from "../../../apps/desktop/scripts/package-client/portable-manifest.mjs";
import { clientProductIdentity } from "../../../apps/desktop/scripts/package-client/product-identity.mjs";
import { verifyMacosCustodyHelper } from "../../../apps/desktop/scripts/verify-macos-client-bundle.mjs";
import { canonicalJson } from "../lib/client-release-artifact-digest/helpers.mjs";
import { packageArtifacts } from "./package-artifacts.mjs";
import { profileForBranch, releaseProfile, workspace } from "./profile.mjs";
import { writeUpdateManifest } from "./write-update-manifest.mjs";

function sandbox(t) {
  const root = mkdtempSync(path.join(os.tmpdir(), "client-release-"));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  return root;
}

function signingFixture(t, track, { withArchive = true } = {}) {
  const root = sandbox(t);
  const profile = releaseProfile(track);
  const identity = clientProductIdentity({ releaseTrack: track });
  const tag = profile.github.tagTemplate.replace("{version}", identity.productVersion);
  const args = ["--tag", tag, "--repository", profile.github.repository, "--version", identity.productVersion];
  const artifactPath = (role) => path.join(root, profile.artifacts.find((a) => a.role === role).path);
  const archive = artifactPath("update-archive");
  const manifest = artifactPath("update-manifest");
  const content = Buffer.from("synthetic archive");
  if (withArchive) {
    mkdirSync(path.dirname(archive), { recursive: true });
    writeFileSync(archive, content);
  }
  mkdirSync(path.join(root, "tools"));
  const catalog = "tools/client-release-targets.json";
  copyFileSync(path.join(workspace, catalog), path.join(root, catalog));
  const keysFile = path.join(root, "tools/client-update-public-keys.json");
  const keys = {};
  const env = {};
  const publicKeys = {};
  for (const [role, variable] of [["offline-root", "LICO_UPDATE_OFFLINE_ROOT_KEY"],
    ["online-channel-stable", "LICO_UPDATE_ONLINE_SIGNING_KEY"]]) {
    const { privateKey, publicKey } = generateKeyPairSync("ed25519");
    const id = `${role}-test`;
    keys[id] = { publicKey: Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("base64") };
    publicKeys[id] = publicKey;
    env[variable] = privateKey.export({ format: "pem", type: "pkcs8" });
  }
  writeFileSync(keysFile, JSON.stringify({ keys }));
  return { root, args, content, env, publicKeys, manifest };
}

function portableManifest(root, releaseTrack) {
  return preparePortableManifest({}, [], [], {
    root, portableDataDir: path.join(root, "portable-data"), flutterExecutable: path.join(root, "licoup"),
  }, { configPath: path.join(workspace, "apps/desktop/packaging.modules.json"), platform: "linux", mode: "release",
    releaseTrack, releaseSourceStateDigest: `sha256:${"0".repeat(64)}` });
}

const productionCli = process.env.LICOUP_CLI_BIN;

function resolveInteropPair() {
  let { LICOUP_INTEROP_VERIFIER: verifier, LICOUP_INTEROP_SIGNERS: signers } = process.env;
  if (verifier || signers) {
    assert.ok(verifier && signers, "Set both LICOUP_INTEROP_VERIFIER and LICOUP_INTEROP_SIGNERS to paired outputs");
  } else if (productionCli && existsSync(productionCli)) {
    const git = spawnSync("git", ["-C", path.dirname(realpathSync(productionCli)), "rev-parse", "--show-toplevel"], { encoding: "utf8" });
    const repo = git.status === 0 ? git.stdout.trim() : null;
    if (repo && existsSync(path.join(repo, "tools/scripts/build-interop-verifier.rs")) && existsSync(path.join(repo, "build"))) {
      const build = path.join(repo, "build");
      const dirs = readdirSync(build, { withFileTypes: true }).filter((d) => d.isDirectory() && d.name.startsWith("interop-test-only-"));
      if (dirs.length === 1) {
        verifier = path.join(build, dirs[0].name, "licoup-interop-test-only");
        signers = path.join(build, dirs[0].name, "interop-test-signers.json");
      }
    }
  }
  if (!verifier || !signers) return null;
  const document = JSON.parse(readFileSync(signers, "utf8"));
  assert.equal(document.testOnly, true);
  assert.equal(document.offlineRootKeyId, "offline-root-interop-test");
  assert.equal(document.onlineSigningKeyId, "online-channel-interop-test");
  return { verifier, document };
}

const interopPair = resolveInteropPair();

function signInteropManifest(manifest, { offlineRootKeyId, onlineSigningKeyId, keys }) {
  const body = JSON.parse(readFileSync(manifest));
  // The verifier pins a test-only online role ID that the production signer must not accept.
  delete body.signatures;
  body.releaseTrackPolicy = { ...body.releaseTrackPolicy, offlineRootKeyId, onlineSigningKeyId };
  const bytes = Buffer.from(canonicalJson(body), "utf8");
  const signatures = [offlineRootKeyId, onlineSigningKeyId].map((keyId) => {
    const { publicKey, seedBase64 } = keys[keyId];
    const key = createPrivateKey({ format: "jwk", key: { kty: "OKP", crv: "Ed25519",
      d: Buffer.from(seedBase64, "base64").toString("base64url"), x: Buffer.from(publicKey, "base64").toString("base64url") } });
    return { keyId, algorithm: "Ed25519", signature: sign(null, bytes, key).toString("base64") };
  });
  writeFileSync(manifest, JSON.stringify({ ...body, signatures }));
}

function desktopCli(root, binary, track) {
  const contents = path.join(root, "LicoUp.app/Contents");
  const cli = path.join(contents, "MacOS/licoup");
  const home = path.join(root, "home"), data = path.join(root, "data"), state = path.join(root, "state");
  for (const dir of [path.dirname(cli), home, data, state]) mkdirSync(dir, { recursive: true, mode: 0o700 });
  copyFileSync(binary, cli);
  writeFileSync(path.join(contents, "Info.plist"), `<plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>0.0.1</string>
<key>LicoReleaseTrack</key><string>${track}</string></dict></plist>`);
  return (action, ...options) => {
    const result = spawnSync(cli, ["update", action, "--source", "local", "--state-root", state,
      "--target-release-track", track, ...options, "--json"], { cwd: root, encoding: "utf8",
      env: { PATH: process.env.PATH, HOME: home, USERPROFILE: home, LICOUP_HOME: data } });
    if (result.error) throw result.error;
    assert.equal(result.signal, null, result.stderr);
    return { status: result.status, body: JSON.parse(result.stdout) };
  };
}

test("macOS release blocks embedded build paths before signing without disclosing them", (t) => {
  const app = path.join(sandbox(t), "Fixture.app");
  const executableDir = path.join(app, "Contents", "MacOS");
  const version = path.join(app, "Contents", "Frameworks", "Example.framework", "Versions", "A");
  mkdirSync(version, { recursive: true });
  const helperExecutable = path.join(app, "Contents", "Helpers", "LicoUpCustody.app", "Contents", "MacOS");
  mkdirSync(helperExecutable, { recursive: true });
  writeFileSync(path.join(helperExecutable, "licoup"), "synthetic-helper");
  const binary = path.join(version, "Example");
  const flutterBuildProjectRoot = path.join(path.parse(app).root, "staging area", "source", "apps", "desktop");
  const calls = [];
  const signBundle = () => signMacosBundle({ executableDir }, [], { platform: "macos", mode: "release", flutterBuildProjectRoot },
    { runProcess: (program) => calls.push(program) });
  const blocked = (error) => {
    assert.deepEqual(publicPackageFailure(error), {ok: false, error: "macos_bundle_contains_build_path", privatePathsIncluded: false});
    assert.equal(calls.length, 0);
    return true;
  };
  writeFileSync(binary, Buffer.concat([Buffer.from([0xff, 0]), Buffer.from(path.join(os.homedir(), "fixture", "lib.rs"))]));
  assert.throws(signBundle, blocked);
  writeFileSync(binary, path.join(flutterBuildProjectRoot, "build", "Runner.o"));
  assert.throws(signBundle, blocked);
  writeFileSync(binary, pathToFileURL(path.join(flutterBuildProjectRoot, "registrant.dart")).href);
  assert.throws(signBundle, blocked);
  writeFileSync(binary, "\0/builder/fixture/lib.rs\0");
  const link = path.join(version, "link");
  symlinkSync(path.join(os.homedir(), "fixture"), link);
  assert.throws(signBundle, blocked);
  rmSync(link);
  symlinkSync("Example", link);
  signBundle();
  assert.ok(calls.includes("codesign"));
});

test("product identity defaults to stable for clean versions and nightly for prereleases", (t) => {
  const manifest = path.join(sandbox(t), "client-version.json");
  const env = process.env.LICO_CLIENT_RELEASE_TRACK;
  t.after(() => {
    if (env === undefined) delete process.env.LICO_CLIENT_RELEASE_TRACK;
    else process.env.LICO_CLIENT_RELEASE_TRACK = env;
  });
  delete process.env.LICO_CLIENT_RELEASE_TRACK;
  for (const [productVersion, track] of [["1.2.3-nightly.1", "nightly"], ["1.2.3", "stable"]]) {
    writeFileSync(manifest, JSON.stringify({ schemaVersion: "v0.0.1:client-version-manifest-1", productVersion, buildNumber: 1 }));
    assert.equal(clientProductIdentity(undefined, manifest).releaseTrack, track);
  }
  process.env.LICO_CLIENT_RELEASE_TRACK = "nightly";
  assert.equal(clientProductIdentity(undefined, manifest).releaseTrack, "nightly");
  assert.equal(clientProductIdentity({ releaseTrack: "stable" }, manifest).releaseTrack, "stable");
});

test("packaging refuses a checkout outside the two source branches", () => {
  for (const branch of ["main", "stable", "", undefined]) {
    assert.throws(() => profileForBranch(branch), /Build requires the configured source branch/);
  }
});

for (const [releaseTrack, branch] of [["nightly", "nightly"], ["stable", "release"]]) {
  test(`${releaseTrack} packages a DMG and ZIP, refreshes their checksums and signs the five-file set`,
    { skip: process.platform !== "darwin" }, (t) => {
      const { root, args, env, manifest } = signingFixture(t, releaseTrack, { withArchive: false });
      const profile = releaseProfile(releaseTrack, root);
      const override = releaseTrack === "nightly";
      const app = path.join(root, override ? "signed copy/LicoUp.app" : profile.build.app);
      const payload = "Contents/MacOS/test-fixture";
      mkdirSync(path.dirname(path.join(app, payload)), { recursive: true });
      writeFileSync(path.join(app, payload), "test executable", { mode: 0o755 });
      for (const { path: source, publicName } of profile.build.materials) {
        mkdirSync(path.dirname(path.join(root, source)), { recursive: true });
        writeFileSync(path.join(root, source), publicName);
      }
      assert.throws(() => packageArtifacts(["--app", root], root), /Expected a \.app bundle/);
      packageArtifacts(override ? ["--app", app] : [], root);
      const dir = path.dirname(manifest);
      assert.equal(statSync(dir).mode & 0o777, 0o755);
      const disk = path.join(dir, "LicoUp-macos-arm64.dmg");
      const zip = path.join(dir, "LicoUp-macos-arm64-update.zip");
      const zipEntries = execFileSync("/usr/bin/zipinfo", ["-1", zip], { encoding: "utf8" })
        .split(/\r?\n/)
        .filter(Boolean);
      assert.equal(zipEntries.some((entry) => entry.includes("__MACOSX")), false);
      assert.equal(zipEntries.some((entry) => path.posix.basename(entry).startsWith("._")), false);
      const hash = (file) => createHash("sha256").update(readFileSync(file)).digest("hex");
      const checkSidecar = (file) => assert.equal(readFileSync(`${file}.sha256`, "utf8"), `${hash(file)}  ${path.basename(file)}\n`);
      for (const file of [disk, zip]) checkSidecar(file);

      const mounted = path.join(root, "mounted"), unpacked = path.join(root, "unpacked");
      mkdirSync(mounted);
      execFileSync("/usr/bin/hdiutil", ["attach", disk, "-readonly", "-nobrowse", "-mountpoint", mounted]);
      try {
        for (const { publicName } of profile.build.materials) assert.equal(readFileSync(path.join(mounted, publicName), "utf8"), publicName);
        execFileSync("/usr/bin/ditto", ["-x", "-k", zip, unpacked]);
        for (const base of [mounted, unpacked]) {
          assert.equal(readFileSync(path.join(base, "LicoUp.app", payload), "utf8"), "test executable");
        }
      } finally {
        execFileSync("/usr/bin/hdiutil", ["detach", mounted]);
      }

      const zipHash = hash(zip);
      appendFileSync(disk, "synthetic final ticket");
      writeFileSync(`${zip}.sha256`, "stale");
      rmSync(app, { recursive: true });
      packageArtifacts(["--checksums-only"], root);
      for (const file of [disk, zip]) checkSidecar(file);
      assert.equal(hash(zip), zipHash);
      writeUpdateManifest(args, root, env);
      const signed = JSON.parse(readFileSync(manifest));
      assert.equal(signed.releases[0].artifacts[0].sha256, `sha256:${zipHash}`);
      assert.deepEqual(readdirSync(dir).sort(), profile.artifacts.map((a) => a.publicName).sort());
    });

  test(`${releaseTrack} packages the five public assets from origin/${branch}`, () => {
    const profile = releaseProfile(releaseTrack);
    assert.deepEqual(profile.source, { branch, remote: "origin", requiredChecks: ["verify"] });
    assert.equal(profile.github.tagTemplate, releaseTrack === "nightly" ? "nightly" : "v{version}");
    assert.deepEqual(profile.artifacts, [
      ["installer", "LicoUp-macos-arm64.dmg"],
      ["installer-digest", "LicoUp-macos-arm64.dmg.sha256"],
      ["update-archive", "LicoUp-macos-arm64-update.zip"],
      ["update-digest", "LicoUp-macos-arm64-update.zip.sha256"],
      ["update-manifest", "LicoUp-update-manifest.json"],
    ].map(([role, publicName]) => ({ role, publicName, path: `build/macos-release/${publicName}` })));
    assert.equal(profileForBranch(branch).track, releaseTrack);
  });

  test(`${releaseTrack} release binds both roles to the archive and selected profile`, (t) => {
    const { root, args, content, env, publicKeys, manifest } = signingFixture(t, releaseTrack);
    assert.throws(() => writeUpdateManifest(args, root, { ...env, LICO_UPDATE_OFFLINE_ROOT_KEY: env.LICO_UPDATE_ONLINE_SIGNING_KEY }), /Untrusted/);
    writeUpdateManifest(args, root, env);
    const { signatures, ...body } = JSON.parse(readFileSync(manifest));
    assert.equal(body.releaseTrack, releaseTrack);
    const artifact = body.releases[0].artifacts[0];
    assert.equal(artifact.sha256, `sha256:${createHash("sha256").update(content).digest("hex")}`);
    assert.equal(artifact.size, content.length);
    assert.equal(artifact.url, `https://github.com/LicoLand/LicoUp/releases/download/${args[1]}/${artifact.fileName}`);
    assert.deepEqual(signatures.map((s) => s.keyId), Object.keys(publicKeys));
    for (const { keyId, signature } of signatures) {
      assert.ok(verify(null, Buffer.from(canonicalJson(body)), publicKeys[keyId], Buffer.from(signature, "base64")));
    }
  });

  test(`${releaseTrack} product identity survives macOS and portable packaging`, { skip: process.platform !== "darwin" }, async (t) => {
    const root = sandbox(t);
    const app = path.join(root, "LicoUp.app");
    const helper = macosCustodyHelperPaths(app);
    mkdirSync(path.dirname(helper.executablePath), { recursive: true });
    writeFileSync(helper.executablePath, "fixture");
    const mainInfo = path.join(app, "Contents/Info.plist");
    execFileSync("/usr/bin/plutil", ["-create", "binary1", mainInfo]);
    stampLocalMacosBundle(app, { releaseTrack });
    const identity = clientProductIdentity({ releaseTrack });
    assert.deepEqual(await verifyMacosCustodyHelper(app, { identity, architectures: () => ["arm64"] }), []);
    for (const file of [mainInfo, helper.infoPath]) {
      const plist = JSON.parse(execFileSync("/usr/bin/plutil", ["-convert", "json", "-o", "-", file]));
      assert.equal(plist.CFBundleShortVersionString, identity.productVersion);
      assert.equal(plist.CFBundleVersion, String(identity.buildNumber));
      assert.equal(plist.LicoReleaseTrack, releaseTrack);
    }
    const manifest = portableManifest(root, releaseTrack);
    const record = JSON.parse(readFileSync(manifest));
    for (const [key, value] of Object.entries(identity)) assert.equal(record[key], value);
    assert.throws(() => clientProductIdentity({ releaseTrack: "other" }));
  });

  test(`${releaseTrack} production CLI enforces bundle track and rejects untrusted manifest`, {
    skip: !productionCli ? "No LICOUP_CLI_BIN configured" : false,
  }, (t) => {
    const { root, args, env, manifest } = signingFixture(t, releaseTrack);
    writeUpdateManifest(args, root, env);
    const production = desktopCli(path.join(root, "production"), productionCli, releaseTrack);
    const identity = production("status");
    assert.equal(identity.status, 0, JSON.stringify(identity.body));
    assert.equal(identity.body.runningReleaseTrack, releaseTrack);
    const rejected = production("check", "--manifest-path", manifest);
    assert.equal(rejected.status, 1);
    assert.equal(rejected.body.ok, false);
    assert.equal(rejected.body.error.stage, "stdio_rpc/response");
  });

  test(`${releaseTrack} manifest passes the Rust interop verifier and a tampered digest fails`, {
    skip: !interopPair ? "No test-only interop verifier/signer pair configured" : false,
  }, (t) => {
    const { verifier, document: signers } = interopPair;
    const { root, args, env, manifest } = signingFixture(t, releaseTrack);
    writeUpdateManifest(args, root, env);
    signInteropManifest(manifest, signers);
    const cli = desktopCli(path.join(root, "verifier"), verifier, releaseTrack);
    const check = () => cli("check", "--manifest-path", manifest);
    const { status, body: verified } = check();
    assert.equal(status, 0, JSON.stringify(verified));
    assert.equal(verified.ok, true);
    assert.equal(verified.runningReleaseTrack, releaseTrack);
    assert.equal(verified.targetReleaseTrack, releaseTrack);
    t.diagnostic(`CLI ${releaseTrack}: ${verified.phase}, running ${verified.runningVersion}, ` +
      `available ${verified.availableVersion || "none"}, ${verified.verifiedKeyIds.length} verified keys`);
    assert.deepEqual(verified.verifiedKeyIds, [signers.offlineRootKeyId, signers.onlineSigningKeyId]);
    const document = JSON.parse(readFileSync(manifest));
    document.releases[0].artifacts[0].sha256 = `sha256:${"0".repeat(64)}`;
    writeFileSync(manifest, JSON.stringify(document));
    const tampered = check();
    assert.equal(tampered.status, 1);
    assert.equal(tampered.body.ok, false);
    assert.equal(tampered.body.error.stage, "stdio_rpc/response");
  });
}
