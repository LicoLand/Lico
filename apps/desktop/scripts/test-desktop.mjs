import { chmodSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { runFlutterProcess } from "./package-client/process-runner.mjs";

const home = mkdtempSync(join(tmpdir(), "licoup-test-"));
try {
  chmodSync(home, 0o700);
  runFlutterProcess(["test", ...process.argv.slice(2)], {
    cwd: fileURLToPath(new URL("../", import.meta.url)),
    env: { ...process.env, LICOUP_HOME: home },
    stdio: "inherit",
    stage: "desktop-tests",
  });
} finally {
  rmSync(home, { recursive: true, force: true });
}
