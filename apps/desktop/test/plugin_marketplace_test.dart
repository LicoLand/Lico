import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/application/features/plugin_management/controller/plugin_marketplace_controller.dart';
import 'package:licoup/src/contracts/package_center/plugin_marketplace.dart';
import 'package:licoup/src/platform/native_client/native_cli_ports.dart';
import 'package:licoup/src/platform/native_client/native_cli_runtime_context.dart';
import 'package:licoup/src/platform/native_client/native_marketplace_actions.dart';
import 'package:licoup/src/platform/native_client/native_one_shot_command_executor.dart';

void main() {
  test(
    'catalog parsing matches lico.marketplace.list.v1 and rejects trusted-local',
    () {
      final validSha = 'a' * 64;
      final catalog = MarketplaceCatalog.fromJson({
        'schemaVersion': marketplaceListSchema,
        'isError': false,
        'plugins': [
          {
            'catalogId': 'org.licoland.official',
            'plugin': {
              'id': 'io.example.entry',
              'displayName': 'Example Entry',
              'publisher': 'Example',
              'description': 'External Example entry plugin',
              'tags': ['example'],
              'releases': [
                {
                  'version': '1.0.0',
                  'publishedAtUnixMs': 1700000000000,
                  'minContractVersion': '0.1.0',
                  'maxContractVersion': '1.9.9',
                  'requestedCapabilities': ['host.ui.publish'],
                  'sandboxMode': 'restricted',
                  'artifacts': [
                    {
                      'platform': 'macos-aarch64',
                      'url': 'https://plugins.lico.land/example-1.0.0.licopkg',
                      'sha256': validSha,
                      'sizeBytes': 1024,
                    },
                  ],
                },
              ],
            },
          },
        ],
      });
      expect(catalog.plugins, hasLength(1));
      expect(
        catalog.byId('io.example.entry')?.catalogId,
        'org.licoland.official',
      );
      expect(
        catalog.byId('io.example.entry')?.latestRelease.requestedCapabilities,
        ['host.ui.publish'],
      );

      expect(
        () => MarketplaceCatalog.fromJson({
          'schemaVersion': marketplaceListSchema,
          'isError': false,
          'plugins': [
            {
              'catalogId': 'org.licoland.official',
              'plugin': {
                'id': 'io.unsafe.plugin',
                'displayName': 'Unsafe',
                'publisher': 'Unsafe',
                'releases': [
                  {
                    'version': '1.0.0',
                    'publishedAtUnixMs': 1700000000000,
                    'minContractVersion': '0.1.0',
                    'maxContractVersion': '1.9.9',
                    'sandboxMode': 'trusted-local',
                    'artifacts': [
                      {
                        'platform': 'any',
                        'url': 'https://plugins.lico.land/unsafe.licopkg',
                        'sha256': validSha,
                        'sizeBytes': 64,
                      },
                    ],
                  },
                ],
              },
            },
          ],
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'marketplace_sandbox_mode_rejected',
          ),
        ),
      );
    },
  );

  test(
    'marketplace actions emit exact plugin-market routes and flags',
    () async {
      final executor = _FakeMarketplaceExecutor();
      final actions = NativeMarketplaceActions(commandExecutor: executor);

      await actions.addSource(
        sourceId: 'official',
        url: 'https://plugins.lico.land/index.json',
        requireSignature: true,
      );
      await actions.listSources();
      await actions.refresh();
      await actions.listCatalog(compatibleOnly: true);
      await actions.searchCatalog('example', tag: 'network');
      await actions.info('io.example.entry');
      await actions.install(
        'io.example.entry',
        version: '1.0.0',
        catalogId: 'official',
      );
      await actions.update(pluginId: 'io.example.entry');
      await actions.update(all: true);
      await actions.rollback('io.example.entry');
      await actions.uninstall('io.example.entry', purgeData: true);

      expect(executor.commands, [
        [
          'extensions',
          'market',
          'source',
          'add',
          'official',
          'https://plugins.lico.land/index.json',
          '--require-signature',
          'true',
        ],
        ['extensions', 'market', 'source', 'list'],
        ['extensions', 'market', 'refresh'],
        ['extensions', 'market', 'list', '--compatible-only', 'true'],
        ['extensions', 'market', 'search', 'example', '--tag', 'network'],
        ['extensions', 'market', 'info', 'io.example.entry'],
        [
          'extensions',
          'market',
          'install',
          'io.example.entry',
          '--version',
          '1.0.0',
          '--catalog-id',
          'official',
        ],
        ['extensions', 'market', 'update', '--plugin-id', 'io.example.entry'],
        ['extensions', 'market', 'update', '--all', 'true'],
        ['extensions', 'rollback', 'io.example.entry'],
        ['extensions', 'uninstall', 'io.example.entry', '--purge-data', 'true'],
      ]);
    },
  );

  test(
    'update pauses on C14 CapabilityDeltaReport and retries only after explicit approval',
    () async {
      final executor = _EscalatingUpdateExecutor();
      final controller = PluginMarketplaceController(
        actions: NativeMarketplaceActions(commandExecutor: executor),
      );

      final first = await controller.update('io.example.entry');
      expect(first.requiresConsent, isTrue);
      expect(controller.pendingConsent?.delta.addedHighRiskCapabilities, [
        'custody.access',
      ]);
      expect(controller.lastErrorCode, 'marketplace_consent_required');

      final denied = await controller.resolvePendingConsent(approved: false);
      expect(denied.succeeded, isFalse);
      expect(denied.errorCode, 'marketplace_consent_denied');
      expect(controller.pendingConsent, isNull);
      expect(executor.commands, hasLength(1));

      await controller.update('io.example.entry');
      final approved = await controller.resolvePendingConsent(approved: true);
      expect(approved.succeeded, isTrue);
      expect(approved.status, 'updated');
      expect(approved.targetVersion, '2.0.0');
      expect(executor.commands.last, [
        'extensions',
        'market',
        'update',
        '--plugin-id',
        'io.example.entry',
        '--approve-capabilities',
        'custody.access',
        '--expected-digest',
        'b' * 64,
      ]);
    },
  );
  test(
    'live lico marketplace source, refresh, list, search, info, and update smoke',
    () async {
      final binary = Platform.environment['LICO_CLI_BIN'] ?? '';
      final root = await Directory.systemTemp.createTemp('lico-mkt-live-');
      final dataHome = await Directory('${root.path}/data').create();
      addTearDown(() => root.delete(recursive: true));

      final catalogFile = File('${root.path}/index.json');
      await catalogFile.writeAsString(
        jsonEncode({
          'schema': marketplaceCatalogSchema,
          'catalogId': 'org.licoland.smoke',
          'displayName': 'Smoke Marketplace',
          'generatedAtUnixMs': 1700000000000,
          'plugins': [
            {
              'id': 'io.example.entry',
              'displayName': 'Example Entry',
              'publisher': 'Example',
              'description': 'Smoke test plugin listing',
              'tags': ['example'],
              'releases': [
                {
                  'version': '1.0.0',
                  'publishedAtUnixMs': 1700000000000,
                  'minContractVersion': '0.1.0',
                  'maxContractVersion': '1.9.9',
                  'sandboxMode': 'restricted',
                  'artifacts': [
                    {
                      'platform': 'any',
                      'url': 'https://plugins.lico.land/example-1.0.0.licopkg',
                      'sha256': 'a' * 64,
                      'sizeBytes': 128,
                    },
                  ],
                },
              ],
            },
          ],
        }),
      );

      final executor = NativeOneShotCommandExecutor(
        processContext: NativeCliRuntimeContext(
          environment: {'HOME': root.path, 'TMPDIR': root.path},
          resolveCliBinary: () async => File(binary),
          dataDirectory: () async => dataHome.path,
        ),
      );
      final actions = NativeMarketplaceActions(commandExecutor: executor);

      final added = await actions.addSource(
        sourceId: 'org.licoland.smoke',
        url: Uri.file(catalogFile.path).toString(),
      );
      expect(added.id, 'org.licoland.smoke');

      final sources = await actions.listSources();
      expect(sources.map((s) => s.id), ['org.licoland.smoke']);

      final refreshed = await actions.refresh();
      expect(refreshed.catalogCount, 1);
      expect(refreshed.pluginCount, 1);

      final listed = await actions.listCatalog();
      expect(listed.byId('io.example.entry')?.displayName, 'Example Entry');

      final searched = await actions.searchCatalog('example');
      expect(searched.plugins, hasLength(1));

      final info = await actions.info('io.example.entry');
      expect(info.plugin?.id, 'io.example.entry');
      expect(info.installed, isNull);

      final updates = await actions.update(all: true);
      expect(updates, isEmpty);
    },
    skip: (Platform.environment['LICO_CLI_BIN'] ?? '').isEmpty
        ? 'No LICO_CLI_BIN configured'
        : false,
  );
}

final class _FakeMarketplaceExecutor implements NativeCommandExecutor {
  final commands = <List<String>>[];

  @override
  Future<Map<String, dynamic>> execute(List<String> arguments) async {
    commands.add(arguments);
    if (arguments[1] == 'rollback') {
      return {
        'schemaVersion': marketplaceRollbackSchema,
        'isError': false,
        'pluginId': 'io.example.entry',
        'rolledBackFromVersion': '2.0.0',
        'activeVersion': '1.0.0',
        'activeDigest': 'a' * 64,
        'activeGenerationDir': '/ext/packages/io.example.entry/1.0.0-aaaaaaaa',
        'status': 'rolled_back',
      };
    }
    if (arguments[1] == 'uninstall') {
      return {
        'schemaVersion': marketplaceUninstallSchema,
        'isError': false,
        'pluginId': 'io.example.entry',
        'removedVersions': ['1.0.0'],
        'dataPurged': true,
        'status': 'uninstalled',
      };
    }
    if (arguments[2] == 'source' && arguments[3] == 'add') {
      return {
        'schemaVersion': marketplaceSourceAddSchema,
        'isError': false,
        'source': {
          'id': 'official',
          'url': 'https://plugins.lico.land/index.json',
          'requireSignature': true,
        },
      };
    }
    if (arguments[2] == 'source' && arguments[3] == 'list') {
      return {
        'schemaVersion': marketplaceSourceListSchema,
        'isError': false,
        'sources': const <Map<String, Object?>>[],
      };
    }
    if (arguments[2] == 'refresh') {
      return {
        'schemaVersion': marketplaceRefreshSchema,
        'isError': false,
        'fetchedAtUnixMs': 1700000000000,
        'catalogCount': 1,
        'pluginCount': 0,
      };
    }
    if (arguments[2] == 'list') {
      return {
        'schemaVersion': marketplaceListSchema,
        'isError': false,
        'plugins': const <Map<String, Object?>>[],
      };
    }
    if (arguments[2] == 'search') {
      return {
        'schemaVersion': marketplaceSearchSchema,
        'isError': false,
        'query': 'example',
        'plugins': const <Map<String, Object?>>[],
      };
    }
    if (arguments[2] == 'info') {
      return {
        'schemaVersion': marketplaceInfoSchema,
        'isError': false,
        'pluginId': 'io.example.entry',
        'catalogId': null,
        'plugin': null,
        'installed': null,
      };
    }
    if (arguments[2] == 'install') {
      return {
        'schemaVersion': marketplaceInstallSchema,
        'isError': false,
        'pluginId': 'io.example.entry',
        'version': '1.0.0',
        'digest': 'a' * 64,
        'status': 'installed',
        'capabilityDelta': {
          'addedCapabilities': ['host.ui.publish'],
          'addedHighRiskCapabilities': const <String>[],
          'removedCapabilities': const <String>[],
          'requiresConsent': false,
        },
      };
    }
    return {
      'schemaVersion': marketplaceUpdateSchema,
      'isError': false,
      'updates': [
        {
          'pluginId': 'io.example.entry',
          'previousVersion': '1.0.0',
          'targetVersion': '1.0.0',
          'status': 'up_to_date',
          'seamless': true,
          'capabilityDelta': {
            'addedCapabilities': const <String>[],
            'addedHighRiskCapabilities': const <String>[],
            'removedCapabilities': const <String>[],
            'requiresConsent': false,
          },
        },
      ],
    };
  }
}

final class _EscalatingUpdateExecutor implements NativeCommandExecutor {
  final commands = <List<String>>[];

  @override
  Future<Map<String, dynamic>> execute(List<String> arguments) async {
    commands.add(arguments);
    if (arguments.contains('--approve-capabilities')) {
      return {
        'schemaVersion': marketplaceUpdateSchema,
        'isError': false,
        'updates': [
          {
            'pluginId': 'io.example.entry',
            'previousVersion': '1.0.0',
            'targetVersion': '2.0.0',
            'targetDigest': 'b' * 64,
            'status': 'updated',
            'seamless': false,
            'capabilityDelta': {
              'addedCapabilities': ['custody.access'],
              'addedHighRiskCapabilities': ['custody.access'],
              'removedCapabilities': const <String>[],
              'requiresConsent': false,
            },
          },
        ],
      };
    }
    return {
      'schemaVersion': marketplaceUpdateSchema,
      'isError': false,
      'updates': [
        {
          'pluginId': 'io.example.entry',
          'previousVersion': '1.0.0',
          'targetVersion': '2.0.0',
          'targetDigest': 'b' * 64,
          'status': 'consent_required',
          'seamless': false,
          'capabilityDelta': {
            'addedCapabilities': ['custody.access'],
            'addedHighRiskCapabilities': ['custody.access'],
            'removedCapabilities': const <String>[],
            'requiresConsent': true,
          },
        },
      ],
    };
  }
}
