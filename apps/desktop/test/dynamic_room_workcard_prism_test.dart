import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/backend/features/conversations/services/client_conversation_service.dart';
import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/prism_tree.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/acativa_renderer_models.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/dynamic_room_workcard.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation_failure_notice.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_agent_bubble.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_message_group.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/prism_tree_providers.dart';

import 'support/bundled_font_loader.dart';

typedef _ReaderCall = (String conversationId, String runId, String? cursor);

const _evidenceDirectory = String.fromEnvironment('PRISM_EVIDENCE_DIR');

AgentConversationMessage _workcardMessage({
  String id = 'dynamic-room-workcard:run-1',
  String runId = 'run-1',
  RoomWorkStatus status = RoomWorkStatus.running,
  String text = '',
  String model = 'example',
  String label = 'Builder',
}) => AgentConversationMessage(
  id: id,
  stableIdentity: id,
  role: 'event',
  text: text,
  createdAt: '',
  cardType: 'dynamic-room.workcard',
  cardTitle: switch (status) {
    RoomWorkStatus.running => 'Working',
    RoomWorkStatus.completed => 'Completed',
    RoomWorkStatus.failed => 'Failed',
    RoomWorkStatus.escalated => 'Escalated to Assistant',
  },
  workcard: (model: model, status: status),
  prismRunId: runId,
  participantAgentId: 'codex',
  participantLabel: label,
);

Future<void> _toggleCard(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(Key('dynamic-room-workcard-toggle-$id')));
  await tester.pumpAndSettle();
}

Future<void> _toggleActivity(WidgetTester tester, [String? cardId]) async {
  final finder = cardId == null
      ? find.byKey(const Key('prism-activity-disclosure'))
      : find.descendant(
          of: find.byKey(ValueKey(cardId)),
          matching: find.byKey(const Key('prism-activity-disclosure')),
        );
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget _testApp({required Widget home, Locale locale = const Locale('en')}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: LicoStrings.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildLicoTheme(
        platformBrightness: Brightness.dark,
      ).copyWith(platform: TargetPlatform.macOS),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: home,
    );

Future<void> _pumpCard(
  WidgetTester tester, {
  required AgentConversationMessage message,
  required PrismTreeReader reader,
  Locale locale = const Locale('en'),
  String conversationId = 'room',
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [prismTreeReaderProvider.overrideWithValue(reader)],
      child: _testApp(
        locale: locale,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: DynamicRoomWorkcard(
              key: ValueKey(message.id),
              message: message,
              conversationId: conversationId,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpHost(
  WidgetTester tester, {
  required ValueNotifier<AgentConversationMessage> message,
  required PrismTreeReader reader,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [prismTreeReaderProvider.overrideWithValue(reader)],
      child: _testApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ValueListenableBuilder<AgentConversationMessage>(
              valueListenable: message,
              builder: (context, value, _) => DynamicRoomWorkcard(
                key: ValueKey(value.id),
                message: value,
                conversationId: 'room',
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpEvidence(
  WidgetTester tester, {
  required PrismTreeReader reader,
  required List<AgentConversationMessage> messages,
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [prismTreeReaderProvider.overrideWithValue(reader)],
      child: _testApp(
        home: RepaintBoundary(
          key: const Key('prism-evidence-boundary'),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final message in messages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: DynamicRoomWorkcard(
                        key: ValueKey(message.id),
                        message: message,
                        conversationId: 'room',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _captureEvidence(WidgetTester tester, String name) async {
  if (_evidenceDirectory.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('prism-evidence-boundary')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(_evidenceDirectory);
    directory.createSync(recursive: true);
    File(
      '${directory.path}/$name.png',
    ).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets(
    'workcard starts expanded by default while native activity loads lazily on disclosure tap',
    (tester) async {
      final calls = <_ReaderCall>[];
      Future<PrismTreePage> reader(
        String conversationId,
        String runId, {
        String? cursor,
      }) async {
        calls.add((conversationId, runId, cursor));
        return (
          nodes: const <PrismNode>[],
          rollup: null,
          coverage: 'observed',
          revision: 'rev-1',
          nextCursor: null,
        );
      }

      final message = _workcardMessage(text: 'Conclusion visible immediately');
      await _pumpCard(tester, message: message, reader: reader);
      expect(find.text('Conclusion visible immediately'), findsOneWidget);
      expect(find.text('Stage Workcard'), findsNothing);
      expect(find.text('驻场工位卡'), findsNothing);
      expect(
        find.byKey(const Key('prism-activity-disclosure')),
        findsOneWidget,
      );
      expect(calls, isEmpty);
      expect(find.byKey(const Key('prism-tree-list-run-1')), findsNothing);
      expect(find.byKey(const Key('prism-tree-empty')), findsNothing);

      await _toggleActivity(tester, message.id);
      expect(calls, [('room', 'run-1', null)]);
      expect(find.byKey(const Key('prism-tree-empty')), findsOneWidget);
      expect(find.text('No native activity yet'), findsOneWidget);

      await _toggleActivity(tester, message.id);
      expect(find.byKey(const Key('prism-tree-empty')), findsNothing);
      await _toggleActivity(tester, message.id);
      expect(calls, hasLength(1));
      expect(find.byKey(const Key('prism-tree-empty')), findsOneWidget);
    },
  );

  testWidgets('card and node expansion expose accessible expanded state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<PrismTreePage> reader(
      String conversationId,
      String runId, {
      String? cursor,
    }) async => (
      nodes: const <PrismNode>[
        (
          id: 'root',
          parentId: null,
          label: 'Session',
          state: 'running',
          usage: null,
          coverage: 'observed',
        ),
        (
          id: 'child',
          parentId: 'root',
          label: 'Task',
          state: 'completed',
          usage: null,
          coverage: 'observed',
        ),
      ],
      rollup: null,
      coverage: 'observed',
      revision: 'rev-1',
      nextCursor: null,
    );

    final message = _workcardMessage();
    await _pumpCard(tester, message: message, reader: reader);

    expect(
      tester.getSemantics(
        find.byKey(Key('dynamic-room-workcard-semantics-${message.id}')),
      ),
      isSemantics(
        label: 'Builder, Working',
        hasExpandedState: true,
        isExpanded: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    await _toggleActivity(tester, message.id);
    expect(
      tester.getSemantics(find.byKey(const Key('prism-tree-node-root'))),
      isSemantics(
        label: 'Session, Running, Observed',
        hasExpandedState: true,
        isExpanded: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(find.byKey(const Key('prism-tree-node-child')), findsOneWidget);

    await tester.tap(find.byKey(const Key('prism-tree-node-toggle-root')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prism-tree-node-child')), findsNothing);
    expect(
      tester.getSemantics(find.byKey(const Key('prism-tree-node-root'))),
      isSemantics(
        label: 'Session, Running, Observed',
        hasExpandedState: true,
        isExpanded: false,
        isButton: true,
        hasTapAction: true,
      ),
    );

    await tester.tap(find.byKey(const Key('prism-tree-node-toggle-root')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prism-tree-node-child')), findsOneWidget);

    await _toggleCard(tester, message.id);
    expect(
      tester.getSemantics(
        find.byKey(Key('dynamic-room-workcard-semantics-${message.id}')),
      ),
      isSemantics(
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('large trees render bounded lazy rows and paginate explicitly', (
    tester,
  ) async {
    final calls = <_ReaderCall>[];
    Future<PrismTreePage> reader(
      String conversationId,
      String runId, {
      String? cursor,
    }) async {
      calls.add((conversationId, runId, cursor));
      if (cursor == 'cursor-1') {
        return (
          nodes: <PrismNode>[
            for (var index = 31; index < 62; index += 1)
              (
                id: 'task-$index',
                parentId: 'root',
                label: 'Task $index',
                state: 'completed',
                usage: null,
                coverage: 'observed',
              ),
          ],
          rollup: null,
          coverage: 'observed',
          revision: 'rev-1',
          nextCursor: null,
        );
      }
      return (
        nodes: <PrismNode>[
          (
            id: 'root',
            parentId: null,
            label: 'Session',
            state: 'running',
            usage: null,
            coverage: 'observed',
          ),
          for (var index = 0; index < 31; index += 1)
            (
              id: 'task-$index',
              parentId: 'root',
              label: 'Task $index',
              state: 'completed',
              usage: null,
              coverage: 'observed',
            ),
        ],
        rollup: null,
        coverage: 'observed',
        revision: 'rev-1',
        nextCursor: 'cursor-1',
      );
    }

    final message = _workcardMessage();
    await _pumpCard(tester, message: message, reader: reader);
    await _toggleActivity(tester, message.id);

    expect(find.byKey(const Key('prism-tree-node-root')), findsOneWidget);
    expect(find.byKey(const Key('prism-tree-node-task-0')), findsOneWidget);
    expect(find.byKey(const Key('prism-tree-node-task-30')), findsNothing);
    expect(find.byKey(const Key('prism-tree-load-more')), findsOneWidget);
    final listSize = tester.getSize(
      find.byKey(const Key('prism-tree-list-run-1')),
    );
    expect(listSize.height, lessThanOrEqualTo(260));

    await tester.tap(find.byKey(const Key('prism-tree-load-more')));
    await tester.pumpAndSettle();
    expect(calls, [('room', 'run-1', null), ('room', 'run-1', 'cursor-1')]);
    expect(find.byKey(const Key('prism-tree-load-more')), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DynamicRoomWorkcard)),
    );
    final state = container
        .read(prismTreeProvider((conversationId: 'room', runId: 'run-1')))
        .value!;
    expect(state.nodes, hasLength(63));

    await tester.scrollUntilVisible(
      find.text('Task 61'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const Key('prism-tree-list-run-1')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Task 61'), findsOneWidget);
  });

  testWidgets(
    'missing rollup usage hides usage row completely while structured chips and icon render when present',
    (tester) async {
      Future<PrismTreePage> missingRollupReader(
        String conversationId,
        String runId, {
        String? cursor,
      }) async => (
        nodes: const <PrismNode>[
          (
            id: 'root',
            parentId: null,
            label: 'Session',
            state: 'completed',
            usage: null,
            coverage: 'unverified',
          ),
          (
            id: 'child',
            parentId: 'root',
            label: 'Task',
            state: 'completed',
            usage: (input: 5, output: null, cacheRead: null, cacheWrite: null),
            coverage: 'observed',
          ),
        ],
        rollup: null,
        coverage: 'partial',
        revision: 'rev-1',
        nextCursor: null,
      );

      final message = _workcardMessage(status: RoomWorkStatus.completed);
      await _pumpCard(tester, message: message, reader: missingRollupReader);
      await _toggleActivity(tester, message.id);

      expect(find.byKey(const Key('prism-tree-usage')), findsNothing);
      expect(find.byKey(const Key('prism-tree-coverage')), findsNothing);
      expect(find.text('Usage unknown'), findsNothing);
      expect(find.byTooltip('Unverified'), findsOneWidget);
      expect(find.text('In'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.textContaining('Output 0'), findsNothing);
      expect(find.textContaining('Cache read 0'), findsNothing);

      await _pumpCard(
        tester,
        message: message,
        reader: missingRollupReader,
        locale: const Locale('zh'),
      );
      await _toggleActivity(tester, message.id);
      expect(find.byKey(const Key('prism-tree-usage')), findsNothing);
      expect(find.text('用量未知'), findsNothing);
      expect(find.text('已观测'), findsNothing);
      expect(find.byTooltip('未验证'), findsOneWidget);

      Future<PrismTreePage> structuredUsageReader(
        String conversationId,
        String runId, {
        String? cursor,
      }) async => (
        nodes: const <PrismNode>[
          (
            id: 'root',
            parentId: null,
            label: 'Session',
            state: 'completed',
            usage: null,
            coverage: 'observed',
          ),
        ],
        rollup: (
          input: 161322,
          output: 725,
          cacheRead: 138478,
          cacheWrite: null,
        ),
        coverage: 'observed',
        revision: 'rev-2',
        nextCursor: null,
      );

      await _pumpCard(
        tester,
        message: message,
        reader: structuredUsageReader,
        locale: const Locale('zh'),
      );
      await _toggleActivity(tester, message.id);
      expect(find.byKey(const Key('prism-tree-coverage')), findsOneWidget);
      expect(find.byIcon(Icons.equalizer_rounded), findsWidgets);
      expect(find.text('已观测'), findsNothing);
      expect(find.byKey(const Key('prism-tree-usage')), findsOneWidget);
      expect(find.text('161,322'), findsOneWidget);
      expect(find.text('725'), findsOneWidget);
      expect(find.text('138,478'), findsOneWidget);
    },
  );

  testWidgets(
    'unavailable and failed trees surface localized states with retry',
    (tester) async {
      Future<PrismTreePage> unavailable(
        String conversationId,
        String runId, {
        String? cursor,
      }) async {
        throw const ClientConversationServiceFailure(
          'prism_context_unavailable',
        );
      }

      final message = _workcardMessage();
      await _pumpCard(
        tester,
        message: message,
        reader: unavailable,
        locale: const Locale('zh'),
      );
      await _toggleActivity(tester, message.id);
      expect(find.byKey(const Key('prism-tree-unavailable')), findsOneWidget);
      expect(find.text('原生活动不可用'), findsOneWidget);
      expect(find.text('当前宿主无法提供该次运行的原生活动树。'), findsOneWidget);
      expect(find.byKey(const Key('prism-tree-retry')), findsOneWidget);

      var attempts = 0;
      Future<PrismTreePage> flaky(
        String conversationId,
        String runId, {
        String? cursor,
      }) async {
        attempts += 1;
        if (attempts == 1) throw const FormatException('invalid_prism_tree');
        return (
          nodes: const <PrismNode>[
            (
              id: 'root',
              parentId: null,
              label: 'Session',
              state: 'running',
              usage: null,
              coverage: 'observed',
            ),
          ],
          rollup: null,
          coverage: 'observed',
          revision: 'rev-1',
          nextCursor: null,
        );
      }

      await _pumpCard(tester, message: message, reader: flaky);
      await _toggleActivity(tester, message.id);
      expect(find.byKey(const Key('prism-tree-error')), findsOneWidget);
      expect(
        find.text('Could not load native activity. Try again.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('prism-tree-retry')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.byKey(const Key('prism-tree-error')), findsNothing);
      expect(find.byKey(const Key('prism-tree-node-root')), findsOneWidget);
    },
  );

  testWidgets('pending to settled transition refreshes the same expanded run', (
    tester,
  ) async {
    var calls = 0;
    Future<PrismTreePage> reader(
      String conversationId,
      String runId, {
      String? cursor,
    }) async {
      calls += 1;
      if (calls == 1) {
        return (
          nodes: const <PrismNode>[
            (
              id: 'session',
              parentId: null,
              label: 'Session',
              state: 'running',
              usage: null,
              coverage: 'observed',
            ),
          ],
          rollup: null,
          coverage: 'observed',
          revision: 'rev-1',
          nextCursor: null,
        );
      }
      return (
        nodes: const <PrismNode>[
          (
            id: 'session',
            parentId: null,
            label: 'Session',
            state: 'completed',
            usage: null,
            coverage: 'observed',
          ),
          (
            id: 'task',
            parentId: 'session',
            label: 'Task',
            state: 'completed',
            usage: null,
            coverage: 'observed',
          ),
        ],
        rollup: (input: 9, output: 4, cacheRead: null, cacheWrite: null),
        coverage: 'observed',
        revision: 'rev-2',
        nextCursor: null,
      );
    }

    final message = ValueNotifier<AgentConversationMessage>(_workcardMessage());
    addTearDown(message.dispose);
    await _pumpHost(tester, message: message, reader: reader);
    await _toggleActivity(tester, message.value.id);
    expect(calls, 1);
    expect(find.text('Running'), findsOneWidget);
    expect(find.byKey(const Key('prism-tree-node-session')), findsOneWidget);

    message.value = _workcardMessage(
      status: RoomWorkStatus.completed,
      text: 'Finished output',
    );
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Finished output'), findsOneWidget);
    expect(find.byKey(const Key('prism-tree-node-task')), findsOneWidget);
    expect(find.text('Completed'), findsWidgets);
    expect(find.byKey(const Key('prism-tree-usage')), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.byKey(const Key('prism-tree-list-run-1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('prism-tree-refresh')));
    await tester.pumpAndSettle();
    expect(calls, 3);
  });

  testWidgets(
    'switching runs ignores stale responses and disposal stays quiet',
    (tester) async {
      final gates = <String, Completer<PrismTreePage>>{
        'run-1': Completer<PrismTreePage>(),
        'run-2': Completer<PrismTreePage>(),
        'run-3': Completer<PrismTreePage>(),
      };
      final calls = <_ReaderCall>[];
      Future<PrismTreePage> reader(
        String conversationId,
        String runId, {
        String? cursor,
      }) {
        calls.add((conversationId, runId, cursor));
        return gates[runId]!.future;
      }

      final message = ValueNotifier<AgentConversationMessage>(
        _workcardMessage(),
      );
      addTearDown(message.dispose);
      await _pumpHost(tester, message: message, reader: reader);
      await _toggleActivity(tester, message.value.id);
      expect(calls, [('room', 'run-1', null)]);

      message.value = _workcardMessage(
        id: 'dynamic-room-workcard:run-2',
        runId: 'run-2',
      );
      await tester.pumpAndSettle();
      await _toggleActivity(tester, message.value.id);
      expect(calls.last, ('room', 'run-2', null));

      gates['run-1']!.complete((
        nodes: const <PrismNode>[
          (
            id: 'stale',
            parentId: null,
            label: 'Stale node',
            state: 'running',
            usage: null,
            coverage: 'observed',
          ),
        ],
        rollup: null,
        coverage: 'observed',
        revision: 'rev-1',
        nextCursor: null,
      ));
      await tester.pumpAndSettle();
      expect(find.text('Stale node'), findsNothing);

      gates['run-2']!.complete((
        nodes: const <PrismNode>[
          (
            id: 'fresh',
            parentId: null,
            label: 'Fresh node',
            state: 'running',
            usage: null,
            coverage: 'observed',
          ),
        ],
        rollup: null,
        coverage: 'observed',
        revision: 'rev-1',
        nextCursor: null,
      ));
      await tester.pumpAndSettle();
      expect(find.text('Fresh node'), findsOneWidget);
      expect(find.text('Stale node'), findsNothing);

      message.value = _workcardMessage(
        id: 'dynamic-room-workcard:run-3',
        runId: 'run-3',
      );
      await tester.pumpAndSettle();
      await _toggleActivity(tester, message.value.id);
      expect(calls.last, ('room', 'run-3', null));
      await tester.pumpWidget(const SizedBox());
      gates['run-3']!.complete((
        nodes: const <PrismNode>[
          (
            id: 'late',
            parentId: null,
            label: 'Late node',
            state: 'running',
            usage: null,
            coverage: 'observed',
          ),
        ],
        rollup: null,
        coverage: 'observed',
        revision: 'rev-1',
        nextCursor: null,
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('conversation notice resolves the workcard with its room id', (
    tester,
  ) async {
    final message = _workcardMessage();
    await tester.pumpWidget(
      _testApp(
        home: Scaffold(
          body: ConversationNotice(message: message, conversationId: 'room'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = tester.widget<DynamicRoomWorkcard>(
      find.byType(DynamicRoomWorkcard),
    );
    expect(card.conversationId, 'room');
    expect(card.message.prismRunId, 'run-1');

    const plainNotice = AgentConversationMessage(
      id: 'notice',
      role: 'event',
      text: 'Assistant summoned Builder to work',
      createdAt: '',
      cardType: 'availability',
    );
    await tester.pumpWidget(
      _testApp(
        home: const Scaffold(body: ConversationNotice(message: plainNotice)),
      ),
    );
    expect(find.byKey(const Key('conversation-domain-notice')), findsOneWidget);
    expect(find.byType(DynamicRoomWorkcard), findsNothing);
  });

  testWidgets('evidence: expanded workcard native activity tree', (
    tester,
  ) async {
    await loadBundledVisualFonts();
    final message = _workcardMessage(
      status: RoomWorkStatus.completed,
      text: 'Reviewed the staged changes and reran the focused checks.',
      model: 'gpt-6-luna',
    );
    Future<PrismTreePage> reader(
      String conversationId,
      String runId, {
      String? cursor,
    }) async => (
      nodes: const <PrismNode>[
        (
          id: 'session',
          parentId: null,
          label: 'Session',
          state: 'completed',
          usage: (input: 200, output: 52, cacheRead: 30, cacheWrite: null),
          coverage: 'observed',
        ),
        (
          id: 'review',
          parentId: 'session',
          label: 'Review staged diff',
          state: 'completed',
          usage: (input: 120, output: 40, cacheRead: 30, cacheWrite: null),
          coverage: 'observed',
        ),
        (
          id: 'tests',
          parentId: 'session',
          label: 'Run focused tests',
          state: 'completed',
          usage: (input: 80, output: 12, cacheRead: null, cacheWrite: null),
          coverage: 'observed',
        ),
      ],
      rollup: (input: 200, output: 52, cacheRead: 30, cacheWrite: null),
      coverage: 'observed',
      revision: 'rev-7',
      nextCursor: null,
    );

    await _pumpEvidence(
      tester,
      reader: reader,
      messages: [message],
      size: const Size(720, 560),
    );
    await _toggleActivity(tester, message.id);
    await _captureEvidence(tester, 'workcard-tree-expanded');
    expect(find.byKey(const Key('prism-tree-node-review')), findsOneWidget);
  });

  testWidgets('evidence: unavailable and partial honest states', (
    tester,
  ) async {
    await loadBundledVisualFonts();
    final partial = _workcardMessage(
      id: 'dynamic-room-workcard:run-partial',
      runId: 'run-partial',
      status: RoomWorkStatus.completed,
      text: '',
    );
    final unavailable = _workcardMessage(
      id: 'dynamic-room-workcard:run-unavailable',
      runId: 'run-unavailable',
    );
    Future<PrismTreePage> reader(
      String conversationId,
      String runId, {
      String? cursor,
    }) async {
      if (runId == 'run-unavailable') {
        throw const ClientConversationServiceFailure(
          'prism_context_unavailable',
        );
      }
      return (
        nodes: const <PrismNode>[
          (
            id: 'partial-root',
            parentId: null,
            label: 'Session',
            state: 'completed',
            usage: null,
            coverage: 'unverified',
          ),
          (
            id: 'partial-child',
            parentId: 'partial-root',
            label: 'Task',
            state: 'completed',
            usage: (input: 18, output: null, cacheRead: null, cacheWrite: null),
            coverage: 'observed',
          ),
        ],
        rollup: null,
        coverage: 'partial',
        revision: 'rev-2',
        nextCursor: null,
      );
    }

    await _pumpEvidence(
      tester,
      reader: reader,
      messages: [partial, unavailable],
      size: const Size(720, 640),
    );
    await _toggleActivity(tester, partial.id);
    await _toggleActivity(tester, unavailable.id);
    await _captureEvidence(tester, 'workcard-tree-unavailable-partial');
    expect(find.byKey(const Key('prism-tree-unavailable')), findsOneWidget);
    expect(find.byKey(const Key('prism-tree-usage')), findsNothing);
  });

  testWidgets(
    'workcard shares micro-translucent MessagingAgentBubble surface and agent-bubble column width',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final message = _workcardMessage(
        status: RoomWorkStatus.completed,
        text: 'Completed audit.',
      );
      Future<PrismTreePage> reader(
        String conversationId,
        String runId, {
        String? cursor,
      }) async => prismTreeUnavailable;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [prismTreeReaderProvider.overrideWithValue(reader)],
          child: _testApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 880,
                  child: DynamicRoomWorkcard(
                    key: ValueKey(message.id),
                    message: message,
                    conversationId: 'room',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final surfaceFinder = find.byKey(
        Key('dynamic-room-workcard-surface-${message.id}'),
      );
      expect(surfaceFinder, findsOneWidget);
      expect(tester.widget(surfaceFinder), isA<MessagingAgentBubble>());
      // Matches full-width agent bubble column (880 - 34 trailing action gutter = 846)
      // instead of clamping at 600px.
      expect(tester.getSize(surfaceFinder).width, 846);
    },
  );

  testWidgets(
    'inner markdown and native activity scroll hand off to reversed outer conversation list at boundary',
    (tester) async {
      final outerController = ScrollController();
      addTearDown(outerController.dispose);
      final longMarkdown = List<String>.generate(
        40,
        (index) => 'Paragraph line $index of detailed specialist report.',
      ).join('\n\n');
      final message = _workcardMessage(
        status: RoomWorkStatus.completed,
        text: longMarkdown,
      );
      Future<PrismTreePage> reader(
        String conversationId,
        String runId, {
        String? cursor,
      }) async => (
        nodes: <PrismNode>[
          (
            id: 'root',
            parentId: null,
            label: 'Session',
            state: 'completed',
            usage: null,
            coverage: 'observed',
          ),
          for (var index = 0; index < 14; index += 1)
            (
              id: 'tool-$index',
              parentId: 'root',
              label: 'Tool step $index',
              state: 'completed',
              usage: null,
              coverage: 'observed',
            ),
        ],
        rollup: null,
        coverage: 'observed',
        revision: 'rev-scroll',
        nextCursor: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [prismTreeReaderProvider.overrideWithValue(reader)],
          child: _testApp(
            home: Scaffold(
              body: ListView(
                controller: outerController,
                reverse: true,
                children: [
                  const SizedBox(height: 500),
                  DynamicRoomWorkcard(
                    key: ValueKey(message.id),
                    message: message,
                    conversationId: 'room',
                  ),
                  const SizedBox(height: 500),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Position outer reversed list at 300px so scrolling down (toward 0) and
      // scrolling up (toward maxScrollExtent) both have runway.
      outerController.jumpTo(300);
      await tester.pumpAndSettle();

      final markdownFinder = find.byKey(
        Key('dynamic-room-workcard-markdown-body-${message.id}'),
      );
      expect(markdownFinder, findsOneWidget);

      // Workcard Markdown renders inline without an inner scroll trap:
      // scrolling to the top (maxScrollExtent) and then swiping back down
      // directly moves the outer reversed conversation list smoothly with zero
      // snap-back!
      outerController.jumpTo(outerController.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final atTop = outerController.offset;
      expect(atTop, greaterThan(0));

      await tester.dragFrom(const Offset(400, 300), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(outerController.offset, lessThan(atTop - 100));

      // Expand large (>8 rows) native activity tree and verify boundary handoff.
      outerController.jumpTo(450);
      await tester.pumpAndSettle();
      await _toggleActivity(tester, message.id);
      await tester.ensureVisible(
        find.byKey(const Key('prism-tree-list-run-1')),
      );
      await tester.pumpAndSettle();
      final treeFinder = find.byKey(const Key('prism-tree-list-run-1'));
      expect(treeFinder, findsOneWidget);

      final beforeTreeTopDrag = outerController.offset;
      await tester.drag(treeFinder, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(outerController.offset, greaterThan(beforeTreeTopDrag));

      final beforeTreeBottomHandoff = outerController.offset;
      await tester.drag(treeFinder, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(outerController.offset, lessThan(beforeTreeBottomHandoff));
    },
  );

  testWidgets(
    'unredacted plaintext tool details, transcript disclosure, global pretty print, and prism hover hash truncation work end to end',
    (tester) async {
      final page = parsePrismTreeResponse('run-1', <String, dynamic>{
        'runId': 'run-1',
        'nativeTree': <String, dynamic>{
          'coverage': 'observed',
          'revision': 'rev-plain',
          'records': <Map<String, dynamic>>[
            {'kind': 'user', 'text': 'Inspect events.rs line 370-455'},
            {'kind': 'tool-call', 'text': 'exec_command: rg CHUNK_THROTTLE'},
            {'kind': 'tool-result', 'text': 'CHUNK_THROTTLE_MS = 250'},
            {'kind': 'assistant', 'text': 'Confirmed 250ms throttle.'},
          ],
          'nodes': <Map<String, dynamic>>[
            {
              'id': 'root',
              'parentId': null,
              'label': 'Session',
              'state': 'completed',
              'coverage': 'observed',
            },
            {
              'id': 'tool-1',
              'parentId': 'root',
              'label': 'Tool · exec_command: rg CHUNK_THROTTLE events.rs',
              'state': 'completed',
              'coverage': 'observed',
              'detail': {
                'toolName': 'exec_command',
                'input': 'rg -n CHUNK_THROTTLE_MS crates/licoup/src/events.rs',
                'output': '372: const CHUNK_THROTTLE_MS: u64 = 250;',
              },
            },
          ],
        },
      });

      final message = AgentConversationMessage(
        id: 'dynamic-room-workcard:run-1',
        stableIdentity: 'dynamic-room-workcard:run-1',
        role: 'event',
        text: 'Confirmed 250ms throttle.',
        createdAt: '',
        cardType: 'dynamic-room.workcard',
        cardTitle: 'Completed',
        workcard: (model: 'gpt-6.3-astra', status: RoomWorkStatus.completed),
        runtimeModel: 'gpt-6.3-astra',
        runtimeReasoningEffort: 'xhigh',
        prismRunId: 'run-1',
        participantAgentId: 'codex',
        participantLabel: 'Codex',
      );

      await _pumpCard(
        tester,
        message: message,
        reader: (_, _, {cursor}) async => page,
      );
      // Global pretty print converts persisted raw model + effort IDs to clean titles.
      expect(find.text('GPT-6.3 Astra'), findsOneWidget);
      expect(find.text('XHigh'), findsOneWidget);

      await _toggleActivity(tester, message.id);
      expect(
        find.text('Tool · exec_command: rg CHUNK_THROTTLE events.rs'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('prism-tree-node-tool-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('prism-node-detail-tool-1')), findsOneWidget);
      expect(
        find.textContaining(
          'rg -n CHUNK_THROTTLE_MS crates/licoup/src/events.rs',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('372: const CHUNK_THROTTLE_MS: u64 = 250;'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('prism-plaintext-transcript')));
      await tester.pumpAndSettle();
      expect(find.text('Inspect events.rs line 370-455'), findsOneWidget);

      // Verify composite model+effort fallback in global Pretty Print (e.g. Devin swe-2-flash-high).
      final devinPretty = prettyPrintPersistedModelAndEffort(
        target: TargetCandidate.synthesizedHistory('devin'),
        rawModel: 'swe-2-flash-high',
        rawEffort: '',
        formatEffort: LicoStrings.forLocale(
          const Locale('en'),
        ).reasoningEffortOptionLabel,
      );
      expect(devinPretty.modelLabel, 'SWE-2 Flash');
      expect(devinPretty.effortLabel, 'High');

      // Verify hover prism-* dialogue hash truncation & reserved ID suppression.
      expect(
        formatMessagingHoverConversationId(
          'prism-8f3c2a91e4b7d0651122334455667788',
        ),
        'prism-8f3c2a91e4…',
      );
      expect(formatMessagingHoverConversationId('lico-group-default'), isEmpty);
    },
  );
}
