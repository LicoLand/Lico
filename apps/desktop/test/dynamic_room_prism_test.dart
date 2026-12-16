import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/features/conversations/client_conversation_controller.dart';
import 'package:licoup/src/contracts/agent_conversation_tab_activity.dart';
import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/conversation_native_port.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_contact_list.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/layout/layout_agents_strategy.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/conversation_projection.dart';
import 'package:licoup/src/presentation/presentation_semantics.dart';

import 'layout/fixtures/layout_destination_presentation_fixture.dart';
import 'support/canonical_group/canonical_group_binding_fixture.dart';

void main() {
  final seat = find.byKey(const Key('dynamic-room-active-seat-codex'));
  final recent = find.byKey(const Key('dynamic-room-recent-cast'));
  final toggle = find.byKey(const Key('canonical-group-assistant-toggle'));

  test(
    'roster accepts configured and detected specialists and custom model slots',
    () {
      final agents = RoomSpecialist.fromRoster({'specialists': _specialists});
      expect(agents.map((item) => item.agentId), [
        'codex',
        'devin',
        'opencode',
      ]);
      expect(agents.first.models, ['gpt-6-luna']);
      expect(agents[1].models, isEmpty);
      expect(agents[2].models, ['openai/gpt-6-luna']);
    },
  );

  for (final id in ['codex', 'devin', 'opencode']) {
    testWidgets(
      'room picker submits $id with model, effort, scope and continuity',
      (tester) async {
        final room = _Room(tester)..legacyRoster = id == 'opencode';
        await room.show(connectController: true);
        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        Finder control(String key) => find.byKey(Key('prism-$key'));
        await tap(control('open-summon'));
        final rosters = room.calls
            .where((c) => c['action'] == 'conversation.room.roster')
            .toList();
        expect(rosters.first['refreshModels'], isTrue);
        expect(rosters.length, room.legacyRoster ? 2 : 1);
        if (room.legacyRoster) {
          expect(rosters.last.containsKey('refreshModels'), isFalse);
        }
        expect(
          tester.widget<FilledButton>(control('confirm-summon')).onPressed,
          isNull,
        );
        if (id != 'codex') {
          await tap(control('specialist'));
          expect(find.text('Unavailable target'), findsNothing);
          await tap(find.text(id == 'devin' ? 'Devin' : 'OpenCode').last);
        }
        final model = switch (id) {
          'codex' => 'gpt-6-luna',
          'devin' => 'swe-2-flash-high',
          _ => 'openai/custom-next',
        };
        if (id == 'codex') {
          await tap(control('catalog'));
          await tap(find.text(model).last);
        } else {
          await tester.enterText(control('model'), model);
        }
        await tap(control('effort-$id'));
        for (final effort in ['low', 'medium', 'high', 'xhigh', 'max']) {
          expect(find.text(effort), findsWidgets);
        }
        await tap(find.text('max').last);
        await tap(control('posture'));
        await tap(find.text('Stage Workcard').last);
        await tap(control('fresh-session'));
        if (id == 'devin') await tap(control('read-only'));
        await tester.enterText(control('prompt'), '  Review the plan  ');
        await tester.pump();
        await tap(control('confirm-summon'));
        expect(find.byKey(const Key('prism-specialist-picker')), findsNothing);
        expect(
          room.calls
              .where((c) => c['action'] == 'conversation.room.summon')
              .single,
          {
            'action': 'conversation.room.summon',
            'conversationId': 'room',
            'agentId': id,
            'prompt': 'Review the plan',
            'posture': 'workcard',
            'model': model,
            'reasoningEffort': 'max',
            'freshSession': true,
            'readOnly': id != 'devin',
          },
        );
        expect(room.calls.last['action'], 'conversation.events.page');
      },
    );
  }

  testWidgets('failed speech and collapsed cards use concrete failure fields', (
    tester,
  ) async {
    final room = _Room(tester);
    room.add(
      'specialist-turn',
      text: 'could not complete the task',
      fields: {
        'ok': false,
        'failure': {'message': 'Model not available', 'code': 'bad_model'},
      },
    );
    room.add(
      'specialist-turn',
      posture: 'workcard',
      id: 'card',
      text: 'completed',
      fields: {
        'ok': false,
        'failure': {'message': 'Permission denied', 'code': 'scope_denied'},
      },
    );
    room.add(
      'specialist-turn',
      posture: 'workcard',
      id: 'other',
      fields: {
        'ok': false,
        'failure': {'code': 'missing_model'},
      },
    );
    await room.show();
    expect(
      find.textContaining('Model not available', findRichText: true),
      findsWidgets,
    );
    expect(
      find.textContaining('could not complete the task', findRichText: true),
      findsNothing,
    );
    expect(find.text('Permission denied'), findsOneWidget);
    expect(find.text('missing_model'), findsOneWidget);
  });

  testWidgets('quiet room uses the Prism controls, not a member counter', (
    tester,
  ) async {
    final room = _Room(tester);
    await room.show(configured: false);
    expect(find.text('Configure your Assistant'), findsWidgets);
    expect(find.textContaining('1 member'), findsNothing);
    await room.show();
    expect(
      find.text('Assistant online · Summons specialists on demand'),
      findsOneWidget,
    );
    expect(find.textContaining('2 members'), findsNothing);
    expect(find.byKey(const Key('dynamic-room-stage-bar')), findsNothing);
    final capsule = find.byKey(const Key('canonical-group-prism-capsule'));
    final picker = find.byKey(const Key('canonical-group-strategy-picker'));
    expect(find.descendant(of: capsule, matching: picker), findsOneWidget);
    expect(find.descendant(of: capsule, matching: toggle), findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(room.opened, ['r1']);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Your Assistant is paused'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('canonical-group-assistant-control')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('assistant-configuration-dialog')),
      findsOneWidget,
    );
  });

  testWidgets(
    'speech uses localized notice and attributed bubble; cast toggles the roster',
    (tester) async {
      final room = _Room(tester);
      room.add('summon', text: '旧通知');
      await room.show(docked: true);
      expect(seat, findsOneWidget);
      expect(recent, findsNothing);
      expect(find.text('Assistant summoned Builder to speak'), findsOneWidget);
      expect(find.text('旧通知'), findsNothing);
      room.add('specialist-turn', text: 'Choose the first option.');
      await room.show(docked: true);
      expect(find.text('Builder'), findsOneWidget);
      expect(find.text('Summoned specialist'), findsOneWidget);
      expect(
        find.textContaining('Choose the first option.', findRichText: true),
        findsWidgets,
      );
      expect(seat, findsNothing);
      expect(find.text('Recent Cast · 1'), findsOneWidget);
      final handle = find.byKey(
        const Key('canonical-group-members-resize-handle'),
      );
      expect(handle, findsNothing);
      await tester.tap(recent);
      await tester.pumpAndSettle();
      expect(handle, findsOneWidget);
      await tester.tap(recent);
      await tester.pumpAndSettle();
      expect(handle, findsNothing);
      await room.show(docked: true, chinese: true);
      expect(find.text('主理人传唤了 Builder 入席发言'), findsOneWidget);
      expect(find.text('受邀专员'), findsOneWidget);
    },
  );

  testWidgets(
    'a plain follow-up addresses only the Assistant after one speech turn',
    (tester) async {
      final room = _Room(tester);
      room.add('summon');
      room.add('specialist-turn', text: 'Single reply.');
      await room.show(connectController: true);
      expect(recent, findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Continue the plan');
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('agent-conversation-composer-send')),
      );
      await tester.pumpAndSettle();
      final post = room.fixture.lastPost!;
      expect(post.addressedMembershipIds, ['claude-code']);
      expect(post.dispatchCanonical, isTrue);
      expect(post.suppressAssistant, isFalse);
      expect(
        room.calls
            .where((call) => call['action'] == 'conversation.message.post')
            .single['content'],
        'Continue the plan',
      );
      expect(
        room.calls
            .where(
              (call) => call['action'] == 'conversation.dispatch.after-post',
            )
            .single,
        {
          'action': 'conversation.dispatch.after-post',
          'conversationId': 'room',
          'eventId': 'follow-up',
          'suppressAssistant': false,
        },
      );
      expect(seat, findsNothing);
      expect(recent, findsOneWidget);
    },
  );

  testWidgets('an escalation is a non-blocking workcard badge, not a prompt', (
    tester,
  ) async {
    final room = _Room(tester);
    room.add(
      'specialist-turn',
      posture: 'workcard',
      text: 'Check pending',
      fields: {
        'ok': false,
        'escalation': {
          'kind': 'boundary',
          'specialist': 'codex',
          'reason': 'scope review',
          'requestedScope': ['new-area'],
        },
      },
    );
    await room.show();
    expect(find.text('Escalated to Assistant'), findsOneWidget);
    expect(find.textContaining('new-area'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('canonical-group-assistant-status-paused')),
      findsOneWidget,
    );
    await room.show(chinese: true);
    expect(find.text('已请示主理人'), findsOneWidget);
  });

  testWidgets(
    'workcard breathes while active and hides execution until expanded',
    (tester) async {
      final room = _Room(tester);
      room.add('summon', posture: 'workcard');
      await room.show(motion: true);
      expect(seat, findsOneWidget);
      expect(find.text('Stage Workcard'), findsOneWidget);
      expect(find.text('Assistant summoned Builder to work'), findsOneWidget);
      expect(find.text('Working'), findsOneWidget);
      final dot = find
          .descendant(of: seat, matching: find.byType(FadeTransition))
          .last;
      final opacity = tester.widget<FadeTransition>(dot).opacity;
      final before = opacity.value;
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity.value, isNot(before));
      room.add(
        'specialist-turn',
        posture: 'workcard',
        text: 'Build output',
        fields: {
          'changedFiles': ['first.txt', 'second.txt'],
          'diffStat': 'first.txt | 1 +\nsecond.txt | 2 --\n+1 −2',
        },
      );
      await room.show();
      expect(seat, findsNothing);
      expect(recent, findsOneWidget);
      expect(find.text('Stage Workcard'), findsOneWidget);
      expect(find.text('2 files changed · +1 −2'), findsOneWidget);
      expect(find.text('Build output'), findsNothing);
      expect(
        find.byKey(const Key('messaging-agent-message-group')),
        findsNothing,
      );
      await tester.tap(find.text('Stage Workcard'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Build output', findRichText: true),
        findsWidgets,
      );
      await tester.tap(find.text('Stage Workcard'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Build output', findRichText: true),
        findsNothing,
      );
    },
  );

  testWidgets(
    'overlapping summons, quiet backstage completion, and promotion in Chinese',
    (tester) async {
      final room = _Room(tester);
      await room.show(chinese: true);
      expect(find.text('主理人在线 · 按需传唤专员'), findsOneWidget);
      expect(find.textContaining('1 人'), findsNothing);
      room.add('summon', posture: 'backstage', text: 'scout prompt');
      room.add('summon', posture: 'workcard', id: 'second');
      room.add(
        'specialist-turn',
        posture: 'backstage',
        text: 'private evidence',
      );
      await room.show(chinese: true);
      expect(seat, findsOneWidget);
      expect(find.textContaining('scout prompt'), findsNothing);
      expect(find.textContaining('private evidence'), findsNothing);
      expect(find.text('驻场工位卡'), findsOneWidget);
      room.add(
        'specialist-turn',
        posture: 'workcard',
        id: 'second',
        fields: {
          'ok': false,
          'failure': {'code': 'scope_violation'},
        },
      );
      room.add(
        'sandbox.promoted',
        fields: {
          'promotedFiles': ['one.txt'],
        },
        text: 'legacy promotion',
      );
      await room.show(chinese: true);
      expect(seat, findsNothing);
      expect(find.text('曾参与 · 1'), findsOneWidget);
      expect(find.text('主理人已合并沙箱变更（1 个文件）'), findsOneWidget);
      expect(find.text('legacy promotion'), findsNothing);
      expect(find.text('处理失败'), findsOneWidget);
      await tester.tap(find.text('驻场工位卡'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('scope_violation', findRichText: true),
        findsWidgets,
      );
      await room.show();
      expect(
        find.text('Assistant promoted sandbox changes (1 file)'),
        findsOneWidget,
      );
    },
  );

  testWidgets('live streams stay private for backstage and workcard summons', (
    tester,
  ) async {
    final room = _Room(tester);
    room.add('summon', posture: 'backstage');
    await room.show(waiting: true, live: true);
    expect(seat, findsOneWidget);
    expect(
      find.byKey(const Key('messaging-agent-message-group')),
      findsNothing,
    );
    expect(find.byKey(const Key('conversation-domain-notice')), findsNothing);
    room.add('specialist-turn', posture: 'backstage');
    room.add('summon', posture: 'workcard', id: 'other');
    await room.show(waiting: true, live: true);
    expect(
      find.byKey(const Key('messaging-agent-message-group')),
      findsNothing,
    );
    expect(find.text('Stage Workcard'), findsOneWidget);
    room.add('specialist-turn', posture: 'workcard', id: 'other');
    await room.show(waiting: true, live: true);
    expect(
      find.byKey(const Key('messaging-agent-message-group')),
      findsOneWidget,
    );
  });

  testWidgets(
    'a waiting membership holds the stage after completion, unlike an idle seat',
    (tester) async {
      final room = _Room(tester);
      room.add('specialist-turn', text: 'Finished');
      await room.show(waiting: true);
      expect(seat, findsOneWidget);
      expect(recent, findsNothing);
      await room.show();
      expect(seat, findsNothing);
      expect(recent, findsOneWidget);
    },
  );

  testWidgets('sidebar shows activity only for the selected room', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        MessagingContactList(
          targets: const [],
          sessionsByAgent: const {},
          selectedAgentId: '',
          selectedGroupConversationId: 'room',
          activeGroupSeats: 1,
          groupConversations: [
            for (final id in ['room', 'quiet'])
              ClientConversationSummary.fromJson({
                'id': id,
                'title': id,
                'hasLocalOwner': true,
                'isGroup': true,
                'memberAgentIds': [if (id == 'room') 'claude-code'],
              }),
          ],
          activityFor: (_) => AgentConversationTabActivity.none,
          onSelectAgent: (_) {},
          onNewConversation: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('On stage · 1'), findsOneWidget);
    expect(find.text('Prism dynamic room'), findsOneWidget);
    expect(find.textContaining('1 member'), findsNothing);
  });
}

Widget _app(
  Widget child, {
  bool docked = false,
  bool chinese = false,
  bool motion = false,
}) => MaterialApp(
  theme: buildLicoTheme(
    platformBrightness: Brightness.dark,
  ).copyWith(platform: TargetPlatform.macOS),
  locale: Locale(chinese ? 'zh' : 'en'),
  supportedLocales: LicoStrings.supportedLocales,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: !motion),
      child: FixtureLayoutPresentationScope(
        agents: docked
            ? const FixtureLayoutAgentsPresentation.docked()
            : const FixtureLayoutAgentsPresentation(),
        child: LayoutAgentsStrategyScope(
          strategy: const AgentsPresentationStrategy.messaging(),
          child: Scaffold(body: child),
        ),
      ),
    ),
  ),
);

const _specialists = [
  {
    'agentId': 'codex',
    'displayName': 'Codex',
    'status': 'configured',
    'models': [
      {'id': 'gpt-6-luna'},
    ],
  },
  {
    'agentId': 'devin',
    'displayName': 'Devin',
    'status': 'detected',
    'configured': false,
    'models': <Object>[],
  },
  {
    'agentId': 'opencode',
    'displayName': 'OpenCode',
    'status': 'detected',
    'models': ['openai/gpt-6-luna'],
  },
  {
    'agentId': 'other',
    'displayName': 'Unavailable target',
    'status': 'unavailable',
  },
];

class _Room implements ClientConversationNativePort {
  _Room(this.tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 740);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(controller.dispose);
    addTearDown(fixture.close);
  }

  final WidgetTester tester;
  late final controller = ClientConversationController(native: this);
  final calls = <Map<String, dynamic>>[];
  late Map<String, dynamic> snapshot;
  bool legacyRoster = false;

  @override
  Future<Map<String, dynamic>> executeClientConversation(
    ClientConversationCommand command,
  ) async {
    calls.add(command.payload);
    if (legacyRoster &&
        command.action == 'conversation.room.roster' &&
        command.payload.containsKey('refreshModels')) {
      return {
        'ok': false,
        'error': {'code': 'invalid_request'},
      };
    }
    return {
      'ok': true,
      'result': switch (command.action) {
        'conversation.room.roster' => {'specialists': _specialists},
        'conversation.room.summon' => {'ok': true},
        'conversation.get' => snapshot,
        'conversation.list' => [snapshot],
        'conversation.events.page' => {
          'events': events,
          'totalCount': events.length,
        },
        'conversation.message.post' => {
          'event': {'id': 'follow-up'},
        },
        'conversation.dispatch.after-post' => {
          'turns': <Map<String, dynamic>>[],
        },
        _ => <String, dynamic>{},
      },
    };
  }

  late final fixture = CanonicalGroupBindingFixture(
    controller: controller,
    targets: const [],
  );
  final events = <Map<String, dynamic>>[];
  final opened = <String?>[];

  void add(
    String kind, {
    String id = 'first',
    String posture = 'speech',
    String text = '',
    Map<String, dynamic> fields = const {},
  }) {
    final n = events.length + 1;
    final result = kind == 'specialist-turn';
    events.add({
      'id': 'event-$n',
      'sequence': n,
      'conversationId': 'room',
      'authorMembershipId': result ? 'codex' : 'claude-code',
      'kind': result && posture != 'backstage' ? 'message' : 'availability',
      'createdAtUnixMs': 1000 * n,
      'finalized': true,
      'parts': [
        {'kind': 'metadata', 'content': '{"unrelated":true}'},
        if (text.isNotEmpty) {'kind': 'text', 'content': text},
        {
          'kind': 'metadata',
          'content': jsonEncode({
            'kind': 'dynamic-room.$kind',
            'sandboxId': 'sandbox',
            if (kind != 'sandbox.promoted') ...{
              'agentId': 'codex',
              'membershipId': 'codex',
              'displayName': 'Builder',
              'posture': posture,
              'summonId': id,
              'model': 'example',
              if (result) 'ok': true,
            },
            ...fields,
          }),
        },
      ],
    });
  }

  Future<void> show({
    bool docked = false,
    bool configured = true,
    bool chinese = false,
    bool motion = false,
    bool waiting = false,
    bool live = false,
    bool connectController = false,
  }) async {
    snapshot = {
      'id': 'room',
      'title': 'Design',
      'isGroup': true,
      if (!connectController) 'strategyRevision': 'r1',
      'eventCount': events.length,
      if (configured) 'assistantMembershipId': 'claude-code',
      'memberships': [
        for (final id in [
          'owner',
          if (configured) 'claude-code',
          if (events.isNotEmpty) 'codex',
        ])
          {
            'id': id,
            'status': 'active',
            'access': id == 'owner' ? 'owner' : 'member',
            'principal': {
              'id': id,
              'kind': id == 'owner' ? 'human' : 'agent',
              'displayName': id,
              if (id != 'owner') 'agentId': id,
            },
          },
      ],
    };
    if (connectController) {
      await controller.selectConversation('room');
    }
    final conversation = ClientConversation.fromJson(snapshot);
    await tester.pumpWidget(
      _app(
        CanonicalGroupConversationPane(
          framed: false,
          conversation: fixture.conversation,
          agents: fixture.agents,
          canonical: connectController
              ? fixture.canonical
              : CanonicalConversationProjection(
                  conversationId: 'room',
                  conversation: conversation,
                  events: const [],
                  canonicalEvents: events.map(ClientConversationEvent.fromJson),
                  hasEarlier: false,
                  phase: PresentationPhase.ready,
                ),
          turns: PersistentTurnProjection(
            conversationId: 'room',
            memberships: [
              if (waiting)
                MembershipTurnProjection(
                  membershipId: 'codex',
                  agentLabel: 'Builder',
                  phase: PersistentTurnPhase.waiting,
                  inputEnabled: true,
                  liveParts: const [],
                  turnHandle: 'live',
                  messages: [
                    if (live)
                      const AgentConversationMessage(
                        id: 'stream',
                        role: 'assistant',
                        text: 'Streaming...',
                        createdAt: '',
                      ),
                  ],
                ),
            ],
          ),
          composer: fixture.composer,
          attachments: fixture.attachments,
          onOpenAcativa: (revision) async => opened.add(revision),
        ),
        docked: docked,
        chinese: chinese,
        motion: motion,
      ),
    );
    if (motion) {
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
  }
}
