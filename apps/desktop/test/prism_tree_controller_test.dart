import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import 'package:licoup/src/application/features/conversations/client_conversation_controller.dart';
import 'package:licoup/src/backend/features/conversations/services/client_conversation_service.dart';
import 'package:licoup/src/contracts/conversation_native_port.dart';
import 'package:licoup/src/contracts/prism_approval.dart';
import 'package:licoup/src/contracts/prism_tree.dart';
import 'package:licoup/src/presentation/conversation/prism_room_runs_providers.dart';
import 'package:licoup/src/presentation/conversation/prism_tree_providers.dart';

void main() {
  group('ClientConversationController.readPrismTree', () {
    test(
      'reads the selected room run tree with includeTree and cursor',
      () async {
        final runner = _PrismRoomRunner()
          ..statusResponse = {
            'runId': 'run-1',
            'state': 'running',
            'nativeTree': {
              'coverage': 'observed',
              'revision': 'rev-1',
              'nodes': [
                {
                  'id': '0.a',
                  'label': 'Session',
                  'state': 'running',
                  'coverage': 'observed',
                },
              ],
              'nextCursor': 'cursor-2',
            },
          };
        final controller = ClientConversationController(native: runner);
        addTearDown(controller.dispose);
        await controller.initialize();
        await controller.selectConversation('room');

        final page = await controller.readPrismTree('room', 'run-1');
        final statusCalls = runner.calls
            .where((call) => call['action'] == 'conversation.room.run.status')
            .toList();
        expect(statusCalls, [
          {
            'action': 'conversation.room.run.status',
            'conversationId': 'room',
            'runId': 'run-1',
            'includeTree': true,
          },
        ]);
        expect(page.coverage, 'observed');
        expect(page.nodes.single.label, 'Session');
        expect(page.nextCursor, 'cursor-2');

        await controller.readPrismTree('room', 'run-1', cursor: ' cursor-2 ');
        final cursorCalls = runner.calls
            .where((call) => call['action'] == 'conversation.room.run.status')
            .toList();
        expect(cursorCalls, hasLength(2));
        expect(cursorCalls.last['cursor'], 'cursor-2');
      },
    );

    test(
      'rejects other rooms and propagates honest service failures',
      () async {
        final runner = _PrismRoomRunner();
        final controller = ClientConversationController(native: runner);
        addTearDown(controller.dispose);
        await controller.initialize();
        await controller.selectConversation('room');

        await expectLater(
          controller.readPrismTree('other', 'run-1'),
          throwsA(
            isA<ClientConversationServiceFailure>().having(
              (failure) => failure.code,
              'code',
              'invalid_request',
            ),
          ),
        );
        expect(
          runner.calls.where(
            (call) => call['action'] == 'conversation.room.run.status',
          ),
          isEmpty,
        );

        runner.failureCode = 'prism_context_unavailable';
        await expectLater(
          controller.readPrismTree('room', 'run-1'),
          throwsA(
            isA<ClientConversationServiceFailure>().having(
              (failure) => failure.code,
              'code',
              'prism_context_unavailable',
            ),
          ),
        );

        runner
          ..failureCode = null
          ..statusResponse = {
            'runId': 'another-run',
            'nativeTree': {
              'coverage': 'observed',
              'revision': 'rev-1',
              'nodes': <Map<String, dynamic>>[],
            },
          };
        await expectLater(
          controller.readPrismTree('room', 'run-1'),
          throwsFormatException,
        );
      },
    );
  });

  group('prismTreeProvider', () {
    const PrismNode nodeA = (
      id: 'node-a',
      parentId: null,
      label: 'Session',
      state: 'running',
      usage: null,
      coverage: 'observed',
    );
    const PrismNode nodeB = (
      id: 'node-b',
      parentId: 'node-a',
      label: 'Task',
      state: 'completed',
      usage: null,
      coverage: 'observed',
    );
    const PrismNode nodeC = (
      id: 'node-c',
      parentId: null,
      label: 'Session',
      state: 'unknown',
      usage: null,
      coverage: 'unavailable',
    );

    test(
      'isolates room/run families and appends pages without duplicates',
      () async {
        final calls = <(String, String, String?)>[];
        final container = ProviderContainer(
          overrides: [
            prismTreeReaderProvider.overrideWithValue((
              conversationId,
              runId, {
              cursor,
            }) async {
              calls.add((conversationId, runId, cursor));
              if (runId == 'run-2') {
                return (
                  nodes: [nodeC],
                  rollup: null,
                  coverage: 'unavailable',
                  revision: 'unavailable',
                  nextCursor: null,
                );
              }
              if (cursor == 'cursor-1') {
                return (
                  nodes: [nodeB, nodeA],
                  rollup: (
                    input: 7,
                    output: null,
                    cacheRead: null,
                    cacheWrite: null,
                  ),
                  coverage: 'partial',
                  revision: 'rev-1',
                  nextCursor: null,
                );
              }
              return (
                nodes: [nodeA],
                rollup: (
                  input: 3,
                  output: null,
                  cacheRead: null,
                  cacheWrite: null,
                ),
                coverage: 'observed',
                revision: 'rev-1',
                nextCursor: 'cursor-1',
              );
            }),
          ],
        );
        addTearDown(container.dispose);
        final key = (conversationId: 'room', runId: 'run-1');
        final first = await container.read(prismTreeProvider(key).future);
        expect(first.nodes.single.id, 'node-a');
        expect(first.nextCursor, 'cursor-1');

        final other = await container.read(
          prismTreeProvider((conversationId: 'room', runId: 'run-2')).future,
        );
        expect(other.nodes.single.id, 'node-c');
        expect(calls, contains(('room', 'run-2', null)));

        await container.read(prismTreeProvider(key).notifier).loadMore();
        final updated = container.read(prismTreeProvider(key)).value!;
        expect(updated.nodes.map((node) => node.id).toList(), [
          'node-a',
          'node-b',
        ]);
        expect(updated.coverage, 'partial');
        expect(updated.hasMore, isFalse);
        expect(calls.last, ('room', 'run-1', 'cursor-1'));
      },
    );

    test('keeps loaded rows when load-more fails and retries', () async {
      var attempts = 0;
      final container = ProviderContainer(
        overrides: [
          prismTreeReaderProvider.overrideWithValue((c, r, {cursor}) async {
            attempts += 1;
            if (cursor == 'cursor-1') {
              if (attempts == 2) {
                throw const ClientConversationServiceFailure(
                  'prism_context_budget',
                );
              }
              return (
                nodes: [nodeB],
                rollup: null,
                coverage: 'observed',
                revision: 'rev-1',
                nextCursor: null,
              );
            }
            return (
              nodes: [nodeA],
              rollup: null,
              coverage: 'observed',
              revision: 'rev-1',
              nextCursor: 'cursor-1',
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      final key = (conversationId: 'room', runId: 'run-1');
      await container.read(prismTreeProvider(key).future);
      final notifier = container.read(prismTreeProvider(key).notifier);
      await notifier.loadMore();
      var state = container.read(prismTreeProvider(key)).value!;
      expect(state.loadMoreFailure, 'prism_context_budget');
      expect(state.nodes.map((node) => node.id).toList(), ['node-a']);
      expect(state.hasMore, isTrue);

      await notifier.loadMore();
      state = container.read(prismTreeProvider(key)).value!;
      expect(state.loadMoreFailure, isEmpty);
      expect(state.nodes.map((node) => node.id).toList(), ['node-a', 'node-b']);
      expect(state.hasMore, isFalse);
    });

    test('ignores a stale first response after a refresh', () async {
      final firstGate = Completer<PrismTreePage>();
      var attempts = 0;
      final container = ProviderContainer(
        overrides: [
          prismTreeReaderProvider.overrideWithValue((c, r, {cursor}) async {
            attempts += 1;
            if (attempts == 1) return firstGate.future;
            return (
              nodes: [nodeB],
              rollup: null,
              coverage: 'observed',
              revision: 'rev-2',
              nextCursor: null,
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      final key = (conversationId: 'room', runId: 'run-1');
      final sub = container.listen(prismTreeProvider(key), (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      expect(attempts, 1);

      container.invalidate(prismTreeProvider(key));
      final refreshed = await container.read(prismTreeProvider(key).future);
      expect(refreshed.revision, 'rev-2');
      expect(refreshed.nodes.single.id, 'node-b');

      firstGate.complete((
        nodes: [nodeA],
        rollup: null,
        coverage: 'observed',
        revision: 'rev-1',
        nextCursor: null,
      ));
      await Future<void>.delayed(Duration.zero);
      final finalState = container.read(prismTreeProvider(key)).value!;
      expect(finalState.revision, 'rev-2');
      expect(finalState.nodes.single.id, 'node-b');
    });

    test('disposing before completion leaks no late state', () async {
      final gate = Completer<PrismTreePage>();
      final container = ProviderContainer(
        overrides: [
          prismTreeReaderProvider.overrideWithValue(
            (c, r, {cursor}) => gate.future,
          ),
        ],
      );
      final key = (conversationId: 'room', runId: 'run-1');
      container.listen(prismTreeProvider(key), (_, _) {});
      await Future<void>.delayed(Duration.zero);
      container.dispose();
      gate.complete((
        nodes: [nodeA],
        rollup: null,
        coverage: 'observed',
        revision: 'rev-1',
        nextCursor: null,
      ));
      await Future<void>.delayed(Duration.zero);
    });

    test(
      'secondary status path reconciles pendingApprovals and approvalDecisions into room runs',
      () async {
        final runner = _PrismRoomRunner()
          ..statusResponse = {
            'runId': 'run-1',
            'agentId': 'codex',
            'state': 'waiting-approval',
            'pendingApprovals': [
              {
                'sessionId': 'sess-1',
                'turnId': 'turn-1',
                'payload': {
                  'agentId': 'codex',
                  'approvalId': 'ap-2',
                  'adapterCallbackTokenRef': 'tok-2',
                  'displaySummary': 'Execute verification',
                  'requestedTools': ['run_command'],
                },
              },
            ],
            'approvalDecisions': [
              {
                'approvalId': 'ap-1',
                'outcome': 'allowed',
                'by': 'assistant',
                'risk': 'low',
                'summary': 'Inspect config',
                'requestedTools': ['read_file'],
                'reason': 'Low-risk inspection',
                'feasibility': 'Read-only',
                'requestedAtUnixMs': 10,
                'decidedAtUnixMs': 20,
              },
            ],
            'nativeTree': {
              'coverage': 'observed',
              'revision': 'rev-3',
              'nodes': [
                {
                  'id': '0.a',
                  'label': 'Session',
                  'state': 'running',
                  'coverage': 'observed',
                },
              ],
            },
          };
        final controller = ClientConversationController(native: runner);
        addTearDown(controller.dispose);
        await controller.initialize();
        await controller.selectConversation('room');

        final container = ProviderContainer(
          overrides: [
            prismTreeReaderProvider.overrideWithValue(controller.readPrismTree),
          ],
        );
        addTearDown(container.dispose);

        final key = (conversationId: 'room', runId: 'run-1');
        final treeState = await container.read(prismTreeProvider(key).future);
        expect(treeState.pendingApprovals, hasLength(1));
        expect(treeState.pendingApprovals.single.approvalId, 'ap-2');
        expect(treeState.approvalDecisions, hasLength(1));
        expect(
          treeState.approvalDecisions.single.authority,
          PrismApprovalAuthority.assistant,
        );

        final liveRun = container.read(prismLiveRunProvider(key));
        expect(liveRun, isNotNull);
        expect(liveRun!.isWaitingApproval, isTrue);
        expect(liveRun.pendingApprovals.single.approvalId, 'ap-2');
        expect(liveRun.approvalDecisions.single.reason, 'Low-risk inspection');
      },
    );
  });
}

final class _PrismRoomRunner implements ClientConversationNativePort {
  final calls = <Map<String, dynamic>>[];
  Map<String, dynamic>? statusResponse;
  String? failureCode;

  @override
  Future<Map<String, dynamic>> executeClientConversation(
    ClientConversationCommand command,
  ) async {
    final request = command.payload;
    calls.add(request);
    switch (request['action']) {
      case 'conversation.list':
        return {
          'ok': true,
          'result': [_summary()],
        };
      case 'conversation.get':
        return {'ok': true, 'result': _conversation()};
      case 'conversation.events.page':
        return {
          'ok': true,
          'result': {
            'events': <Map<String, dynamic>>[],
            'nextCursor': null,
            'totalCount': 0,
          },
        };
      case 'conversation.room.run.status':
        if (failureCode != null) {
          return {
            'ok': false,
            'error': {'code': failureCode},
          };
        }
        return {'ok': true, 'result': statusResponse ?? <String, dynamic>{}};
      default:
        return {'ok': true, 'result': <String, dynamic>{}};
    }
  }
}

Map<String, dynamic> _summary() => {
  'id': 'room',
  'title': 'Design',
  'archived': false,
  'pinned': false,
  'isGroup': true,
  'revision': 1,
  'updatedAtUnixMs': 10,
  'membershipCount': 2,
  'eventCount': 0,
};

Map<String, dynamic> _conversation() => {
  'id': 'room',
  'title': 'Design',
  'archived': false,
  'pinned': false,
  'isGroup': true,
  'revision': 1,
  'createdAtUnixMs': 1,
  'updatedAtUnixMs': 10,
  'eventCount': 0,
  'memberships': [
    {
      'id': 'owner',
      'conversationId': 'room',
      'access': 'owner',
      'status': 'active',
      'joinedAtUnixMs': 1,
      'principal': {
        'id': 'human:local',
        'kind': 'human',
        'displayName': 'Owner',
        'createdAtUnixMs': 1,
      },
    },
    {
      'id': 'claude-code',
      'conversationId': 'room',
      'access': 'member',
      'status': 'active',
      'joinedAtUnixMs': 1,
      'principal': {
        'id': 'agent:claude-code',
        'kind': 'agent',
        'displayName': 'Assistant',
        'agentId': 'claude-code',
        'createdAtUnixMs': 1,
      },
    },
  ],
};
