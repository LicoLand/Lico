import 'dart:convert';
import 'dart:io';

import 'package:licoup/src/platform/storage/portable_data_root.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('launch root outranks aliases and is managed without a locator', () {
    final root = PortableDataRoot(
      launchArguments: const ['--data-home', 'chosen home'],
      environmentOverride: const {
        'LICOUP_HOME': 'ignored',
        'LICOUP_PORTABLE_DIR': 'legacy',
      },
    );
    expect(root.managedDataHome, isTrue);
    return expectLater(
      root.dataHomeSelection(),
      completion(
        isA<DataHomeSelection>()
            .having((value) => value.path, 'path', p.absolute('chosen home'))
            .having(
              (value) => value.source,
              'source',
              DataHomeSelectionSource.launchArgument,
            ),
      ),
    );
  });

  test('invalid launch arguments never fall back to the saved root', () {
    for (final arguments in [
      ['--data-home'],
      ['--data-home='],
      ['--data-home', 'a', '--data-home', 'b'],
    ]) {
      expect(
        () => PortableDataRoot(launchArguments: arguments),
        throwsFormatException,
      );
    }
  });
  test(
    'creates and reuses the workspace manifest in override directory',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lico-workspace-override-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final portableData = PortableDataRoot(dataDirectoryOverride: directory);
      final manifest = await portableData.loadWorkspaceManifest();

      final manifestFile = File('${directory.path}/.licoup-workspace.json');
      expect(manifestFile.exists(), completion(isTrue));
      expect(
        manifest.schemaVersion,
        ClientWorkspaceManifest.currentSchemaVersion,
      );
      expect(manifest.appId, ClientWorkspaceManifest.licoUpAppId);
      expect(manifest.workspaceId, isNotEmpty);

      final refreshed = await portableData.loadWorkspaceManifest();
      expect(refreshed.schemaVersion, manifest.schemaVersion);
      expect(refreshed.appId, manifest.appId);
      expect(refreshed.workspaceId, manifest.workspaceId);
      expect(refreshed.updatedAt, manifest.updatedAt);
    },
  );

  test(
    'rejects a malformed manifest without replacing durable state',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lico-workspace-corrupt-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final manifestFile = File('${directory.path}/.licoup-workspace.json');
      await manifestFile.writeAsString('{not-json', flush: true);

      final portableData = PortableDataRoot(dataDirectoryOverride: directory);
      await expectLater(
        portableData.loadWorkspaceManifest(),
        throwsA(isA<StateError>()),
      );
      final entries = await directory.list().map((e) => e.path).toList();
      expect(entries.any((entry) => entry.contains('.corrupt.')), isFalse);
      expect(manifestFile.exists(), completion(isTrue));
      expect(await manifestFile.readAsString(), '{not-json');
    },
  );

  test('throws when workspace manifest app id is incompatible', () async {
    final directory = await Directory.systemTemp.createTemp(
      'lico-workspace-bad-app-id-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final manifestFile = File('${directory.path}/.licoup-workspace.json');
    await manifestFile.writeAsString(
      jsonEncode({
        'schemaVersion': 1,
        'appId': 'wrong-client',
        'workspaceId': 'workspace-id',
        'createdAt': DateTime(2020).toUtc().toIso8601String(),
        'updatedAt': DateTime(2020).toUtc().toIso8601String(),
      }),
    );

    final portableData = PortableDataRoot(dataDirectoryOverride: directory);
    await expectLater(
      portableData.loadWorkspaceManifest(),
      throwsA(isA<StateError>()),
    );
  });

  test('throws when workspace schema version is incompatible', () async {
    final directory = await Directory.systemTemp.createTemp(
      'lico-workspace-bad-schema-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final manifestFile = File('${directory.path}/.licoup-workspace.json');
    await manifestFile.writeAsString(
      jsonEncode({
        'schemaVersion': 999,
        'appId': ClientWorkspaceManifest.licoUpAppId,
        'workspaceId': 'workspace-id',
        'createdAt': DateTime(2020).toUtc().toIso8601String(),
        'updatedAt': DateTime(2020).toUtc().toIso8601String(),
      }),
    );

    final portableData = PortableDataRoot(dataDirectoryOverride: directory);
    await expectLater(
      portableData.loadWorkspaceManifest(),
      throwsA(isA<StateError>()),
    );
  });

  test('throws when workspace id is empty', () async {
    final directory = await Directory.systemTemp.createTemp(
      'lico-workspace-empty-id-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final manifestFile = File('${directory.path}/.licoup-workspace.json');
    await manifestFile.writeAsString(
      jsonEncode({
        'schemaVersion': 1,
        'appId': ClientWorkspaceManifest.licoUpAppId,
        'workspaceId': '',
        'createdAt': DateTime(2020).toUtc().toIso8601String(),
        'updatedAt': DateTime(2020).toUtc().toIso8601String(),
      }),
    );

    final portableData = PortableDataRoot(dataDirectoryOverride: directory);
    await expectLater(
      portableData.loadWorkspaceManifest(),
      throwsA(isA<StateError>()),
    );
  });

  test('resolves the home dot-directory namespace once', () async {
    final home = await Directory.systemTemp.createTemp('licoup-home-');
    addTearDown(() => home.delete(recursive: true));
    final portableData = PortableDataRoot(
      environmentOverride: {'HOME': home.path},
    );
    final first = await portableData.dataDirectory();
    final second = await portableData.dataDirectory();

    expect(first.path, second.path);
    expect(first.path, p.join(home.path, '.lico'));
    expect(
      await File('${first.path}/.licoup-workspace.json').exists(),
      isFalse,
    );
  });

  test('resolves Windows home from HOMEDRIVE and HOMEPATH', () async {
    const drive = 'C:';
    const path = r'\Users\Fixture';
    final portableData = PortableDataRoot(
      environmentOverride: {'HOMEDRIVE': drive, 'HOMEPATH': path},
    );

    final selection = await portableData.dataHomeSelection();

    expect(selection.path, p.normalize(p.join('$drive$path', '.lico')));
    expect(selection.source, DataHomeSelectionSource.defaultHome);
  }, skip: !Platform.isWindows);

  test('first launch creates only the canonical client state root', () async {
    final directory = await Directory.systemTemp.createTemp(
      'lico-state-root-reset-',
    );
    addTearDown(() => directory.delete(recursive: true));

    final portableData = PortableDataRoot(dataDirectoryOverride: directory);
    final clientState = await portableData.clientDirectory();
    final topLevelEntries = await directory
        .list()
        .map((entry) => p.basename(entry.path))
        .toSet();

    expect(clientState.path, p.join(directory.path, 'client-state'));
    expect(await clientState.list().isEmpty, isTrue);
    expect(topLevelEntries, {'client-state'});
  });

  test('bundled desktop honors new home before the published alias', () async {
    final home = await Directory.systemTemp.createTemp('licoup-mac-home-');
    final envDirectory = await Directory.systemTemp.createTemp(
      'lico-env-portable-',
    );
    final newRoot = await Directory.systemTemp.createTemp('lico-new-home-');
    addTearDown(() => home.delete(recursive: true));
    addTearDown(() => envDirectory.delete(recursive: true));
    addTearDown(() => newRoot.delete(recursive: true));

    final portableData = PortableDataRoot(
      environmentOverride: {
        'LICO_HOME': newRoot.path,
        'LICOUP_HOME': envDirectory.path,
        'LICOUP_PORTABLE_DIR': envDirectory.path,
        'HOME': home.path,
      },
    );

    final resolved = await portableData.dataDirectory();

    expect(resolved.path, newRoot.path);
    expect(resolved.path, isNot(envDirectory.path));
    expect(
      await File('${resolved.path}/.licoup-workspace.json').exists(),
      isFalse,
    );
  });

  test(
    'relative environment roots resolve against the process directory',
    () async {
      for (final (variable, source) in [
        ('LICO_HOME', DataHomeSelectionSource.explicitEnvironment),
        ('LICO_PORTABLE_DIR', DataHomeSelectionSource.legacyEnvironment),
        ('LICOUP_HOME', DataHomeSelectionSource.explicitEnvironment),
        ('LICOUP_PORTABLE_DIR', DataHomeSelectionSource.legacyEnvironment),
      ]) {
        final selection = await PortableDataRoot(
          environmentOverride: {variable: 'relative/licoup-data'},
        ).dataHomeSelection();

        expect(selection.path, p.normalize(p.absolute('relative/licoup-data')));
        expect(selection.source, source);
      }
    },
  );

  test(
    'desktop reads a saved root when environment selection is absent',
    () async {
      final home = await Directory.systemTemp.createTemp('licoup-saved-home-');
      final savedRoot = await Directory.systemTemp.createTemp(
        'licoup-saved-root-',
      );
      addTearDown(() => home.delete(recursive: true));
      addTearDown(() => savedRoot.delete(recursive: true));
      final locatorDirectory = _locatorDirectory(home.path);
      await locatorDirectory.create(recursive: true);
      await File(
        p.join(locatorDirectory.path, 'data-home'),
      ).writeAsString('${savedRoot.path}\n', flush: true);
      final portableData = PortableDataRoot(
        environmentOverride: {'HOME': home.path},
      );

      final selection = await portableData.dataHomeSelection();

      expect(selection.path, savedRoot.path);
      expect(selection.source, DataHomeSelectionSource.saved);
      expect((await portableData.dataDirectory()).path, savedRoot.path);
    },
  );

  test(
    'desktop prefers Lico saved-root locator while preserving LicoUp locator fallback',
    () async {
      final home = await Directory.systemTemp.createTemp('lico-saved-home-');
      final legacySaved = await Directory.systemTemp.createTemp(
        'licoup-saved-root-',
      );
      final licoSaved = await Directory.systemTemp.createTemp(
        'lico-saved-root-',
      );
      addTearDown(() => home.delete(recursive: true));
      addTearDown(() => legacySaved.delete(recursive: true));
      addTearDown(() => licoSaved.delete(recursive: true));

      final legacyLocatorDir = _locatorDirectory(home.path);
      await legacyLocatorDir.create(recursive: true);
      await File(
        p.join(legacyLocatorDir.path, 'data-home'),
      ).writeAsString('${legacySaved.path}\n', flush: true);

      final fallbackRoot = PortableDataRoot(
        environmentOverride: {'HOME': home.path},
      );
      expect((await fallbackRoot.dataHomeSelection()).path, legacySaved.path);

      final primaryLocatorDir = _primaryLocatorDirectory(home.path);
      await primaryLocatorDir.create(recursive: true);
      await File(
        p.join(primaryLocatorDir.path, 'data-home'),
      ).writeAsString('${licoSaved.path}\n', flush: true);

      final primaryRoot = PortableDataRoot(
        environmentOverride: {'HOME': home.path},
      );
      expect((await primaryRoot.dataHomeSelection()).path, licoSaved.path);
    },
  );

  test(
    'empty Windows APPDATA uses the home-based locator directory',
    () async {
      final home = await Directory.systemTemp.createTemp(
        'licoup-appdata-fallback-home-',
      );
      final savedRoot = await Directory.systemTemp.createTemp(
        'licoup-appdata-fallback-root-',
      );
      addTearDown(() => home.delete(recursive: true));
      addTearDown(() => savedRoot.delete(recursive: true));
      final locatorDirectory = Directory(
        p.join(home.path, 'AppData', 'Roaming', 'LicoUp'),
      );
      await locatorDirectory.create(recursive: true);
      await File(
        p.join(locatorDirectory.path, 'data-home'),
      ).writeAsString('${savedRoot.path}\n', flush: true);

      final selection = await PortableDataRoot(
        environmentOverride: {'HOME': home.path, 'APPDATA': '  '},
      ).dataHomeSelection();

      expect(selection.path, savedRoot.path);
      expect(selection.source, DataHomeSelectionSource.saved);
    },
    skip: !Platform.isWindows,
  );

  test('saved-root locator uses the native 32 KiB read bound', () async {
    final home = await Directory.systemTemp.createTemp('licoup-bounded-home-');
    addTearDown(() => home.delete(recursive: true));
    final locatorDirectory = _primaryLocatorDirectory(home.path);
    await locatorDirectory.create(recursive: true);
    final locator = File(p.join(locatorDirectory.path, 'data-home'));
    final atLimit = '/${'x' * (32 * 1024 - 1)}';
    await locator.writeAsString(atLimit, flush: true);

    final accepted = await PortableDataRoot(
      environmentOverride: {'HOME': home.path},
    ).dataHomeSelection();
    expect(accepted.path, atLimit);
    expect(accepted.source, DataHomeSelectionSource.saved);

    await locator.writeAsString('${atLimit}x', flush: true);
    await expectLater(
      PortableDataRoot(
        environmentOverride: {'HOME': home.path},
      ).dataHomeSelection(),
      throwsA(isA<FormatException>()),
    );
  });

  test('published root alias remains available below LICOUP_HOME', () async {
    final home = await Directory.systemTemp.createTemp('licoup-alias-home-');
    final aliasRoot = await Directory.systemTemp.createTemp(
      'licoup-alias-root-',
    );
    addTearDown(() => home.delete(recursive: true));
    addTearDown(() => aliasRoot.delete(recursive: true));
    final portableData = PortableDataRoot(
      environmentOverride: {
        'HOME': home.path,
        'LICOUP_PORTABLE_DIR': aliasRoot.path,
      },
    );

    final selection = await portableData.dataHomeSelection();

    expect(selection.path, aliasRoot.path);
    expect(selection.source, DataHomeSelectionSource.legacyEnvironment);
  });

  test(
    'missing saved root does not create a replacement default root',
    () async {
      final home = await Directory.systemTemp.createTemp(
        'licoup-missing-home-',
      );
      final missingRoot = p.join(home.path, 'removed-volume', 'LicoUp');
      addTearDown(() => home.delete(recursive: true));
      final locatorDirectory = _locatorDirectory(home.path);
      await locatorDirectory.create(recursive: true);
      await File(
        p.join(locatorDirectory.path, 'data-home'),
      ).writeAsString(missingRoot);
      final portableData = PortableDataRoot(
        environmentOverride: {'HOME': home.path},
      );

      await expectLater(
        portableData.dataDirectory(),
        throwsA(isA<MissingSavedDataHome>()),
      );
      expect(await Directory(p.join(home.path, '.lico')).exists(), isFalse);
      expect(await Directory(p.join(home.path, '.lico-up')).exists(), isFalse);
    },
  );

  test(
    'saved-root recovery detects reattachment without creating a root',
    () async {
      final home = await Directory.systemTemp.createTemp(
        'licoup-recovery-home-',
      );
      final missingRoot = p.join(home.path, 'removed-volume', 'LicoUp');
      addTearDown(() => home.delete(recursive: true));
      final locatorDirectory = _locatorDirectory(home.path);
      await locatorDirectory.create(recursive: true);
      await File(
        p.join(locatorDirectory.path, 'data-home'),
      ).writeAsString('$missingRoot\n', flush: true);
      final portableData = PortableDataRoot(
        environmentOverride: {'HOME': home.path},
      );

      expect(await portableData.missingSavedDataHome(), isTrue);
      expect(await Directory(missingRoot).exists(), isFalse);

      await Directory(missingRoot).create(recursive: true);
      expect(await portableData.missingSavedDataHome(), isFalse);
    },
  );

  test(
    'cached saved root disappearance is rejected before client state recreation',
    () async {
      final home = await Directory.systemTemp.createTemp(
        'licoup-disappearing-home-boot-',
      );
      final savedRoot = await Directory.systemTemp.createTemp(
        'licoup-disappearing-saved-root-',
      );
      addTearDown(() => home.delete(recursive: true));
      final locatorDirectory = _locatorDirectory(home.path);
      await locatorDirectory.create(recursive: true);
      await File(
        p.join(locatorDirectory.path, 'data-home'),
      ).writeAsString('${savedRoot.path}\n', flush: true);
      final portableData = PortableDataRoot(
        environmentOverride: {'HOME': home.path},
      );

      expect((await portableData.dataDirectory()).path, savedRoot.path);
      await savedRoot.delete(recursive: true);

      await expectLater(
        portableData.clientDirectory(),
        throwsA(isA<MissingSavedDataHome>()),
      );
      expect(await savedRoot.exists(), isFalse);
    },
  );

  test('mobile app uses application support instead of its bundle', () async {
    final applicationSupport = await Directory.systemTemp.createTemp(
      'lico-mobile-application-support-',
    );
    final executableDirectory = await Directory.systemTemp.createTemp(
      'lico-mobile-bundle-',
    );
    final envDirectory = await Directory.systemTemp.createTemp(
      'lico-mobile-env-portable-',
    );
    addTearDown(() => applicationSupport.delete(recursive: true));
    addTearDown(() => executableDirectory.delete(recursive: true));
    addTearDown(() => envDirectory.delete(recursive: true));

    final portableData = PortableDataRoot(
      environmentOverride: {'LICOUP_PORTABLE_DIR': envDirectory.path},
      mobileRuntimeOverride: true,
      applicationSupportDirectoryResolver: () async => applicationSupport,
    );

    final resolved = await portableData.dataDirectory();

    expect(
      resolved.path,
      p.join(applicationSupport.path, 'Lico', 'portable-data'),
    );
    expect(
      await Directory(
        p.join(executableDirectory.path, 'portable-data'),
      ).exists(),
      isFalse,
    );
    expect(await Directory(envDirectory.path).list().isEmpty, isTrue);
  });

  test('macos firmlink home prefix collapses to the same state root', () {
    String posix(List<String> parts) => '/${parts.join('/')}';
    expect(
      PortableDataRoot.stripMacosDataVolume(
        posix(['System', 'Volumes', 'Data', 'Users', 'fixture']),
      ),
      posix(['Users', 'fixture']),
    );
    expect(
      PortableDataRoot.stripMacosDataVolume(posix(['Users', 'fixture'])),
      posix(['Users', 'fixture']),
    );
    expect(
      PortableDataRoot.stripMacosDataVolume(
        PortableDataRoot.macosDataVolumePrefix,
      ),
      '/',
    );
  });

  group('one-time legacy ~/.lico-up -> ~/.lico migration', () {
    test(
      'migrates legacy ~/.lico-up directory atomically on default startup',
      () async {
        final home = await Directory.systemTemp.createTemp('lico-migrate-dir-');
        addTearDown(() => home.delete(recursive: true));
        final legacy = Directory(p.join(home.path, '.lico-up'));
        final nested = File(p.join(legacy.path, 'client-state', 'prefs.json'));
        await nested.parent.create(recursive: true);
        await nested.writeAsString('{"ok":true}\n', flush: true);

        final portableData = PortableDataRoot(
          environmentOverride: {'HOME': home.path},
        );
        final selection = await portableData.dataHomeSelection();

        expect(selection.source, DataHomeSelectionSource.defaultHome);
        expect(selection.path, p.join(home.path, '.lico'));
        expect(await legacy.exists(), isFalse);
        expect(
          await File(
            p.join(home.path, '.lico', 'client-state', 'prefs.json'),
          ).readAsString(),
          '{"ok":true}\n',
        );
      },
    );

    test(
      'migrates legacy LicoUp/data-home locator to Lico/data-home and removes old locator',
      () async {
        final home = await Directory.systemTemp.createTemp('lico-migrate-loc-');
        final savedRoot = await Directory.systemTemp.createTemp(
          'lico-migrate-saved-',
        );
        addTearDown(() => home.delete(recursive: true));
        addTearDown(() => savedRoot.delete(recursive: true));
        final legacyLocatorDir = _locatorDirectory(home.path);
        await legacyLocatorDir.create(recursive: true);
        final legacyLocator = File(p.join(legacyLocatorDir.path, 'data-home'));
        await legacyLocator.writeAsString('${savedRoot.path}\n', flush: true);

        final portableData = PortableDataRoot(
          environmentOverride: {'HOME': home.path},
        );
        final selection = await portableData.dataHomeSelection();

        expect(selection.source, DataHomeSelectionSource.saved);
        expect(selection.path, savedRoot.path);
        final primaryLocator = File(
          p.join(_primaryLocatorDirectory(home.path).path, 'data-home'),
        );
        expect(await primaryLocator.exists(), isTrue);
        expect(await primaryLocator.readAsString(), '${savedRoot.path}\n');
        expect(await legacyLocator.exists(), isFalse);
        expect(await legacyLocatorDir.exists(), isFalse);
      },
    );

    test(
      'does not overwrite existing ~/.lico when legacy ~/.lico-up is also present',
      () async {
        final home = await Directory.systemTemp.createTemp(
          'lico-no-overwrite-',
        );
        addTearDown(() => home.delete(recursive: true));
        final current = Directory(p.join(home.path, '.lico'));
        final legacy = Directory(p.join(home.path, '.lico-up'));
        await File(
          p.join(current.path, 'marker.txt'),
        ).create(recursive: true).then((f) => f.writeAsString('new'));
        await File(
          p.join(legacy.path, 'marker.txt'),
        ).create(recursive: true).then((f) => f.writeAsString('old'));

        final selection = await PortableDataRoot(
          environmentOverride: {'HOME': home.path},
        ).dataHomeSelection();

        expect(selection.path, current.path);
        expect(
          await File(p.join(current.path, 'marker.txt')).readAsString(),
          'new',
        );
        expect(
          await File(p.join(legacy.path, 'marker.txt')).readAsString(),
          'old',
        );
      },
    );

    test(
      'refuses migration when an active lock is held on legacy ~/.lico-up',
      () async {
        final home = await Directory.systemTemp.createTemp(
          'lico-locked-legacy-',
        );
        addTearDown(() => home.delete(recursive: true));
        final legacy = Directory(p.join(home.path, '.lico-up'));
        final lockFile = File(p.join(legacy.path, 'host-owner.lock'));
        await lockFile.parent.create(recursive: true);
        await lockFile.writeAsString('', flush: true);

        // Dart's RandomAccessFile.lock uses fcntl F_SETLK on macOS/Linux; hold
        // an actual cross-process exclusive fcntl lock in a child process.
        final fcntlLocker = await Process.start('python3', [
          '-c',
          'import fcntl, sys, time; f=open(sys.argv[1],"a+"); fcntl.lockf(f, fcntl.LOCK_EX|fcntl.LOCK_NB); print("LOCKED", flush=True); time.sleep(30)',
          lockFile.path,
        ]);
        addTearDown(() => fcntlLocker.kill());
        final fcntlReady = await fcntlLocker.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first;
        expect(fcntlReady, 'LOCKED');

        await expectLater(
          PortableDataRoot(
            environmentOverride: {'HOME': home.path},
          ).dataHomeSelection(),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'legacy_data_home_locked',
            ),
          ),
        );
        expect(await legacy.exists(), isTrue);
        expect(await Directory(p.join(home.path, '.lico')).exists(), isFalse);
      },
      skip: Platform.isWindows,
    );

    for (final relativeLock in [
      '.licoup-workspace.json.lock',
      'runtime/conversation-host.lock',
      'client-state/conversation-runtime/host-owner.lock',
      'data-home-access.lock',
    ]) {
      test(
        'refuses migration when an active lock is held on $relativeLock',
        () async {
          final home = await Directory.systemTemp.createTemp('lico-lock-set-');
          addTearDown(() => home.delete(recursive: true));
          final legacy = Directory(p.join(home.path, '.lico-up'));
          final lockBase = relativeLock == 'data-home-access.lock'
              ? _locatorDirectory(home.path)
              : legacy;
          await legacy.create(recursive: true);
          final lockFile = File(p.join(lockBase.path, relativeLock));
          await lockFile.parent.create(recursive: true);
          await lockFile.writeAsString('', flush: true);

          final fcntlLocker = await Process.start('python3', [
            '-c',
            'import fcntl, sys, time; f=open(sys.argv[1],"a+"); fcntl.lockf(f, fcntl.LOCK_EX|fcntl.LOCK_NB); print("LOCKED", flush=True); time.sleep(30)',
            lockFile.path,
          ]);
          addTearDown(() => fcntlLocker.kill());
          final ready = await fcntlLocker.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .first;
          expect(ready, 'LOCKED');

          await expectLater(
            PortableDataRoot(
              environmentOverride: {'HOME': home.path},
            ).dataHomeSelection(),
            throwsA(
              isA<StateError>().having(
                (error) => error.message,
                'message',
                'legacy_data_home_locked',
              ),
            ),
          );
          expect(await legacy.exists(), isTrue);
          expect(await Directory(p.join(home.path, '.lico')).exists(), isFalse);
        },
        skip: Platform.isWindows,
      );
    }

    test('explicit overrides do not trigger legacy migration', () async {
      final home = await Directory.systemTemp.createTemp(
        'lico-no-migrate-ovr-',
      );
      final custom = await Directory.systemTemp.createTemp('lico-custom-ovr-');
      addTearDown(() => home.delete(recursive: true));
      addTearDown(() => custom.delete(recursive: true));
      final legacy = Directory(p.join(home.path, '.lico-up'));
      await legacy.create(recursive: true);
      final legacyLocator = File(
        p.join(_locatorDirectory(home.path).path, 'data-home'),
      );
      await legacyLocator.parent.create(recursive: true);
      await legacyLocator.writeAsString('${custom.path}\n', flush: true);

      final selected = await PortableDataRoot(
        environmentOverride: {'HOME': home.path, 'LICO_HOME': custom.path},
      ).dataHomeSelection();
      expect(selected.path, custom.path);
      expect(await legacy.exists(), isTrue);
      expect(await legacyLocator.exists(), isTrue);
      expect(await Directory(p.join(home.path, '.lico')).exists(), isFalse);
    });

    test(
      'mobile runtime migrates legacy LicoUp portable-data to Lico',
      () async {
        final appSupport = await Directory.systemTemp.createTemp(
          'lico-mob-sup-',
        );
        addTearDown(() => appSupport.delete(recursive: true));
        final legacy = Directory(
          p.join(appSupport.path, 'LicoUp', 'portable-data'),
        );
        await File(
          p.join(legacy.path, 'state.json'),
        ).create(recursive: true).then((f) => f.writeAsString('{"m":1}'));

        final resolved = await PortableDataRoot(
          mobileRuntimeOverride: true,
          applicationSupportDirectoryResolver: () async => appSupport,
        ).dataDirectory();

        expect(resolved.path, p.join(appSupport.path, 'Lico', 'portable-data'));
        expect(await legacy.exists(), isFalse);
        expect(
          await File(p.join(resolved.path, 'state.json')).readAsString(),
          '{"m":1}',
        );
      },
    );

    test(
      'LICO_PORTABLE_DIR takes precedence over legacy LICOUP_PORTABLE_DIR',
      () async {
        final newAlias = await Directory.systemTemp.createTemp(
          'lico-alias-new-',
        );
        final oldAlias = await Directory.systemTemp.createTemp(
          'lico-alias-old-',
        );
        addTearDown(() => newAlias.delete(recursive: true));
        addTearDown(() => oldAlias.delete(recursive: true));

        final selection = await PortableDataRoot(
          environmentOverride: {
            'LICO_PORTABLE_DIR': newAlias.path,
            'LICOUP_PORTABLE_DIR': oldAlias.path,
          },
        ).dataHomeSelection();

        expect(selection.path, newAlias.path);
        expect(selection.source, DataHomeSelectionSource.legacyEnvironment);
      },
    );
  });
}

Directory _locatorDirectory(String home) {
  if (Platform.isMacOS) {
    return Directory(p.join(home, 'Library', 'Application Support', 'LicoUp'));
  }
  if (Platform.isWindows) {
    return Directory(p.join(home, 'AppData', 'Roaming', 'LicoUp'));
  }
  return Directory(p.join(home, '.config', 'licoup'));
}

Directory _primaryLocatorDirectory(String home) {
  if (Platform.isMacOS) {
    return Directory(p.join(home, 'Library', 'Application Support', 'Lico'));
  }
  if (Platform.isWindows) {
    return Directory(p.join(home, 'AppData', 'Roaming', 'Lico'));
  }
  return Directory(p.join(home, '.config', 'lico'));
}
