import { accessSync, chmodSync, constants, copyFileSync, existsSync, lstatSync, mkdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { spawnSync } from "node:child_process";
import os from "node:os";
import path from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { macosCustodyHelperPaths, stampLocalMacosBundle } from "./package-client/macos/metadata.mjs";

const desktopRoot = fileURLToPath(new URL("../", import.meta.url));
const repoRoot = path.resolve(desktopRoot, "../..");

function canonical(file) {
  if (existsSync(file)) return realpathSync(file);
  return path.join(canonical(path.dirname(file)), path.basename(file));
}

export function developmentHome(
  home = os.homedir(),
  requested = process.env.LICO_HOME || process.env.LICOUP_HOME,
) {
  const explicit = requested?.trim();
  if (!explicit) return undefined;
  const directory = path.resolve(explicit);
  const actual = canonical(directory);
  const userHome = canonical(home);
  const entry = lstatSync(directory, { throwIfNoEntry: false });
  if (actual === path.parse(actual).root || actual === userHome ||
      userHome.startsWith(actual + path.sep) || actual === canonical(os.tmpdir()) ||
      (entry && (!entry.isDirectory() || (process.getuid && entry.uid !== process.getuid())))) {
    throw new Error("Choose a dedicated data directory, not a system directory or symbolic link.");
  }
  mkdirSync(directory, { recursive: true, mode: 0o700 });
  chmodSync(directory, 0o700);
  return directory;
}

export function macosLaunchOptions(args, environment = process.env, home = os.homedir()) {
  const { values } = parseArgs({ args, options: { "data-home": { type: "string" } } });
  const flag = values["data-home"];
  if (flag !== undefined && !flag.trim()) throw new Error("--data-home requires a directory");
  const directory = developmentHome(
    home,
    flag ?? (
      environment.LICO_HOME?.trim() ||
      environment.LICO_PORTABLE_DIR?.trim() ||
      environment.LICOUP_HOME?.trim() ||
      environment.LICOUP_PORTABLE_DIR ||
      ""
    ),
  );
  const env = { ...environment };
  delete env.LICO_HOME;
  delete env.LICO_PORTABLE_DIR;
  delete env.LICOUP_HOME;
  delete env.LICOUP_PORTABLE_DIR;
  delete env.LICO_CLIENT_PID;
  delete env.LICOUP_CLIENT_PID;
  const openArgs = directory ? ["--args", "--data-home", directory] : [];
  return { env, openArgs };
}

function run(command, args, options) {
  const result = spawnSync(command, args, { stdio: "inherit", ...options });
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(" ")} failed`);
  }
}

function executableStat(file) {
  const stat = statSync(file, { throwIfNoEntry: false });
  if (stat?.isFile()) {
    try { accessSync(file, constants.X_OK); return stat; } catch (error) {
      if (error.code !== "EACCES" && error.code !== "ENOENT") throw error;
    }
  }
}

export function resolveLocalCliBinary(env = process.env, options = {}) {
  const explicit = (env.LICO_CLI_BIN || env.LICOUP_CLI_BIN || env.LICO_CLIENT_PATH || "").trim();
  if (explicit) {
    const resolved = path.resolve(explicit);
    if (!existsSync(resolved)) throw new Error(`Explicit CLI binary does not exist: ${resolved}`);
    return resolved;
  }

  const root = options.repoRoot ?? repoRoot;
  const stagedArch = (options.arch ?? process.arch) === "x64" ? "macos-x64" : "macos-arm64";
  const suffix = process.platform === "win32" ? ".exe" : "";
  const primaryExe = `lico${suffix}`;
  const binNames = [primaryExe, `licoup${suffix}`];
  const stagedDir = path.join(root, "build/native-artifacts", options.stagedTarget ?? stagedArch);
  const defaultSibling = existsSync(path.join(root, "../Lico-CLI/Cargo.toml"))
    ? path.join(root, "../Lico-CLI")
    : path.join(root, "../LicoUp-CLI");
  const siblingRepo = path.resolve(
    options.siblingRepo ?? (env.LICO_CLI_REPO || env.LICOUP_CLI_REPO || defaultSibling),
  );
  const siblingManifest = path.join(siblingRepo, "Cargo.toml");
  let targets = [
    path.join(siblingRepo, "build/crates/lico/target"),
    path.join(siblingRepo, "build/crates/licoup/target"),
    path.join(siblingRepo, "target"),
  ];
  if (env.CARGO_TARGET_DIR) targets = [path.resolve(siblingRepo, env.CARGO_TARGET_DIR)];
  else if (existsSync(siblingManifest)) {
    // Cargo resolves includes, environment overrides and config-relative paths.
    const metadata = spawnSync("cargo", ["metadata", "--offline", "--locked", "--no-deps", "--format-version", "1"], {
      cwd: siblingRepo, env, encoding: "utf8", maxBuffer: 16 * 1024 * 1024,
    });
    if (!metadata.error && metadata.status === 0) targets = [JSON.parse(metadata.stdout).target_directory];
  }
  const candidates = targets.flatMap(dir =>
    ["release", "debug"].flatMap(profile => binNames.map(exe => path.join(dir, profile, exe))),
  );
  const newest = candidates
    .map(file => ({ file, stat: executableStat(file) }))
    .filter(({ stat }) => stat)
    .sort((a, b) => b.stat.mtimeMs - a.stat.mtimeMs)[0];
  const newestStaged = binNames
    .map(exe => path.join(stagedDir, exe))
    .map(file => ({ file, stat: executableStat(file) }))
    .filter(({ stat }) => stat)
    .sort((a, b) => b.stat.mtimeMs - a.stat.mtimeMs)[0];
  if (newest && (!newestStaged || newest.stat.mtimeMs >= newestStaged.stat.mtimeMs)) return newest.file;
  if (newestStaged) return newestStaged.file;

  if (existsSync(siblingManifest)) {
    const cargoPackage = resolveCliCargoPackage(siblingRepo);
    const build = spawnSync("cargo", ["build", "-p", cargoPackage, "--bin", "lico"], { cwd: siblingRepo, env, stdio: ["ignore", 2, 2] });
    if (build.error?.code !== "ENOENT") {
      if (build.error || build.status !== 0) throw build.error ?? new Error(`cargo build -p ${cargoPackage} --bin lico failed (exit ${build.status ?? build.signal})`);
      const built = targets
        .flatMap(dir => ["release", "debug"].map(profile => path.join(dir, profile, primaryExe)))
        .find(executableStat);
      if (built) return built;
      throw new Error(`cargo build succeeded without producing ${primaryExe} in ${targets.join(", ")}`);
    }
  }

  const fromPath = binNames
    .flatMap(exe => (env.PATH ?? "").split(path.delimiter).filter(Boolean).map(dir => path.resolve(dir, exe)))
    .find(executableStat);
  if (fromPath) return fromPath;

  throw new Error(
    "Unable to locate local `lico` CLI binary. Run npm run client:stage:cli, set LICO_CLI_BIN, or build ../Lico-CLI."
  );
}

export function resolveCliCargoPackage(repo) {
  if (existsSync(path.join(repo, "crates", "lico", "Cargo.toml"))) return "lico";
  if (existsSync(path.join(repo, "crates", "licoup", "Cargo.toml"))) return "licoup";
  const rootManifest = path.join(repo, "Cargo.toml");
  if (existsSync(rootManifest)) {
    const text = readFileSync(rootManifest, "utf8");
    const match = text.match(/^\s*name\s*=\s*"([^"]+)"/m);
    if (match?.[1] === "licoup") return "licoup";
  }
  return "lico";
}

function stageLocalCliSidecar(cliBin) {
  const arch = process.arch === "x64" ? "macos-x64" : "macos-arm64";
  const stagingDir = path.join(repoRoot, "build/native-artifacts", arch);
  mkdirSync(stagingDir, { recursive: true });
  const staged = path.join(stagingDir, "lico");
  // The resolver may return the staged artifact itself; copying a file onto
  // itself truncates it, so skip the copy when both paths are identical.
  if (canonical(cliBin) !== canonical(staged)) {
    copyFileSync(cliBin, staged);
  }
  chmodSync(staged, 0o755);
  return stagingDir;
}

function main() {
  if (process.platform !== "darwin") {
    throw new Error("Use this development command on macOS.");
  }
  const { env, openArgs } = macosLaunchOptions(process.argv.slice(2));
  const mode = process.env.LICOUP_BUILD_MODE === "debug" ? "Debug" : "Release";
  const buildFlag = mode === "Debug" ? "--debug" : "--release";
  const cliBin = resolveLocalCliBinary(env);
  env.LICO_CLI_ARTIFACTS_DIR = stageLocalCliSidecar(cliBin);

  run("flutter", ["build", "macos", buildFlag], { cwd: desktopRoot, env });
  const app = path.join(desktopRoot, `build/macos/Build/Products/${mode}/Lico.app`);
  stampLocalMacosBundle(app);
  run("/usr/bin/codesign", ["--force", "--sign", "-", macosCustodyHelperPaths(app).appPath], { env });
  run("/usr/bin/codesign", ["--force", "--sign", "-", "--preserve-metadata=entitlements,flags", app], { env });
  run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app], { env });
  run("open", ["-n", app, ...openArgs], { cwd: desktopRoot, env });
}

if (fileURLToPath(import.meta.url) === path.resolve(process.argv[1] || "")) {
  try {
    if (process.argv[2] === "--resolve-only") {
      console.log(resolveLocalCliBinary(process.env, { stagedTarget: process.argv[3] }));
    } else main();
  } catch (error) {
    console.error(error instanceof Error ? error.message : error);
    process.exitCode = 1;
  }
}
