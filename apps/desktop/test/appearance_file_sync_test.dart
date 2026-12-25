import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:licoup/src/application/controller/locale_preference_owner.dart';
import 'package:licoup/src/application/features/layout/layout_manager.dart';
import 'package:licoup/src/application/features/settings/controller/appearance_file_sync.dart';
import 'package:licoup/src/application/features/settings/controller/appearance_preference_owner.dart';
import 'package:licoup/src/application/features/settings/controller/appearance_variables.dart';
import 'package:licoup/src/contracts/appearance/appearance_preset_config.dart';
import 'package:licoup/src/contracts/appearance/appearance_state_sync_port.dart';
import 'package:licoup/src/contracts/generated/client_state.g.dart';
import 'package:licoup/src/contracts/presentation/presentation_preferences.dart';
import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/presentation/layout/built_in_layout_catalog.dart';
import 'package:licoup/src/platform/appearance/appearance_files_service.dart';
import 'package:licoup/src/platform/appearance/appearance_preset_catalog_service.dart';
import 'package:licoup/src/platform/presentation/file_presentation_preferences_repository.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

import 'layout/layout_manager_test.dart' show createManager, preferences;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory client;
  late LayoutManager layout;
  late AppearancePreferenceOwner appearance;
  late LocalePreferenceOwner locale;
  late AppearanceFileSync sync;
  late List<String> imports;
  WallpaperImportFailure? importFailure;

  setUp(() async {
    final root = await Directory.systemTemp.createTemp('licoup-appearance-');
    final data = PortableDataRoot(dataDirectoryOverride: root);
    client = await data.clientDirectory();
    await client.create(recursive: true);
    layout = createManager(
      FilePresentationPreferencesRepository(
        portableData: data,
        fallback: preferences(),
      ),
      catalog: createBuiltInLayoutCatalog(),
    );
    await layout.initialize();
    appearance = AppearancePreferenceOwner();
    locale = LocalePreferenceOwner();
    imports = [];
    importFailure = null;
    sync = AppearanceFileSync(
      portableData: data,
      layoutManager: layout,
      appearance: appearance,
      locale: locale,
      presets: const AppearancePresetCatalogService(),
      importWallpaper: (path) async {
        imports.add(path);
        final failure = importFailure;
        if (failure != null) throw WallpaperImportException(failure);
      },
      settle: const Duration(milliseconds: 20),
    );
    addTearDown(() async {
      await sync.dispose();
      layout.dispose();
      await root.delete(recursive: true);
    });
  });

  File settings() =>
      File(p.join(client.path, AppearanceFilesService.settingsFileName));
  Future<void> edit(Map<String, Object?> changes) async {
    final current = settings().existsSync()
        ? jsonDecode(await settings().readAsString()) as Map
        : const {'schemaVersion': 1};
    await settings().writeAsString(jsonEncode({...current, ...changes}));
  }

  Future<Map<String, Object?>> published() async =>
      jsonDecode(
            await File(
              p.join(client.path, AppearanceVariables.fileName),
            ).readAsString(),
          )
          as Map<String, Object?>;
  Future<Map<String, Object?>> variable(String name) async =>
      ((await published())[AppearanceFilesService.settingsFileName]!
              as Map)[name]
          as Map<String, Object?>;

  test('an edited setting is taken over and described', () async {
    await edit({
      'wallpaperId': 'color/#2F6B4F',
      'loadingEffectId': 'static',
      'appearancePresetId': AppearancePresetIds.taroWaffle,
      'localePreference': 'zh',
      'reduceMotion': 'on',
      'layoutStyleIds': {'dashboard': 'plain'},
    });
    await sync.reload();
    expect(appearance.fileProblems, isEmpty);
    expect(appearance.wallpaperId, WallpaperIds.color(0x2F6B4F));
    expect(appearance.loadingEffectId, 'static');
    expect(appearance.presetId, AppearancePresetIds.taroWaffle);
    expect(appearance.reduceMotion.name, 'on');
    expect(locale.preference, 'zh');
    expect(layout.state.effectiveStyleId?.value, 'plain');
    expect((await variable('wallpaperId'))['current'], 'color/#2F6B4F');
  });

  test('every offered value is one that is accepted', () async {
    await sync.reload();
    final described =
        (await published())[AppearanceFilesService.settingsFileName]! as Map;
    expect(
      described.keys.toSet(),
      // Recorded for resource packs, of which this client has none to choose.
      PresentationPreferences.fields.toSet()..remove('resourceSelections'),
      reason: 'a setting that is stored but not described cannot be edited',
    );
    for (final name in [
      'appearancePresetId',
      'loadingEffectId',
      'reduceMotion',
      'localePreference',
      'layoutProfileId',
    ]) {
      final choices = (described[name] as Map)['choices'] as Map;
      expect(choices, isNotEmpty, reason: name);
      for (final value in choices.keys) {
        await edit({name: value});
        await sync.reload();
        expect(appearance.fileProblems, isEmpty, reason: '$name: $value');
      }
    }
  });

  test(
    'a value that cannot be used is reported and the rest applies',
    () async {
      await edit({
        'wallpaperId': 'color/green',
        'loadingEffectId': 'static',
        'wallpaper': 'none',
      });
      final written = await settings().readAsString();
      await sync.reload();
      expect(appearance.loadingEffectId, 'static');
      expect(appearance.wallpaperId, WallpaperIds.theme);
      expect(appearance.fileProblems, hasLength(2));
      expect(
        appearance.fileProblems.join('\n'),
        allOf(contains('wallpaperId must be one of'), contains('wallpaper is')),
      );
      expect((await published())['problems'], appearance.fileProblems);
      // Whoever wrote it finds it as they left it.
      expect(await settings().readAsString(), written);

      await settings().writeAsString('{"wallpaperId": ');
      await sync.reload();
      expect(appearance.loadingEffectId, 'static');
      expect(appearance.fileProblems.single, contains('not usable JSON'));
    },
  );

  test('a theme file can be written, broken and taken away', () async {
    final theme = File(
      p.join(
        client.path,
        AppearanceFilesService.themesDirectoryName,
        'ocean.json',
      ),
    );
    await theme.parent.create(recursive: true);
    Future<String?> brand(Object? document) async {
      document == null
          ? await theme.delete()
          : await theme.writeAsString(jsonEncode(document));
      await sync.reload();
      return appearance.presets
          .where((preset) => preset.id == 'ocean')
          .firstOrNull
          ?.tokens['brand'];
    }

    const base = {
      'schemaVersion': 2,
      'id': 'ocean',
      'extends': AppearancePresetIds.taroWaffle,
      'label': {'en': 'Ocean'},
    };
    await edit({'appearancePresetId': 'ocean'});
    expect(
      await brand({
        ...base,
        'tokens': {'brand': '#3F6FA8'},
      }),
      '#3F6FA8',
    );
    expect(appearance.presetId, 'ocean');
    final ocean = appearance.presets.singleWhere((it) => it.id == 'ocean');
    final parent = appearance.presets.singleWhere(
      (it) => it.id == AppearancePresetIds.taroWaffle,
    );
    expect(ocean.tokens.keys, parent.tokens.keys);
    expect(ocean.tokens['text'], parent.tokens['text']);

    // Half an edit must not throw the theme in use away.
    expect(
      await brand({
        ...base,
        'tokens': {'brand': 'blue'},
      }),
      '#3F6FA8',
    );
    expect(appearance.presetId, 'ocean');
    expect(appearance.fileProblems.single, contains('ocean.json'));

    expect(await brand(null), isNull);
    expect(appearance.fileProblems.single, contains('appearancePresetId'));
  });

  test('the published theme example works as it stands', () async {
    await sync.reload();
    final themes =
        (await published())[AppearanceFilesService.themesDirectoryName]! as Map;
    final example = themes['example'] as Map;
    await File(
      p.join(client.path, AppearanceFilesService.themesDirectoryName, 'x.json'),
    ).writeAsString(jsonEncode(example));
    await edit({'appearancePresetId': example['id']});
    await sync.reload();
    expect(appearance.fileProblems, isEmpty);
    expect(appearance.presetId, example['id']);
  });

  test(
    'a picture is brought in by its path, and says when it cannot',
    () async {
      await edit({'wallpaperId': 'file:/pictures/sea.png'});
      await sync.reload();
      expect(imports, ['/pictures/sea.png']);
      expect(appearance.fileProblems, isEmpty);
      importFailure = WallpaperImportFailure.tooLarge;
      await sync.reload();
      expect(appearance.fileProblems.single, contains('tooLarge'));
    },
  );

  test('saving the file is enough', () async {
    if (!FileSystemEntity.isWatchSupported) return;
    await sync.start();
    final changed = appearance.changes.firstWhere(
      (_) => appearance.wallpaperId == WallpaperIds.none,
    );
    // Editors save by moving a finished file into place.
    final draft = File('${settings().path}.draft');
    await draft.writeAsString(
      jsonEncode({'schemaVersion': 1, 'wallpaperId': 'none'}),
    );
    await draft.rename(settings().path);
    await changed.timeout(const Duration(seconds: 10));
  });

  test(
    'syncs appearance preferences and variables through client-state port',
    () async {
      final fakeState = _FakeAppearanceStatePort();
      final root = await Directory.systemTemp.createTemp('lico-state-sync-');
      addTearDown(() => root.delete(recursive: true));
      final data = PortableDataRoot(dataDirectoryOverride: root);
      final localLayout = createManager(
        FilePresentationPreferencesRepository(
          portableData: data,
          fallback: preferences(),
        ),
        catalog: createBuiltInLayoutCatalog(),
      );
      await localLayout.initialize();
      final localAppearance = AppearancePreferenceOwner();
      final localLocale = LocalePreferenceOwner();
      final synced = AppearanceFileSync(
        portableData: data,
        layoutManager: localLayout,
        appearance: localAppearance,
        locale: localLocale,
        presets: const AppearancePresetCatalogService(),
        importWallpaper: (_) async {},
        stateSyncPort: fakeState,
        settle: const Duration(milliseconds: 20),
      );
      addTearDown(() async {
        await synced.dispose();
        localLayout.dispose();
      });

      await synced.reload();
      expect(fakeState.writes.map((req) => req.collection).toSet(), {
        ClientStateCollection.appearancePreferences,
        ClientStateCollection.appearanceVariables,
      });

      fakeState.stored = ClientStateDocument(
        schemaVersion: clientStateSchemaVersion,
        collection: ClientStateCollection.appearancePreferences,
        content: const {
          'appearancePresetId': AppearancePresetIds.taroWaffle,
          'reduceMotion': 'on',
          'localePreference': 'zh',
        },
      );
      final problems = await synced.syncFromClientState();
      expect(problems, isEmpty);
      expect(localAppearance.presetId, AppearancePresetIds.taroWaffle);
      expect(localAppearance.reduceMotion.name, 'on');
      expect(localLocale.preference, 'zh');
    },
  );
}

final class _FakeAppearanceStatePort implements AppearanceStateSyncPort {
  final writes = <ClientStateSetRequest>[];
  ClientStateDocument? stored;

  @override
  Future<ClientStateGetResult> get(ClientStateGetRequest request) async {
    final document = stored;
    if (document == null) {
      throw const FormatException('missing');
    }
    return ClientStateGetResult(
      collection: request.collection,
      document: document,
    );
  }

  @override
  Future<ClientStateSetResult> set(ClientStateSetRequest request) async {
    writes.add(request);
    if (request.collection == ClientStateCollection.appearancePreferences) {
      stored = request.document;
    }
    return ClientStateSetResult(
      collection: request.collection,
      document: request.document,
      activity: const ClientStateActivity(
        schemaVersion: clientStateSchemaVersion,
        eventId: 'evt-1',
        type: 'state.collection.saved',
        target: 'appearance',
        createdAt: '2026-12-25T00:00:00Z',
      ),
    );
  }
}
