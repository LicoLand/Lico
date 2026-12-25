import { withDesktopTestEnvironment } from "./desktop-test-environment.mjs";
import { packageClientRuntime } from "./package-client/cli-policy.mjs";
import { runFlutterProcess, runPackageProcess } from "./package-client/process-runner.mjs";

withDesktopTestEnvironment(process.env, (env, dataHome) => {
  const options = { env, stdio: "inherit", stage: "desktop-tests" };
  const args = process.argv.slice(2);
  if (args[0] === "--node-tests") {
    return runPackageProcess(process.execPath, ["--test", ...args.slice(1)], options);
  }
  runFlutterProcess(["test", `--dart-define=LICO_TEST_DATA_HOME=${dataHome}`, ...args], {
    ...options,
    cwd: packageClientRuntime.flutterClientRoot,
  });
});
