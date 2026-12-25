import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/prism_live_run.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/dynamic_room_workcard.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/prism_approvals.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/prism_room_runs_providers.dart';

/// Host responses in their wire form, held open between the ones the test
/// sends.
final class _Host implements PrismRoomRunsPort {
  _Host({this.approvals = const [], this.decisions = const []});

  List<Object> approvals;
  List<Object> decisions;
  final answers = <(String, bool)>[];
  final cancelled = <String>[];
  Completer<PrismRoomWaitResult>? _wait;
  int _sequence = 0;

  Map<String, dynamic> _response([List<Object> events = const []]) => {
    'conversationId': 'room',
    'latestEventSeq': 0,
    'latestProgressSeq': _sequence,
    'activeCount': 1,
    'wakeReason': 'progress',
    'runs': [
      {
        'runId': 'run-1',
        'seatId': 'seat-1',
        'agentId': 'codex',
        'state': approvals.isEmpty ? 'running' : 'waiting-approval',
        if (approvals.isNotEmpty) 'pendingApprovals': approvals,
        if (decisions.isNotEmpty) 'approvalDecisions': decisions,
      },
    ],
    'progressEvents': events,
  };

  void send([List<Object> events = const []]) {
    _sequence++;
    _wait!.complete(PrismRoomWaitResult.fromResponse(_response(events)));
  }

  @override
  bool get isLive => true;

  @override
  Future<PrismRoomRunsSnapshot> listRuns(String conversationId) async =>
      PrismRoomRunsSnapshot.fromResponse(conversationId, _response());

  @override
  Future<PrismRoomWaitResult> waitRoom(
    String conversationId, {
    int? sinceEventSeq,
    int? sinceProgressSeq,
    int timeoutMs = 2500,
  }) => (_wait = Completer()).future;

  @override
  Future<bool> cancelRun(
    String conversationId,
    String runId, {
    String? reason,
  }) async {
    cancelled.add(runId);
    return true;
  }

  @override
  Future<String> resolveApproval(
    PrismApprovalRequest request, {
    required bool allow,
  }) async {
    answers.add((request.callbackToken, allow));
    return '';
  }

  @override
  Future<void> notifyDurableEventAdvanced(String conversationId) async {}
}

Map<String, Object> _approval(String id, String summary) => {
  'event': 'agent.approval.needed',
  'sessionId': 'native-session',
  'turnId': 'native-turn',
  'payload': {
    'agentId': 'codex',
    'approvalId': id,
    'adapterCallbackTokenRef': 'credential-$id',
    'displaySummary': summary,
    'requestedTools': ['run_command'],
    'risk': 'elevated',
  },
};

const _byAssistant = {
  'approvalId': 'b1',
  'outcome': 'allowed',
  'by': 'assistant',
  'risk': 'low',
  'summary': 'Read the theme file',
  'requestedTools': ['read'],
  'reason': 'The colors have to be compared',
  'feasibility': 'One read, nothing is written',
  'requestedAtUnixMs': 1000,
  'decidedAtUnixMs': 2000,
};

/// Lets a response and every one-shot animation through. A running task keeps
/// moving, so there is nothing to settle to.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 40));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  Future<void> pump(WidgetTester tester, _Host host) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [prismRoomRunsPortProvider.overrideWithValue(host)],
        child: MaterialApp(
          theme: buildLicoTheme(platformBrightness: Brightness.light),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DynamicRoomWorkcard(
                    conversationId: 'room',
                    message: AgentConversationMessage(
                      id: 'card',
                      role: 'event',
                      text: '',
                      createdAt: '',
                      cardType: 'dynamic-room.workcard',
                      cardTitle: 'Working',
                      workcard: (
                        model: 'example',
                        status: RoomWorkStatus.running,
                      ),
                      prismRunId: 'run-1',
                      participantAgentId: 'codex',
                      participantLabel: 'Builder',
                    ),
                  ),
                  PrismRoomApprovals(conversationId: 'room'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Finder key(String value) => find.byKey(Key(value));
  final trail = key('prism-decisions-run-1');

  testWidgets('a waiting request is answered at the composer or on its task', (
    tester,
  ) async {
    final host = _Host(
      approvals: [
        _approval('a1', 'Run the tests'),
        _approval('a2', 'Push the branch'),
      ],
    );
    await pump(tester, host);
    expect(find.byType(PrismRoomApprovals), findsOneWidget);
    expect(find.textContaining('credential'), findsNothing);

    await tester.tap(key('prism-approval-allow-run-1:a1'));
    await settle(tester);
    expect(host.answers, [('credential-a1', true)]);
    expect(find.textContaining('Run the tests'), findsNothing);

    await tester.tap(key('prism-run-approval-deny-run-1:a2'));
    await settle(tester);
    expect(host.answers.last, ('credential-a2', false));
    expect(find.textContaining('Push the branch'), findsNothing);
    expect(trail, findsNothing);
  });

  testWidgets(
    'what the Assistant settled appears with its reasons and can be stopped',
    (tester) async {
      final host = _Host();
      await pump(tester, host);
      expect(trail, findsNothing);

      host
        ..decisions = [_byAssistant]
        ..send([
          {
            'progressSeq': 1,
            'conversationId': 'room',
            'runId': 'run-1',
            'agentId': 'codex',
            'kind': 'approval_resolved',
            'state': 'running',
            'summary': 'approval resolved',
            'timestampUnixMs': 2000,
            'decision': _byAssistant,
          },
        ]);
      await settle(tester);
      expect(
        find.text('The Assistant allowed this once for you'),
        findsOneWidget,
      );
      expect(find.text('Low risk'), findsOneWidget);
      expect(find.text('The colors have to be compared'), findsOneWidget);
      expect(find.textContaining('One read, nothing is written'), findsNothing);

      await tester.tap(trail);
      await settle(tester);
      for (final step in [
        'Asked  Codex: Read the theme file (read)',
        'Check  It only looks: no file changes and no commands, which the '
            'Assistant may settle',
        'Reason  The colors have to be compared',
        'Feasibility  One read, nothing is written',
        'Result  The Assistant allowed this once for you, and only this once',
      ]) {
        expect(find.text(step), findsOneWidget, reason: step);
      }

      await tester.tap(key('prism-decisions-stop-run-1'));
      await settle(tester);
      expect(host.cancelled, ['run-1']);
      expect(key('prism-decisions-stop-run-1'), findsNothing);
    },
  );

  testWidgets('automatic permission is never shown as the Assistant', (
    tester,
  ) async {
    final host = _Host();
    await pump(tester, host);
    // As hosts up to 0.6.1 report it, without a description.
    host.send([
      {
        'progressSeq': 1,
        'conversationId': 'room',
        'runId': 'run-1',
        'agentId': 'codex',
        'kind': 'approval_auto_granted',
        'state': 'running',
        'summary': 'Permission requested for run_command',
        'timestampUnixMs': 2000,
      },
    ]);
    await settle(tester);
    expect(trail, findsOneWidget);
    expect(find.text('Automatic permission allowed this once'), findsOneWidget);
    expect(find.text('Low risk'), findsNothing);
    expect(find.textContaining('Assistant'), findsNothing);
  });

  testWidgets("the user's own answers leave no notice", (tester) async {
    await pump(
      tester,
      _Host(
        decisions: [
          {..._byAssistant, 'by': 'owner'},
          {..._byAssistant, 'by': 'someone-new'},
        ],
      ),
    );
    expect(trail, findsNothing);
  });
}
