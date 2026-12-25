import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/prism_live_run.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/dynamic_room_workcard.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/projection.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/prism_room_runs_providers.dart';

const _active = PrismLiveRun(
  runId: 'run-active',
  agentId: 'codex',
  state: 'running',
);
const _settled = PrismLiveRun(
  runId: 'run-settled',
  agentId: 'codex',
  state: 'completed',
);
const _window = Duration(milliseconds: 32);
final _strings = LicoStrings.forLocale(const Locale('en'));

final class _RoomPort implements PrismRoomRunsPort {
  final cancellations = <(String, String)>[];
  final acknowledgement = Completer<bool>();
  late Completer<PrismRoomWaitResult> _pending;
  int _sequence = 0;
  int waits = 0;

  @override
  bool get isLive => true;

  @override
  Future<PrismRoomRunsSnapshot> listRuns(String conversationId) async =>
      PrismRoomRunsSnapshot(
        conversationId: conversationId,
        latestEventSeq: 0,
        latestProgressSeq: 0,
        activeCount: 1,
        runs: const [_settled, _active],
      );

  @override
  Future<PrismRoomWaitResult> waitRoom(
    String conversationId, {
    int? sinceEventSeq,
    int? sinceProgressSeq,
    int timeoutMs = 2500,
  }) {
    waits++;
    _pending = Completer<PrismRoomWaitResult>();
    return _pending.future;
  }

  void progress({String state = 'running'}) {
    final seq = ++_sequence;
    _pending.complete(
      PrismRoomWaitResult(
        wakeReason: 'progress',
        latestEventSeq: 0,
        latestProgressSeq: seq,
        activeCount: 1,
        stalledRunIds: const [],
        runs: const [],
        progressEvents: [
          PrismProgressEvent(
            progressSeq: seq,
            conversationId: 'room',
            runId: _active.runId,
            agentId: _active.agentId,
            kind: 'tool',
            state: state,
            summary: 'step$seq',
            timestampUnixMs: seq,
          ),
        ],
      ),
    );
  }

  @override
  Future<bool> cancelRun(
    String conversationId,
    String runId, {
    String? reason,
  }) {
    cancellations.add((conversationId, runId));
    return acknowledgement.future;
  }

  @override
  Future<String> resolveApproval(
    PrismApprovalRequest request, {
    required bool allow,
  }) async => '';

  @override
  Future<void> notifyDurableEventAdvanced(String conversationId) async {}
}

/// Answers every wait on the microtask queue instead of holding it open. It
/// throws past a bound so a supervisor that never yields fails the test
/// instead of hanging it.
final class _ImmediatePort implements PrismRoomRunsPort {
  bool news = false;
  int waits = 0;

  @override
  bool get isLive => true;

  @override
  Future<PrismRoomRunsSnapshot> listRuns(String conversationId) async =>
      PrismRoomRunsSnapshot(
        conversationId: conversationId,
        latestEventSeq: 0,
        latestProgressSeq: 0,
        activeCount: 1,
        runs: const [_active],
      );

  @override
  Future<PrismRoomWaitResult> waitRoom(
    String conversationId, {
    int? sinceEventSeq,
    int? sinceProgressSeq,
    int timeoutMs = 2500,
  }) async {
    if (++waits > 1000) throw StateError('wait loop never yielded');
    final fresh = news && sinceProgressSeq == 0;
    return PrismRoomWaitResult(
      wakeReason: fresh ? 'progress' : 'timeout',
      latestEventSeq: 0,
      latestProgressSeq: news ? 1 : 0,
      activeCount: 1,
      stalledRunIds: const [],
      runs: const [],
      progressEvents: [
        if (fresh)
          const PrismProgressEvent(
            progressSeq: 1,
            conversationId: 'room',
            runId: 'run-active',
            agentId: 'codex',
            kind: 'tool',
            state: 'running',
            summary: 'news',
            timestampUnixMs: 1,
          ),
      ],
    );
  }

  @override
  Future<bool> cancelRun(
    String conversationId,
    String runId, {
    String? reason,
  }) async => false;

  @override
  Future<String> resolveApproval(
    PrismApprovalRequest request, {
    required bool allow,
  }) async => '';

  @override
  Future<void> notifyDurableEventAdvanced(String conversationId) async {}
}

const _request = PrismApprovalRequest(
  runId: 'run-asking',
  agentId: 'codex',
  sessionId: 'native-session',
  turnId: 'native-turn',
  callbackToken: 'one-time-credential',
  summary: 'Run the tests',
  requestedTools: ['run_command'],
);

/// Holds every wait open and answers with whatever the test puts in.
final class _ApprovalPort implements PrismRoomRunsPort {
  List<PrismLiveRun> runs = [
    const PrismLiveRun(
      runId: 'run-asking',
      agentId: 'codex',
      state: 'waiting-approval',
      pendingApprovals: [_request],
    ),
  ];
  final answers = <(PrismApprovalRequest, bool)>[];
  Completer<String> delivery = Completer();
  Completer<PrismRoomWaitResult>? _wait;
  int lists = 0;

  @override
  bool get isLive => true;

  @override
  Future<PrismRoomRunsSnapshot> listRuns(String conversationId) async {
    lists++;
    return PrismRoomRunsSnapshot(
      conversationId: conversationId,
      latestEventSeq: 0,
      latestProgressSeq: 0,
      activeCount: 1,
      runs: runs,
    );
  }

  @override
  Future<PrismRoomWaitResult> waitRoom(
    String conversationId, {
    int? sinceEventSeq,
    int? sinceProgressSeq,
    int timeoutMs = 2500,
  }) => (_wait = Completer()).future;

  void wake() => _wait!.complete(
    PrismRoomWaitResult(
      wakeReason: 'progress',
      latestEventSeq: 0,
      latestProgressSeq: 1,
      activeCount: 1,
      stalledRunIds: const [],
      runs: runs,
      progressEvents: const [],
    ),
  );

  @override
  Future<bool> cancelRun(
    String conversationId,
    String runId, {
    String? reason,
  }) async => true;

  @override
  Future<String> resolveApproval(
    PrismApprovalRequest request, {
    required bool allow,
  }) {
    answers.add((request, allow));
    return delivery.future;
  }

  @override
  Future<void> notifyDurableEventAdvanced(String conversationId) async {}
}

Widget _card(PrismLiveRun run) {
  final id = 'dynamic-room-workcard:${run.runId}';
  return DynamicRoomWorkcard(
    key: ValueKey(id),
    conversationId: 'room',
    message: AgentConversationMessage(
      id: id,
      stableIdentity: id,
      role: 'event',
      text: 'Work details',
      createdAt: '',
      cardType: 'dynamic-room.workcard',
      cardTitle: run.isActive ? 'Working' : 'Completed',
      workcard: (
        model: 'example',
        status: run.isActive
            ? RoomWorkStatus.running
            : RoomWorkStatus.completed,
      ),
      prismRunId: run.runId,
      participantAgentId: run.agentId,
      participantLabel: 'Builder',
    ),
  );
}

Future<void> _pumpCards(
  WidgetTester tester,
  _RoomPort port,
  Widget child,
) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [prismRoomRunsPortProvider.overrideWithValue(port)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        supportedLocales: LicoStrings.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildLicoTheme(
          platformBrightness: Brightness.dark,
        ).copyWith(platform: TargetPlatform.macOS),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ClientConversationEvent _event(String posture, {required bool summon}) {
  final id = '$posture-${summon ? 'summon' : 'turn'}';
  return ClientConversationEvent.fromJson({
    'id': id,
    'conversationId': 'room',
    'sequence': summon ? 1 : 2,
    'authorMembershipId': summon ? 'assistant' : 'codex',
    'kind': summon ? 'availability' : 'message',
    'correlationId': 'summon-$posture',
    'createdAtUnixMs': summon ? 1000 : 2000,
    'finalized': true,
    'parts': [
      {
        'id': 'metadata:$id',
        'eventId': id,
        'ordinal': 0,
        'kind': 'metadata',
        'content': jsonEncode({
          'kind': summon
              ? 'dynamic-room.summon'
              : 'dynamic-room.specialist-turn',
          'agentId': 'codex',
          'membershipId': 'codex',
          'displayName': 'Builder',
          'posture': posture,
          'summonId': 'summon-$posture',
          if (summon) 'runId': 'run-$posture' else 'ok': true,
        }),
      },
      if (!summon)
        {
          'id': 'text:$id',
          'eventId': id,
          'ordinal': 1,
          'kind': 'text',
          'content': 'Done',
        },
    ],
  });
}

void main() {
  final activeProvider = prismLiveRunProvider((
    conversationId: 'room',
    runId: _active.runId,
  ));

  testWidgets(
    '32 ms coalescing preserves the burst and ignores late waits after disposal',
    (tester) async {
      expect(PrismRoomRunsNotifier.frameCoalesceWindow, _window);
      final port = _RoomPort();
      final container = ProviderContainer(
        overrides: [prismRoomRunsPortProvider.overrideWithValue(port)],
      );
      final published = <PrismLiveRun?>[];
      container.listen(activeProvider, (_, next) => published.add(next));
      await tester.idle();
      expect(published, [_active]);
      published.clear();

      // Deliver separate wait responses without advancing the timer clock.
      const count = 20;
      for (var i = 1; i <= count; i++) {
        port.progress(state: i == count ? 'verifying' : 'running');
        await tester.idle();
      }
      await tester.pump(_window);
      expect(published.length, lessThan(count));
      final last = published.last!;
      expect(last.progressEventsCount, count);
      expect(last.lastProgressSummary, 'step$count');
      expect(last.state, 'verifying');
      expect(container.read(activeProvider), last);

      port.progress();
      await tester.idle();
      final waits = port.waits;
      final publications = published.length;
      container.dispose();
      port.progress();
      await tester.pump(_window);
      expect(port.waits, waits);
      expect(published, hasLength(publications));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a wait that returns at once without news leaves the event loop running',
    (tester) async {
      final port = _ImmediatePort();
      final container = ProviderContainer(
        overrides: [prismRoomRunsPortProvider.overrideWithValue(port)],
      );
      final subscription = container.listen(activeProvider, (_, _) {});
      await tester.idle();
      expect(port.waits, 1);

      await tester.pump(PrismRoomRunsNotifier.idleWaitFloor);
      expect(port.waits, 2);

      port.news = true;
      await tester.pump(PrismRoomRunsNotifier.idleWaitFloor);
      await tester.pump(_window);
      expect(container.read(activeProvider)?.lastProgressSummary, 'news');

      final waits = port.waits;
      subscription.close();
      container.dispose();
      await tester.pump(PrismRoomRunsNotifier.idleWaitFloor * 4);
      expect(port.waits, waits);
    },
  );

  testWidgets(
    'active progress never rebuilds the settled run subscription or header',
    (tester) async {
      final port = _RoomPort();
      var builds = 0;
      PrismLiveRun? observed;
      await _pumpCards(
        tester,
        port,
        Column(
          children: [
            Consumer(
              builder: (context, ref, child) {
                observed = ref.watch(
                  prismLiveRunProvider((
                    conversationId: 'room',
                    runId: _settled.runId,
                  )),
                );
                builds++;
                return child!;
              },
              child: _card(_settled),
            ),
            _card(_active),
          ],
        ),
      );
      expect(find.byType(DynamicRoomWorkcard), findsNWidgets(2));
      expect(observed, _settled);
      final baseline = builds;
      final header = find.byKey(
        const Key(
          'dynamic-room-workcard-toggle-dynamic-room-workcard:run-settled',
        ),
      );
      final original = tester.widget<InkWell>(header);
      final summary = find.byKey(
        const Key('dynamic-room-workcard-live-summary-run-active'),
      );
      for (var i = 1; i <= 4; i++) {
        port.progress();
        await tester.idle();
        await tester.pump(_window);
        expect(tester.widget<Text>(summary).data, contains('step$i'));
        expect(builds - baseline, 0);
        expect(tester.widget<InkWell>(header), same(original));
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('answering a request', () {
    late _ApprovalPort port;
    late ProviderContainer container;
    PrismRoomRunsViewState state() =>
        container.read(prismRoomRunsProvider('room'));
    List<PrismApprovalRequest> waiting() =>
        state().runFor('run-asking')!.pendingApprovals;
    Future<void> answer(bool allow) => container
        .read(prismRoomRunsProvider('room').notifier)
        .resolveApproval(_request, allow: allow);

    Future<void> open(WidgetTester tester) async {
      port = _ApprovalPort();
      container = ProviderContainer(
        overrides: [prismRoomRunsPortProvider.overrideWithValue(port)],
      );
      addTearDown(container.dispose);
      container.listen(prismRoomRunsProvider('room'), (_, _) {});
      await tester.idle();
      expect(waiting(), [_request]);
    }

    testWidgets('goes out once and the request leaves when it arrives', (
      tester,
    ) async {
      await open(tester);
      final first = answer(true);
      final second = answer(false);
      expect(port.answers, [(_request, true)]);
      expect(state().resolvingApprovals, {_request.id});
      expect(waiting(), [_request]);

      port.delivery.complete('');
      await Future.wait([first, second]);
      expect(waiting(), isEmpty);
      expect(state().resolvingApprovals, isEmpty);
      expect(state().approvalFailures, isEmpty);

      // A list read before the answer arrived still names the request.
      port.wake();
      await tester.idle();
      await tester.pump(_window);
      expect(waiting(), isEmpty);
    });

    testWidgets('that did not arrive leaves the request open and says why', (
      tester,
    ) async {
      await open(tester);
      port.delivery.complete('native_interaction_transport_closed');
      await answer(true);
      expect(port.lists, 2);
      expect(waiting(), [_request]);
      expect(state().approvalFailures, {
        _request.id: 'native_interaction_transport_closed',
      });

      port.delivery = Completer()..complete('');
      await answer(false);
      expect(waiting(), isEmpty);
      expect(state().approvalFailures, isEmpty);
    });

    testWidgets('too late says nothing about a request that is gone', (
      tester,
    ) async {
      await open(tester);
      port
        ..runs = [
          const PrismLiveRun(
            runId: 'run-asking',
            agentId: 'codex',
            state: 'running',
          ),
        ]
        ..delivery.complete('native_interaction_route_consumed');
      await answer(true);
      expect(waiting(), isEmpty);
      expect(state().approvalFailures, isEmpty);
    });
  });

  test('a request is named without giving its credential away', () {
    expect('$_request', isNot(contains(_request.callbackToken)));
    expect(_request.id, startsWith('run-asking:'));
  });

  testWidgets(
    'one tap requests cancellation before acknowledgement without expanding',
    (tester) async {
      final port = _RoomPort();
      await _pumpCards(tester, port, _card(_active));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DynamicRoomWorkcard)),
        listen: false,
      );
      final cancel = find.byKey(
        const Key('dynamic-room-workcard-cancel-run-active'),
      );
      final header = find.byKey(
        const Key(
          'dynamic-room-workcard-semantics-dynamic-room-workcard:run-active',
        ),
      );
      expect(tester.widget<Semantics>(header).properties.expanded, isTrue);
      await tester.tap(cancel);
      await tester.pump();
      expect(port.cancellations, [('room', 'run-active')]);
      expect(container.read(activeProvider)?.cancelRequested, isTrue);
      expect(tester.widget<TextButton>(cancel).onPressed, isNull);
      expect(find.text(_strings.dynamicRoomCancelling), findsOneWidget);
      expect(tester.widget<Semantics>(header).properties.expanded, isTrue);
      expect(find.byKey(const Key('prism-tree-list-run-active')), findsNothing);
      port.acknowledgement.complete(true);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'settlement removes only the workcard summon banner and retains speech summons',
    () {
      final room = ClientConversation.fromJson({
        'id': 'room',
        'title': 'Prism',
        'isGroup': true,
      });
      List<AgentConversationMessage> project(
        List<ClientConversationEvent> events,
      ) => canonicalGroupConversationSession(room, events, _strings).messages;
      final summon = _event('workcard', summon: true);
      final open = project([summon]);
      expect(open.map((message) => message.cardType), [
        'availability',
        'dynamic-room.workcard',
      ]);
      expect(open.first.id, summon.id);
      expect(open.last.workcard?.status, RoomWorkStatus.running);
      expect(open.last.prismRunId, 'run-workcard');

      final settled = project([summon, _event('workcard', summon: false)]);
      expect(settled.single.cardType, 'dynamic-room.workcard');
      expect(settled.single.id, open.last.id);
      expect(settled.single.workcard?.status, RoomWorkStatus.completed);
      expect(settled.single.text, contains('Done'));

      final speech = _event('speech', summon: true);
      final spoken = project([speech, _event('speech', summon: false)]);
      expect(
        spoken.singleWhere((message) => message.cardType == 'availability').id,
        speech.id,
      );
      expect(spoken.last.role, 'assistant');
      expect(spoken.last.text, 'Done');
    },
  );
}
