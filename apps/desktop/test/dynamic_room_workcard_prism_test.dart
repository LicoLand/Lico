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
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/dynamic_room_workcard.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation_failure_notice.dart';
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

Future<void> _expandCard(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(Key('dynamic-room-workcard-toggle-$id')));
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
  testWidgets('empty running workcard expands and loads its tree lazily', (
    tester,
  ) async {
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

    final message = _workcardMessage();
    await _pumpCard(tester, message: message, reader: reader);
    expect(calls, isEmpty);
    expect(find.byKey(const Key('prism-tree-list-run-1')), findsNothing);
    expect(find.byKey(const Key('prism-tree-empty')), findsNothing);

    await _expandCard(tester, message.id);
    expect(calls, [('room', 'run-1', null)]);
    expect(find.byKey(const Key('prism-tree-empty')), findsOneWidget);
    expect(find.text('No native activity yet'), findsOneWidget);
    expect(find.text('Observed'), findsOneWidget);

    await _expandCard(tester, message.id);
    expect(find.byKey(const Key('prism-tree-empty')), findsNothing);
    await _expandCard(tester, message.id);
    expect(calls, hasLength(1));
    expect(find.byKey(const Key('prism-tree-empty')), findsOneWidget);
  });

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
    await _expandCard(tester, message.id);

    expect(
      tester.getSemantics(
        find.byKey(Key('dynamic-room-workcard-semantics-${message.id}')),
      ),
      isSemantics(
        label: 'Builder, Stage Workcard, Working',
        hasExpandedState: true,
        isExpanded: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const Key('prism-tree-node-root'))),
      isSemantics(
        label: 'Session, Running, Observed, Usage unknown',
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
        label: 'Session, Running, Observed, Usage unknown',
        hasExpandedState: true,
        isExpanded: false,
        isButton: true,
        hasTapAction: true,
      ),
    );

    await tester.tap(find.byKey(const Key('prism-tree-node-toggle-root')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prism-tree-node-child')), findsOneWidget);

    await _expandCard(tester, message.id);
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
    await _expandCard(tester, message.id);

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

  testWidgets('partial coverage and missing usage are honest and localized', (
    tester,
  ) async {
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
    await _pumpCard(tester, message: message, reader: reader);
    await _expandCard(tester, message.id);

    expect(find.text('Partial coverage'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('prism-tree-usage'))).data,
      'Usage unknown',
    );
    expect(find.text('Usage unknown'), findsNWidgets(2));
    expect(find.text('Unverified'), findsOneWidget);
    expect(find.text('Input 5'), findsOneWidget);
    expect(find.textContaining('Output 0'), findsNothing);
    expect(find.textContaining('Cache read 0'), findsNothing);

    await _pumpCard(
      tester,
      message: message,
      reader: reader,
      locale: const Locale('zh'),
    );
    await _expandCard(tester, message.id);
    expect(find.text('部分覆盖'), findsOneWidget);
    expect(find.text('用量未知'), findsNWidgets(2));
    expect(find.text('未验证'), findsOneWidget);
  });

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
      await _expandCard(tester, message.id);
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
      await _expandCard(tester, message.id);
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
    await _expandCard(tester, message.value.id);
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
    expect(find.text('Input 9 · Output 4'), findsWidgets);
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
      await _expandCard(tester, message.value.id);
      expect(calls, [('room', 'run-1', null)]);

      message.value = _workcardMessage(
        id: 'dynamic-room-workcard:run-2',
        runId: 'run-2',
      );
      await tester.pumpAndSettle();
      await _expandCard(tester, message.value.id);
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
      await _expandCard(tester, message.value.id);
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
    await _expandCard(tester, message.id);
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
    await _expandCard(tester, partial.id);
    await _expandCard(tester, unavailable.id);
    await _captureEvidence(tester, 'workcard-tree-unavailable-partial');
    expect(find.byKey(const Key('prism-tree-unavailable')), findsOneWidget);
    expect(find.text('Partial coverage'), findsOneWidget);
  });
}
