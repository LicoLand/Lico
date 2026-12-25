import { chmodSync, mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

export function createDesktopTestHomes(home) {
  chmodSync(home, 0o700);
  const env = { HOME: home, USERPROFILE: home };
  const dataHome = join(home, "data");
  mkdirSync(dataHome, { mode: 0o700 });
  chmodSync(dataHome, 0o700);
  for (const key of [
    "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME",
    "VIRTUAL_AGENT_HOME", "APPDATA", "LOCALAPPDATA",
  ]) {
    env[key] = join(home, key);
    mkdirSync(env[key], { mode: 0o700 });
    chmodSync(env[key], 0o700);
  }
  return { env, dataHome };
}

export function cliPrefix(dataHome) {
  return ["--data-home", dataHome, "--owner-pid", String(process.pid)];
}

export function withDesktopTestEnvironment(parent, runSync) {
  const home = mkdtempSync(join(tmpdir(), "licoup-test-"));
  try {
    const { env, dataHome } = createDesktopTestHomes(home);
    for (const key of [
      "PATH", "PATHEXT", "SystemRoot", "ComSpec", "WINDIR", "ProgramFiles",
      "LANG", "LC_ALL", "LC_CTYPE", "TZ", "TMPDIR", "TEMP", "TMP",
      "CI", "FLUTTER_ROOT", "DART_SDK", "PUB_CACHE", "DEVELOPER_DIR",
      "JAVA_HOME", "ANDROID_HOME", "ANDROID_SDK_ROOT", "FLUTTER_SUPPRESS_ANALYTICS",
      "RUSTUP_HOME", "RUSTUP_TOOLCHAIN", "LICO_CLI_BIN", "LICOUP_CLI_BIN",
      "LICO_DEBUG", "LICO_DEVICE_KEY_USER_PRESENCE",
    ]) {
      if (parent[key]) env[key] = parent[key];
    }
    // Flutter must resolve packages against the cache used by pub get.
    if (!env.PUB_CACHE) {
      if (process.platform === "win32" && parent.LOCALAPPDATA) {
        env.PUB_CACHE = join(parent.LOCALAPPDATA, "Pub", "Cache");
      } else if (parent.HOME) {
        env.PUB_CACHE = join(parent.HOME, ".pub-cache");
      }
    }
    if (!env.RUSTUP_HOME && parent.HOME) {
      env.RUSTUP_HOME = join(parent.HOME, ".rustup");
    }
    return runSync(env, dataHome);
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
}
