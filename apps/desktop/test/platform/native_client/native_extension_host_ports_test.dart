import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/collaboration_run_models.dart';
import 'package:licoup/src/contracts/plugin_page_resource_models.dart';
import 'package:licoup/src/contracts/plugin_window_host_models.dart';
import 'package:licoup/src/platform/native_client/native_cli_ports.dart';
import 'package:licoup/src/platform/native_client/native_collaboration_run_port.dart';
import 'package:licoup/src/platform/native_client/native_plugin_window_host_port.dart';

final class _FakeCommandExecutor implements NativeCommandExecutor {
  final List<List<String>> calls = [];
  Future<Map<String, dynamic>> Function(List<String> args)? handler;

  @override
  Future<Map<String, dynamic>> execute(List<String> arguments) async {
    calls.add(List<String>.of(arguments));
    final fn = handler;
    if (fn == null) throw StateError('cli_unavailable');
    return fn(arguments);
  }
}

void main() {
  const dataRootPath = '/tmp/licoup-test-root';

  group('NativePluginWindowHostPort', () {
    test('degrades cleanly to empty catalog when CLI is absent', () async {
      final executor = _FakeCommandExecutor();
      final port = NativePluginWindowHostPort(
        executor: executor,
        dataRoot: () async => dataRootPath,
      );
      addTearDown(port.dispose);

      final emissions = <List<PluginWindowManifest>>[];
      final sub = port.watchCatalog().listen(emissions.add);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();

      expect(emissions, isNotEmpty);
      expect(emissions.last, isEmpty);
    });

    test(
      'retries ui-catalog automatically after transient transport_failed',
      () async {
        var attempts = 0;
        final executor = _FakeCommandExecutor()
          ..handler = (args) async {
            attempts += 1;
            if (attempts == 1) {
              throw const LicoClientRpcException('transport_failed');
            }
            return {
              'schemaVersion': 'licoup.extension-host.ui-catalog.v1',
              'isError': false,
              'plugins': [
                {
                  'id': 'example.plugin.workflow',
                  'name': 'Workflow Plugin',
                  'publisher': 'thirdParty',
                  'badgeCount': 1,
                },
              ],
            };
          };
        final port = NativePluginWindowHostPort(
          executor: executor,
          dataRoot: () async => dataRootPath,
        );
        addTearDown(port.dispose);

        final recovered = await port.watchCatalog().firstWhere(
          (items) => items.isNotEmpty,
        );
        expect(attempts, 2);
        expect(recovered.single.id, 'example.plugin.workflow');
        expect(recovered.single.badgeCount, 1);
      },
    );

    test(
      'round-trips ui-catalog, ui-open, permission-decide and ui-action',
      () async {
        var permissionDecided = false;
        final executor = _FakeCommandExecutor()
          ..handler = (args) async {
            if (args.length >= 3 &&
                args[0] == 'extensions' &&
                args[1] == 'ui' &&
                args[2] == 'catalog') {
              return {
                'schemaVersion': 'licoup.extension-host.ui-catalog.v1',
                'isError': false,
                'plugins': [
                  {
                    'id': 'example.plugin.workflow',
                    'displayName': 'Workflow Plugin',
                    'publisher': 'thirdParty',
                    'badgeCount': 3,
                    'entry': {'path': 'ui/page.json'},
                    'permissions': {
                      'capabilities': ['licoup.host/ui.publish'],
                    },
                  },
                ],
              };
            }
            if (args.length >= 3 &&
                args[0] == 'extensions' &&
                args[1] == 'ui' &&
                args[2] == 'open') {
              if (!permissionDecided) {
                return {
                  'schemaVersion': 'licoup.extension-host.ui-open.v1',
                  'isError': false,
                  'pluginId': 'example.plugin.workflow',
                  'status': 'permission_request',
                  'permissionCapability': 'licoup.host/ui.publish',
                  'permissionDetail': 'Render workflow status page',
                };
              }
              return {
                'schemaVersion': 'licoup.extension-host.ui-open.v1',
                'isError': false,
                'pluginId': 'example.plugin.workflow',
                'status': 'ready',
                'page': {
                  'schema': pluginPageResourceSchema,
                  'pluginId': 'example.plugin.workflow',
                  'generation': 1,
                  'title': 'Workflow Plugin',
                  'badgeCount': 3,
                  'sections': <Object?>[],
                },
              };
            }
            if (args.length >= 3 &&
                args[0] == 'extensions' &&
                args[1] == 'ui' &&
                args[2] == 'permission-decide') {
              permissionDecided = true;
              return {
                'schemaVersion': 'licoup.extension-host.permission-decide.v1',
                'isError': false,
                'pluginId': 'example.plugin.workflow',
                'capability': 'licoup.host/ui.publish',
                'decision': 'allow-once',
                'updatedAtUnixMs': 1700000000000,
              };
            }
            if (args.length >= 3 &&
                args[0] == 'extensions' &&
                args[1] == 'ui' &&
                args[2] == 'action') {
              return {
                'schemaVersion': 'licoup.extension-host.ui-action.v1',
                'isError': false,
                'pluginId': 'example.plugin.workflow',
                'status': 'ready',
                'page': {
                  'schema': pluginPageResourceSchema,
                  'pluginId': 'example.plugin.workflow',
                  'generation': 2,
                  'title': 'Workflow Plugin',
                  'badgeCount': 0,
                  'sections': <Object?>[],
                },
              };
            }
            return {};
          };

        final port = NativePluginWindowHostPort(
          executor: executor,
          dataRoot: () async => dataRootPath,
        );
        addTearDown(port.dispose);

        final catalogs = <List<PluginWindowManifest>>[];
        final catSub = port.watchCatalog().listen(catalogs.add);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(catalogs.last, hasLength(1));
        expect(catalogs.last.single.id, 'example.plugin.workflow');
        expect(catalogs.last.single.badgeCount, 3);

        final session = port.open('example.plugin.workflow');
        final states = <PluginWindowState>[];
        final stateSub = session.states.listen(states.add);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(states.last, isA<PluginWindowPermissionRequest>());
        await session.decidePermission(PluginPermissionDecision.allowOnce);
        await Future<void>.delayed(Duration.zero);
        expect(states.last, isA<PluginWindowReady>());

        await session.dispatchAction(
          'refresh',
          targetId: 'row-1',
          values: {'autoSync': true},
        );
        await Future<void>.delayed(Duration.zero);
        final ready = states.last as PluginWindowReady;
        expect(ready.content.viewType, pluginPageResourceSchema);
        final page = PluginPageResource.parseJsonString(
          ready.content.parameters['pageJson']!,
        );
        expect(page.generation, 2);
        expect(catalogs.last.single.badgeCount, 0);

        expect(
          executor.calls.any(
            (c) =>
                c.contains('ui') &&
                c.contains('permission-decide') &&
                c.contains('--decision') &&
                c.contains('allow-once'),
          ),
          isTrue,
        );
        expect(
          executor.calls.any(
            (c) =>
                c.contains('ui') &&
                c.contains('action') &&
                c.contains('--action') &&
                c.contains('refresh') &&
                c.contains('--target-id') &&
                c.contains('row-1') &&
                c.contains('--payload') &&
                c.contains(jsonEncode({'autoSync': true})),
          ),
          isTrue,
        );

        await stateSub.cancel();
        await session.close();
        await catSub.cancel();
      },
    );

    test(
      'maps errorCode on deny and permission-decide reload cleanly',
      () async {
        var denied = false;
        final executor = _FakeCommandExecutor()
          ..handler = (args) async {
            if (args.length >= 3 &&
                args[0] == 'extensions' &&
                args[1] == 'ui' &&
                args[2] == 'open') {
              if (denied) {
                return {
                  'schemaVersion': 'licoup.extension-host.ui-open.v1',
                  'isError': false,
                  'pluginId': 'example.plugin.workflow',
                  'status': 'error',
                  'errorCode': 'extension_permission_denied',
                };
              }
              return {
                'schemaVersion': 'licoup.extension-host.ui-open.v1',
                'isError': false,
                'pluginId': 'example.plugin.workflow',
                'status': 'permission_request',
                'permissionCapability': 'licoup.host/ui.publish',
                'permissionDetail': 'Render workflow status page',
              };
            }
            if (args.length >= 3 &&
                args[0] == 'extensions' &&
                args[1] == 'ui' &&
                args[2] == 'permission-decide') {
              denied = true;
              return {
                'schemaVersion': 'licoup.extension-host.permission-decide.v1',
                'isError': false,
                'pluginId': 'example.plugin.workflow',
                'capability': 'licoup.host/ui.publish',
                'decision': 'deny',
                'updatedAtUnixMs': 1700000000000,
              };
            }
            return {};
          };

        final port = NativePluginWindowHostPort(
          executor: executor,
          dataRoot: () async => dataRootPath,
          skipInitialRefresh: true,
        );
        addTearDown(port.dispose);

        final session = port.open('example.plugin.workflow');
        final states = <PluginWindowState>[];
        final stateSub = session.states.listen(states.add);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          states.last,
          isA<PluginWindowPermissionRequest>()
              .having(
                (s) => s.capability,
                'capability',
                'licoup.host/ui.publish',
              )
              .having((s) => s.detail, 'detail', 'Render workflow status page'),
        );

        await session.decidePermission(PluginPermissionDecision.deny);
        await Future<void>.delayed(Duration.zero);
        expect(
          states.last,
          isA<PluginWindowError>().having(
            (e) => e.code,
            'code',
            'extension_permission_denied',
          ),
        );

        await stateSub.cancel();
        await session.close();
      },
    );
  });

  group('NativeCollaborationRunPort', () {
    test('reports collaborationRunUnavailable when CLI is absent', () async {
      final port = NativeCollaborationRunPort(
        executor: _FakeCommandExecutor(),
        dataRoot: () async => dataRootPath,
      );

      await expectLater(
        port.watchConversation('conv-1'),
        emitsError(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            collaborationRunUnavailable,
          ),
        ),
      );
      final result = await port.send(
        'run-1',
        const ApproveProposal(number: 1, expectedHead: 1),
      );
      expect(
        result,
        isA<CollaborationCommandResultRejected>().having(
          (r) => r.code,
          'code',
          collaborationRunUnavailable,
        ),
      );
    });

    test('round-trips snapshot, loadRevision, and send command', () async {
      final sampleGraph = {
        'initial': 'n1',
        'nodes': [
          {'id': 'n1', 'kind': 'actor', 'label': 'Stage 1'},
        ],
        'edges': <Object?>[],
      };
      final executor = _FakeCommandExecutor()
        ..handler = (args) async {
          if (args.contains('--conversation-id')) {
            return {
              'snapshot': {
                'runId': 'run-42',
                'conversationId': 'conv-1',
                'status': 'running',
                'startedAt': 1000,
                'updatedAt': 2000,
                'policy': {'planChange': 'auto', 'gateReview': 'user'},
                'head': 1,
                'revisions': [
                  {
                    'number': 1,
                    'digest': 'abcdef123456',
                    'author': 'assistant',
                    'authoredAt': 1000,
                    'reason': 'initial',
                    'stats': {'added': 1, 'removed': 0, 'changed': 0},
                    'approval': 'auto_applied',
                  },
                ],
                'graph': sampleGraph,
                'nodeStates': {
                  'n1': {'status': 'running'},
                },
              },
            };
          }
          if (args.contains('--revision')) {
            return {'graph': sampleGraph};
          }
          if (args.contains('--command')) {
            return {
              'schemaVersion': 'licoup.extension-host.collaboration-runs.v1',
              'isError': false,
              'snapshot': null,
              'graph': null,
              'commandResult': {'result': 'accepted'},
            };
          }
          return {};
        };

      final port = NativeCollaborationRunPort(
        executor: executor,
        dataRoot: () async => dataRootPath,
      );

      final snapshot = await port.watchConversation('conv-1').first;
      expect(snapshot?.runId, 'run-42');
      expect(snapshot?.graph.nodes.single.label, 'Stage 1');

      final graph = await port.loadRevision('run-42', 1);
      expect(graph.initialNodeId, 'n1');

      final res = await port.send(
        'run-42',
        const DecideGate(gateId: 'g1', optionId: 'approve', expectedHead: 1),
      );
      expect(res, isA<CollaborationCommandResultAccepted>());
    });
  });
}
