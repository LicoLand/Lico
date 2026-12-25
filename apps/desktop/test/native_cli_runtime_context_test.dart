import 'dart:io';

import 'support/native_launch.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/platform/native_client/agent_service.dart';
import 'package:licoup/src/platform/native_client/native_cli_runtime_context.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

void main() {
  group('NativeCliRuntimeContext', () {
    late List<String> capturedArgs;
    late Map<String, String>? capturedEnv;
    late Directory portableDir;
    late File cliBinary;
    late AgentService service;

    setUp(() async {
      capturedArgs = [];
      capturedEnv = null;
      portableDir = await Directory.systemTemp.createTemp(
        'lico-portable-data-',
      );
      cliBinary = File('${portableDir.path}${Platform.pathSeparator}licoup');
      await cliBinary.writeAsString('');
      service = AgentService(
        dataDirectory: () async => portableDir.path,
        resolveCliBinary: () async => cliBinary,
        runCliExecutable: (executable, args, env) async {
          capturedArgs = nativeCommand(args, dataHome: portableDir.path);
          capturedEnv = env;
          return ProcessResult(0, 0, '{"ok":true, "candidates":[]}', '');
        },
      );
    });

    tearDown(() async {
      if (await portableDir.exists()) {
        await portableDir.delete(recursive: true);
      }
    });

    test('only authorized inputs reach the native environment', () async {
      const allowed = {
        'HOME': '/sandbox',
        'PATH': '/sandbox/bin',
        'LANG': 'C',
        'XDG_CONFIG_HOME': '/sandbox/config',
        'VIRTUAL_AGENT_HOME': '/sandbox/agent',
        'PUB_CACHE': '/sandbox/pub',
      };
      final context = NativeCliRuntimeContext(
        environment: const {
          ...allowed,
          'LICO_HOME': '/other-lico',
          'LICO_PORTABLE_DIR': '/other-portable',
          'LICOUP_HOME': '/other',
          'LICOUP_PORTABLE_DIR': '/legacy',
          'LICO_CLI_BIN': '/other/lico',
          'LICOUP_CLI_BIN': '/other/bin',
          'LICOUP_CLIENT_PID': '0',
          'LICO_DEVICE_KEY_USER_PRESENCE': 'other',
          'LICOUP_DEVICE_KEY_USER_PRESENCE': 'other',
          'UNRELATED': 'other',
        },
        dataDirectory: () async => portableDir.path,
      );
      expect(await context.buildEnvironment(), {
        ...allowed,
        if (Platform.isMacOS) 'LICO_DEVICE_KEY_USER_PRESENCE': 'required',
      });
    });

    for (final mode in [
      ProcessStartMode.normal,
      ProcessStartMode.detachedWithStdio,
    ]) {
      test('native process excludes ambient home in $mode', () async {
        expect(Platform.environment.containsKey('HOME'), isTrue);
        final child = await NativeCliRuntimeContext().startProcess(
          '/bin/sh',
          const ['-c', r'printf "%s" "${HOME+inherited}$1"', 'fixture', 'ok'],
          const {},
          mode: mode,
        );
        await child.stdin.close();
        expect(
          await child.stdout.expand((bytes) => bytes).toList(),
          'ok'.codeUnits,
        );
      }, skip: Platform.isWindows);
    }

    test(
      'argument and test roots are passed but cannot change the locator',
      () async {
        for (final root in [
          PortableDataRoot(launchArguments: ['--data-home', portableDir.path]),
          PortableDataRoot(dataDirectoryOverride: portableDir),
        ]) {
          final context = NativeCliRuntimeContext(
            managedDataHome: root.managedDataHome,
            dataHomeSelection: root.dataHomeSelection,
          );
          expect(await context.launchDataHome(), portableDir.path);
          await expectLater(
            context.buildDataHomeMutationEnvironment(),
            throwsA(isA<LicoClientRpcException>()),
          );
        }
      },
    );

    test('default selection stays unpinned and permits recovery', () async {
      final root = PortableDataRoot(
        environmentOverride: _homeEnvironment(portableDir.path),
      );
      final context = NativeCliRuntimeContext(
        managedDataHome: root.managedDataHome,
        dataHomeSelection: root.dataHomeSelection,
      );
      expect(await context.launchDataHome(), isNull);
      expect(
        await context.buildDataHomeMutationEnvironment(),
        isNot(contains('LICOUP_HOME')),
      );
    });

    test('scanTargets passes a launch root', () async {
      await service.scanTargets();
      expect(capturedArgs, [
        'targets',
        'scan',
        '--include-accessible-environments',
        'true',
        '--include-history-model-catalog',
        'false',
        '--json',
      ]);
      expect(capturedEnv?['LICOUP_HOME'], isNull);
      expect(capturedEnv?['LICOUP_CLIENT_PID'], isNull);
      final parentPath = Platform.environment['PATH']?.trim() ?? '';
      if (parentPath.isNotEmpty && parentPath.length <= 32 * 1024) {
        expect(capturedEnv?['PATH'], parentPath);
      }
      if (Platform.isMacOS) {
        expect(capturedEnv?['LICO_DEVICE_KEY_USER_PRESENCE'], 'required');
      }
    });

    test('addTarget passes a launch root', () async {
      await service.addTarget(target: 'opencode');
      expect(capturedArgs, [
        'targets',
        'add',
        '--target',
        'opencode',
        '--json',
      ]);
      expect(capturedEnv?['LICOUP_HOME'], isNull);
    });

    test('inspectTarget passes a launch root', () async {
      await service.inspectTarget('opencode');
      expect(capturedArgs, [
        'targets',
        'inspect',
        'opencode',
        '--include-accessible-environments',
        'true',
        '--enable-agent-cli-model-lookup',
        'true',
        '--json',
      ]);
      expect(capturedEnv?['LICOUP_HOME'], isNull);
    });

    test('restoreSnapshot passes a launch root', () async {
      await service.restoreSnapshot('snap-1');
      expect(capturedArgs, [
        'system',
        'snapshots',
        'restore',
        'snap-1',
        '--json',
      ]);
      expect(capturedEnv?['LICOUP_HOME'], isNull);
    });

    test('listSnapshots passes a launch root', () async {
      await service.listSnapshots(target: 'opencode');
      expect(capturedArgs, [
        'system',
        'snapshots',
        'list',
        '--target',
        'opencode',
        '--json',
      ]);
      expect(capturedEnv?['LICOUP_HOME'], isNull);
    });

    test('listPairings passes a launch root', () async {
      await service.listPairings(agent: 'codex');
      expect(capturedArgs, [
        'targets',
        'pair',
        'list',
        '--agent',
        'codex',
        '--json',
      ]);
      expect(capturedEnv?['LICOUP_HOME'], isNull);
    });

    test('listSkills passes a launch root', () async {
      await service.listSkills(agent: 'codex');
      expect(capturedArgs, [
        'targets',
        'skills',
        'list',
        '--agent',
        'codex',
        '--json',
      ]);
      expect(capturedEnv?['LICOUP_HOME'], isNull);
    });

    test('without dataDirectory, env does not contain LICOUP_HOME', () async {
      final noDataService = AgentService(
        resolveCliBinary: () async => cliBinary,
        runCliExecutable: (executable, args, env) async {
          capturedArgs = nativeCommand(args);
          capturedEnv = env;
          return ProcessResult(0, 0, '{"ok":true}', '');
        },
      );
      await noDataService.scanTargets();
      expect(capturedEnv?['LICOUP_HOME'], isNull);
      expect(capturedEnv?['LICOUP_CLIENT_PID'], isNull);
      if (Platform.isMacOS) {
        expect(capturedEnv?['LICO_DEVICE_KEY_USER_PRESENCE'], 'required');
      } else {
        expect(capturedEnv?['LICOUP_HOME'], isNull);
        final parentPath = Platform.environment['PATH']?.trim() ?? '';
        if (parentPath.isNotEmpty && parentPath.length <= 32 * 1024) {
          expect(capturedEnv?['PATH'], parentPath);
        }
      }
    });

    test(
      'data-home mutation environment does not resolve the current root',
      () async {
        var resolvedDataDirectory = false;
        final context = NativeCliRuntimeContext(
          environment: const {},
          managedDataHome: false,
          dataHomeSelection: () async {
            resolvedDataDirectory = true;
            throw StateError('the saved data root is unavailable');
          },
        );

        final environment = await context.buildDataHomeMutationEnvironment();

        expect(resolvedDataDirectory, isFalse);
        expect(environment?['LICOUP_HOME'], isNull);
        expect(environment?['LICOUP_CLIENT_PID'], isNull);
      },
    );

    test(
      'an environment-selected root cannot mutate the boot locator',
      () async {
        final context = NativeCliRuntimeContext(
          environment: const {'LICOUP_HOME': '/synthetic/dev'},
        );
        await expectLater(
          context.buildDataHomeMutationEnvironment(),
          throwsA(
            isA<LicoClientRpcException>().having(
              (e) => e.code,
              'code',
              'data_home_environment_override',
            ),
          ),
        );
      },
    );

    test(
      'saved selection is resolved by the child locator, not inherited env',
      () async {
        final saved = Directory('${portableDir.path}/saved-root');
        await saved.create();
        final locator = _dataHomeLocator(portableDir.path);
        await locator.parent.create(recursive: true);
        await locator.writeAsString(saved.path);
        final root = PortableDataRoot(
          environmentOverride: _homeEnvironment(portableDir.path),
        );
        final context = NativeCliRuntimeContext(
          dataHomeSelection: root.dataHomeSelection,
        );

        final environment = await context.buildEnvironment();

        expect(
          (await root.dataHomeSelection()).source,
          DataHomeSelectionSource.saved,
        );
        expect(environment?['LICOUP_HOME'], isNull);
        expect(await context.launchDataHome(), isNull);
        expect(environment?['LICOUP_PORTABLE_DIR'], isNull);
      },
    );

    test(
      'explicit and legacy user selections become the effective root only',
      () async {
        for (final variable in [
          'LICO_HOME',
          'LICOUP_HOME',
          'LICOUP_PORTABLE_DIR',
        ]) {
          final selected = '${portableDir.path}/$variable';
          final environmentOverride = <String, String>{
            ..._homeEnvironment(portableDir.path),
            variable: selected,
          };
          final root = PortableDataRoot(
            environmentOverride: environmentOverride,
          );
          final context = NativeCliRuntimeContext(
            dataHomeSelection: root.dataHomeSelection,
          );

          final environment = await context.buildEnvironment();

          expect((await root.dataHomeSelection()).path, selected);
          expect(environment?['LICOUP_HOME'], isNull);
          expect(await context.launchDataHome(), selected);
          await expectLater(
            context.buildDataHomeMutationEnvironment(),
            throwsA(isA<LicoClientRpcException>()),
          );
          expect(environment?['LICOUP_PORTABLE_DIR'], isNull);
        }
      },
    );
  });

  group('resolveCliBinaryFor', () {
    late Directory bundleDir;
    late File appExecutable;
    late File sidecarBinary;

    setUp(() async {
      bundleDir = await Directory.systemTemp.createTemp('lico-cli-resolve-');
      appExecutable = File('${bundleDir.path}/lico');
      sidecarBinary = File('${bundleDir.path}/lico');
    });

    tearDown(() async {
      if (await bundleDir.exists()) {
        await bundleDir.delete(recursive: true);
      }
    });

    test(
      'resolves the delivered lico binary before licoup fallback, never the client',
      () async {
        await appExecutable.writeAsString('app');
        await sidecarBinary.writeAsString('cli');
        final artifactsDir = await Directory.systemTemp.createTemp(
          'lico-artifacts-',
        );
        addTearDown(() => artifactsDir.delete(recursive: true));
        final legacyDelivered = File('${artifactsDir.path}/licoup');
        await legacyDelivered.writeAsString('legacy-cli');
        final fallbackResolved = await NativeCliRuntimeContext()
            .resolveCliBinaryFor(
              executablePath: appExecutable.path,
              environment: {'LICO_CLI_ARTIFACTS_DIR': artifactsDir.path},
              workingDirectory: bundleDir.path,
            );
        expect(
          fallbackResolved?.path,
          await legacyDelivered.resolveSymbolicLinks(),
        );

        final delivered = File('${artifactsDir.path}/lico');
        await delivered.writeAsString('cli');
        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: appExecutable.path,
          environment: {'LICO_CLI_ARTIFACTS_DIR': artifactsDir.path},
          workingDirectory: bundleDir.path,
        );
        expect(resolved?.path, await delivered.resolveSymbolicLinks());
        expect(sidecarBinary.existsSync(), isTrue);
      },
    );

    test(
      'returns null when the only sibling binary is the client itself',
      () async {
        await appExecutable.writeAsString('app');
        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: appExecutable.path,
          environment: const {},
          workingDirectory: bundleDir.path,
        );
        expect(resolved, isNull);
      },
    );

    test(
      'explicit LICO_CLI_BIN outranks LICOUP_CLI_BIN and legacy override in development',
      () async {
        final licoCli = await File('${bundleDir.path}/explicit-lico').create();
        final cli = await File('${bundleDir.path}/explicit').create();
        final legacy = await File('${bundleDir.path}/legacy').create();
        final resolvedPrimary = await NativeCliRuntimeContext()
            .resolveCliBinaryFor(
              executablePath: appExecutable.path,
              environment: {
                'LICO_CLI_BIN': licoCli.path,
                'LICOUP_CLI_BIN': cli.path,
                'LICO_CLIENT_PATH': legacy.path,
              },
              workingDirectory: bundleDir.path,
            );
        expect(resolvedPrimary?.path, await licoCli.resolveSymbolicLinks());

        final resolvedFallback = await NativeCliRuntimeContext()
            .resolveCliBinaryFor(
              executablePath: appExecutable.path,
              environment: {
                'LICOUP_CLI_BIN': cli.path,
                'LICO_CLIENT_PATH': legacy.path,
              },
              workingDirectory: bundleDir.path,
            );
        expect(resolvedFallback?.path, await cli.resolveSymbolicLinks());
      },
    );

    test('ignores LICO_CLIENT_PATH pointing at the client itself', () async {
      await appExecutable.writeAsString('app');
      final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
        executablePath: appExecutable.path,
        environment: {'LICO_CLIENT_PATH': appExecutable.path},
        workingDirectory: bundleDir.path,
      );
      expect(resolved, isNull);
    });

    test(
      'installed app requires its custody helper without developer fallback',
      () async {
        final macos = Directory('${bundleDir.path}/Lico.app/Contents/MacOS');
        await macos.create(recursive: true);
        final app = File('${macos.path}/Lico');
        await app.writeAsString('app');
        await sidecarBinary.writeAsString('external-cli');
        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: app.path,
          environment: {'LICO_CLIENT_PATH': sidecarBinary.path},
          workingDirectory: bundleDir.path,
        );
        expect(resolved, isNull);
      },
    );

    test(
      'installed app rejects a custody helper symlink outside its bundle',
      () async {
        final macos = Directory('${bundleDir.path}/Lico.app/Contents/MacOS');
        await macos.create(recursive: true);
        final app = File('${macos.path}/Lico');
        await app.writeAsString('app');
        await sidecarBinary.writeAsString('external-cli');
        final helper = Link(
          '${macos.parent.path}/Helpers/LicoCustody.app/Contents/MacOS/lico',
        );
        await helper.parent.create(recursive: true);
        await helper.create(sidecarBinary.path);
        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: app.path,
          environment: const {},
          workingDirectory: bundleDir.path,
        );
        expect(resolved, isNull);
      },
      skip: Platform.isWindows,
    );

    test(
      'installed app bundle prefers LicoCustody.app/lico with LicoUpCustody.app fallback and ignores delivered-artifact sidecars',
      () async {
        final appRoot = await Directory.systemTemp.createTemp('lico-app-');
        addTearDown(() => appRoot.delete(recursive: true));
        final macos = Directory('${appRoot.path}/Lico.app/Contents/MacOS');
        await macos.create(recursive: true);
        final appExecutable = File('${macos.path}/Lico');
        final legacyBundledCli = File(
          '${macos.parent.path}/Helpers/LicoUpCustody.app/Contents/MacOS/licoup',
        );
        await legacyBundledCli.parent.create(recursive: true);
        final artifactsDir = await Directory.systemTemp.createTemp(
          'lico-artifacts-',
        );
        addTearDown(() => artifactsDir.delete(recursive: true));
        final deliveredCli = File('${artifactsDir.path}/lico');
        await deliveredCli.parent.create(recursive: true);
        await appExecutable.writeAsString('app');
        await legacyBundledCli.writeAsString('legacy-bundled');
        await deliveredCli.writeAsString('delivered-cli');

        final legacyResolved = await NativeCliRuntimeContext()
            .resolveCliBinaryFor(
              executablePath: appExecutable.path,
              environment: {'LICO_CLI_ARTIFACTS_DIR': artifactsDir.path},
              workingDirectory: artifactsDir.path,
            );
        expect(
          legacyResolved?.path,
          await legacyBundledCli.resolveSymbolicLinks(),
        );

        final bundledCli = File(
          '${macos.parent.path}/Helpers/LicoCustody.app/Contents/MacOS/lico',
        );
        await bundledCli.parent.create(recursive: true);
        await bundledCli.writeAsString('bundled');
        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: appExecutable.path,
          environment: {'LICO_CLI_ARTIFACTS_DIR': artifactsDir.path},
          workingDirectory: artifactsDir.path,
        );
        expect(resolved?.path, await bundledCli.resolveSymbolicLinks());
      },
    );

    test(
      'installed app bundle ignores external LICO_CLI_BIN and LICO_CLIENT_PATH overrides',
      () async {
        final appRoot = await Directory.systemTemp.createTemp('lico-app-');
        addTearDown(() => appRoot.delete(recursive: true));
        final macos = Directory('${appRoot.path}/Lico.app/Contents/MacOS');
        await macos.create(recursive: true);
        final appExecutable = File('${macos.path}/Lico');
        final bundledCli = File(
          '${macos.parent.path}/Helpers/LicoCustody.app/Contents/MacOS/lico',
        );
        await bundledCli.parent.create(recursive: true);
        final externalDir = await Directory.systemTemp.createTemp(
          'lico-external-cli-',
        );
        addTearDown(() => externalDir.delete(recursive: true));
        final externalCli = File('${externalDir.path}/lico');
        await appExecutable.writeAsString('app');
        await bundledCli.writeAsString('bundled');
        await externalCli.writeAsString('external');

        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: appExecutable.path,
          environment: {
            'LICO_CLI_BIN': externalCli.path,
            'LICOUP_CLI_BIN': externalCli.path,
            'LICO_CLIENT_PATH': externalCli.path,
          },
          workingDirectory: externalDir.path,
        );

        expect(resolved?.path, await bundledCli.resolveSymbolicLinks());
      },
    );

    test(
      'windows and linux bundles resolve helpers/lico beside the client before helpers/licoup',
      () async {
        final helpers = Directory('${bundleDir.path}/helpers');
        await helpers.create(recursive: true);
        final suffix = Platform.isWindows ? '.exe' : '';
        final legacyCli = File('${helpers.path}/licoup$suffix');
        await legacyCli.writeAsString('legacy-cli');
        await appExecutable.writeAsString('app');

        final fallback = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: appExecutable.path,
          environment: const {},
          workingDirectory: bundleDir.path,
        );
        expect(fallback?.path, await legacyCli.resolveSymbolicLinks());

        final bundledCli = File('${helpers.path}/lico$suffix');
        await bundledCli.writeAsString('cli');
        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: appExecutable.path,
          environment: const {},
          workingDirectory: bundleDir.path,
        );

        expect(resolved?.path, await bundledCli.resolveSymbolicLinks());
      },
    );

    test(
      'bundled helpers sidecar outranks LICO_CLI_BIN and artifact overlays',
      () async {
        final helpers = Directory('${bundleDir.path}/helpers');
        await helpers.create(recursive: true);
        final bundledCli = File(
          '${helpers.path}/lico${Platform.isWindows ? '.exe' : ''}',
        );
        await bundledCli.writeAsString('cli');
        await appExecutable.writeAsString('app');
        final artifactsDir = await Directory.systemTemp.createTemp(
          'lico-artifacts-',
        );
        addTearDown(() => artifactsDir.delete(recursive: true));
        final delivered = File('${artifactsDir.path}/lico');
        await delivered.writeAsString('delivered-cli');

        final resolved = await NativeCliRuntimeContext().resolveCliBinaryFor(
          executablePath: appExecutable.path,
          environment: {
            'LICO_CLI_BIN': delivered.path,
            'LICOUP_CLI_BIN': delivered.path,
            'LICO_CLIENT_PATH': delivered.path,
            'LICO_CLI_ARTIFACTS_DIR': artifactsDir.path,
          },
          workingDirectory: bundleDir.path,
        );

        expect(resolved?.path, await bundledCli.resolveSymbolicLinks());
      },
    );
  });
}

Map<String, String> _homeEnvironment(String home) => <String, String>{
  'HOME': home,
  'USERPROFILE': home,
  'APPDATA': p.join(home, 'AppData', 'Roaming'),
};

File _dataHomeLocator(String home) {
  if (Platform.isMacOS) {
    return File(
      p.join(home, 'Library', 'Application Support', 'LicoUp', 'data-home'),
    );
  }
  if (Platform.isWindows) {
    return File(p.join(home, 'AppData', 'Roaming', 'LicoUp', 'data-home'));
  }
  return File(p.join(home, '.config', 'licoup', 'data-home'));
}
