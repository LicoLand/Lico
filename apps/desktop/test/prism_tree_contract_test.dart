import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/conversation_execution.dart';
import 'package:licoup/src/contracts/prism_approval.dart';
import 'package:licoup/src/contracts/prism_tree.dart';

void main() {
  group('parsePrismTreeResponse', () {
    test('projects nodes, usage and next cursor without inventing zeros', () {
      final page = parsePrismTreeResponse('run-1', {
        'runId': 'run-1',
        'state': 'completed',
        'nativeTree': {
          'coverage': 'partial',
          'revision': 'rev-7',
          'rollup': {'input': 16, 'cacheRead': 3},
          'nextCursor': 'cursor-2',
          'nodes': [
            {
              'id': '0.root',
              'label': 'Session',
              'state': 'completed',
              'coverage': 'unverified',
              'usage': {'input': 12, 'cacheRead': 3},
            },
            {
              'id': '1.child',
              'parentId': '0.root',
              'label': 'Task',
              'state': 'running',
              'coverage': 'observed',
              'usage': {'input': 4, 'output': 9, 'cacheRead': 0},
            },
            {
              'id': '2.unknown',
              'parentId': '0.root',
              'label': 'Task',
              'state': 'mystery',
              'coverage': 'observed',
            },
          ],
        },
      });
      expect(page.coverage, 'partial');
      expect(page.revision, 'rev-7');
      expect(page.nextCursor, 'cursor-2');
      expect(page.hasMorePages, isTrue);
      expect(page.rollup, (
        input: 16,
        output: null,
        cacheRead: 3,
        cacheWrite: null,
      ));
      expect(page.nodes, hasLength(3));
      final root = page.nodes[0];
      expect(root.id, '0.root');
      expect(root.parentId, isNull);
      expect(root.state, 'completed');
      expect(root.coverage, 'unverified');
      expect(root.usage, (
        input: 12,
        output: null,
        cacheRead: 3,
        cacheWrite: null,
      ));
      final child = page.nodes[1];
      expect(child.parentId, '0.root');
      expect(child.usage, (
        input: 4,
        output: 9,
        cacheRead: 0,
        cacheWrite: null,
      ));
      expect(child.usage!.cacheWrite, isNull);
      final unknown = page.nodes[2];
      expect(unknown.usage, isNull);
      expect(unknown.state, 'mystery');
    });

    test('collapses an all-missing usage object to unknown', () {
      final page = parsePrismTreeResponse('run-1', {
        'runId': 'run-1',
        'nativeTree': {
          'coverage': 'observed',
          'revision': 'rev-1',
          'nodes': [
            {
              'id': '0.a',
              'label': 'Session',
              'state': 'running',
              'coverage': 'observed',
              'usage': {'input': -1, 'output': 'nope'},
            },
          ],
        },
      });
      expect(page.nodes.single.usage, isNull);
      expect(page.rollup, isNull);
      expect(page.nextCursor, isNull);
      expect(page.hasMorePages, isFalse);
    });

    test(
      'missing nativeTree reports the honest unavailable page and preserves approvals/decisions',
      () {
        final page = parsePrismTreeResponse('run-1', {'runId': 'run-1'});
        expect(page.coverage, 'unavailable');
        expect(page.revision, 'unavailable');
        expect(page.nodes, isEmpty);
        expect(page.rollup, isNull);
        expect(page.nextCursor, isNull);
        expect(page.pendingApprovals, isEmpty);
        expect(page.approvalDecisions, isEmpty);

        final withApprovals = parsePrismTreeResponse('run-1', {
          'runId': 'run-1',
          'agentId': 'codex',
          'state': 'waiting-approval',
          'pendingApprovals': [
            {
              'sessionId': 'sess-1',
              'turnId': 'turn-1',
              'payload': {
                'agentId': 'codex',
                'approvalId': 'ap-1',
                'adapterCallbackTokenRef': 'tok-1',
                'displaySummary': 'Run cargo test',
                'requestedTools': ['run_command'],
              },
            },
          ],
          'approvalDecisions': [
            {
              'approvalId': 'ap-0',
              'outcome': 'allowed',
              'by': 'assistant',
              'risk': 'low',
              'summary': 'Read file',
              'requestedTools': ['read_file'],
              'reason': 'Safe read-only check',
              'feasibility': 'Single read',
              'requestedAtUnixMs': 100,
              'decidedAtUnixMs': 200,
            },
          ],
        });
        expect(withApprovals.coverage, 'unavailable');
        expect(withApprovals.runState, 'waiting-approval');
        expect(withApprovals.agentId, 'codex');
        expect(withApprovals.pendingApprovals, hasLength(1));
        expect(withApprovals.pendingApprovals.single.approvalId, 'ap-1');
        expect(withApprovals.approvalDecisions, hasLength(1));
        expect(
          withApprovals.approvalDecisions.single.authority,
          PrismApprovalAuthority.assistant,
        );
        expect(
          withApprovals.approvalDecisions.single.reason,
          'Safe read-only check',
        );
      },
    );

    test('rejects responses for another run or malformed trees', () {
      expect(
        () => parsePrismTreeResponse('run-1', {'runId': 'run-2'}),
        throwsFormatException,
      );
      expect(
        () => parsePrismTreeResponse('run-1', null),
        throwsFormatException,
      );
      expect(
        () => parsePrismTreeResponse('run-1', {
          'runId': 'run-1',
          'nativeTree': 'not-a-map',
        }),
        throwsFormatException,
      );
      expect(
        () => parsePrismTreeResponse('run-1', {
          'runId': 'run-1',
          'nativeTree': {'coverage': 'observed'},
        }),
        throwsFormatException,
      );
      expect(
        () => parsePrismTreeResponse('run-1', {
          'runId': 'run-1',
          'nativeTree': {
            'nodes': [
              {'label': 'missing id'},
            ],
          },
        }),
        throwsFormatException,
      );
    });
  });

  group('workcard message record', () {
    test('copies prismRunId and the workcard through message transforms', () {
      const message = AgentConversationMessage(
        id: 'dynamic-room-workcard:run-1',
        role: 'event',
        text: '',
        createdAt: '',
        cardType: 'dynamic-room.workcard',
        workcard: (model: 'gpt-6-luna', status: RoomWorkStatus.running),
        prismRunId: 'run-1',
        participantAgentId: 'codex',
        participantLabel: 'Builder',
        participantRole: 'specialist',
      );
      final withDefaults =
          AgentConversationMessage(
            id: message.id,
            role: message.role,
            text: message.text,
            createdAt: message.createdAt,
            cardType: message.cardType,
            workcard: message.workcard,
            prismRunId: message.prismRunId,
          ).withParticipantDefaults(
            agentId: 'codex',
            label: 'Builder',
            role: 'specialist',
          );
      expect(withDefaults.prismRunId, 'run-1');
      expect(withDefaults.workcard, message.workcard);
      expect(withDefaults.participantLabel, 'Builder');

      const reference = ConversationExecutionReference(
        conversationId: 'room',
        membershipId: 'codex',
        turnHandle: 'run-1',
      );
      final withReference = withDefaults.withExecutionReference(reference);
      expect(withReference.prismRunId, 'run-1');
      expect(withReference.workcard, message.workcard);
      expect(withReference.executionReference, reference);
    });
  });
}
