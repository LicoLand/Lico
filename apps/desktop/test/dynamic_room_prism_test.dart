import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:licoup/src/frontend/shared/ui/message_markdown.dart';
import 'package:licoup/src/frontend/shared/ui/agent_brand_icon.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/dynamic_room_workcard.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/features/conversations/client_conversation_controller.dart';
import 'package:licoup/src/contracts/agent_conversation_tab_activity.dart';
import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/presentation/agents/agents_intent.dart';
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
  testWidgets(
    'warm Assistant and inline pickers request live catalogs without binding the first model',
    (tester) async {
      final room = _Room(tester);
      final target = TargetCandidate(
        target: 'claude-code',
        label: 'Claude Code',
        kind: 'cli',
        status: 'detected',
        configured: true,
        confidence: 1,
        binaryPath: '/fixture/agent',
        adapterStatus: 'implemented',
        adapterCapabilities: const {
          'conversationDriver': 'implemented',
          'conversationProtocol': 'fixture',
          'conversationReadiness': 'ready',
        },
        modelCatalog: const {
          'sources': ['claude-settings'],
          'models': [
            {
              'name': 'cached-first',
              'reasoningEfforts': ['low', 'medium', 'high'],
              'defaultReasoningEffort': 'medium',
            },
            {'name': 'saved-second'},
          ],
        },
      );
      expect(target.hasSelectedAgentModelCatalog, isTrue);
      room.fixture.targets = [target];
      await room.show(connectController: true);
      await tester.tap(
        find.byKey(const Key('canonical-group-assistant-control')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-model-unset')), findsOneWidget);
      expect(find.text('cached-first'), findsOneWidget);
      final first = find.byKey(
        const Key('assistant-configuration-model-claude-code-cached-first'),
      );
      expect(first, findsOneWidget);
      expect(
        find.descendant(of: first, matching: find.byIcon(Icons.check_rounded)),
        findsNothing,
      );
      final requests = room.fixture.agentIntents
          .whereType<RefreshAcativaModelCatalogs>();
      expect(requests.single.agentIds, ['claude-code']);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      room.fixture.agentIntents.clear();
      await tester.enterText(find.byType(TextField), '@');
      await tester.pumpAndSettle();
      expect(requests.first.agentIds, ['claude-code']);
      expect(
        find.byKey(const Key('agent-conversation-mention-claude-code')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('agent-conversation-mention-devin')),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      room.fixture.assistantModel = 'saved-second';
      await room.show(connectController: true);
      await tester.tap(
        find.byKey(const Key('canonical-group-assistant-control')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-model-unset')), findsNothing);
      final saved = find.byKey(
        const Key('assistant-configuration-model-claude-code-saved-second'),
      );
      expect(
        find.descendant(of: saved, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
      );
      await tester.tap(first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('assistant-configuration-save')));
      await tester.pump();
      final update = room.fixture.agentIntents
          .whereType<UpdateAcativaAssistantProfile>()
          .single;
      expect(update.modelId, 'cached-first');
      expect(update.reasoningEffort, isEmpty);
    },
  );
  testWidgets('inline model choices are lazy in a narrow room', (tester) async {
    final room = _Room(tester);
    tester.view.physicalSize = const Size(390, 740);
    room.fixture.targets = [
      TargetCandidate(
        target: 'claude-code',
        label: 'Claude Code',
        kind: 'cli',
        status: 'detected',
        configured: true,
        confidence: 1,
        binaryPath: '/fixture/agent',
        adapterStatus: 'implemented',
        adapterCapabilities: const {
          'conversationDriver': 'implemented',
          'conversationProtocol': 'fixture',
          'conversationReadiness': 'ready',
        },
        modelCatalog: {
          'sources': ['claude-settings'],
          'models': [
            for (var i = 0; i < 2000; i++) {'name': 'model-$i'},
          ],
        },
      ),
    ];
    await room.show(connectController: true);
    await tester.enterText(find.byType(TextField), '@cla');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('room-mention-model-claude-code')));
    await tester.pumpAndSettle();
    final first = find.byKey(
      const Key('room-mention-choice-model-claude-code-model-0'),
    );
    expect(first, findsOneWidget);
    expect(
      find.byKey(
        const Key('room-mention-choice-model-claude-code-model-1999'),
        skipOffstage: false,
      ),
      findsNothing,
    );
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(room.controller.draft, '@cla');
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 720.0, 1040.0]) {
    testWidgets('members toggle stays fixed on a $width point room', (
      tester,
    ) async {
      final room = _Room(tester);
      tester.view.physicalSize = Size(width, 740);
      room.add(
        'specialist-turn',
        id: 'ended',
        text: 'Reviewed',
        fields: {'agentId': 'devin', 'membershipId': 'devin'},
      );
      room.add('summon');
      await room.show(docked: true, recentMember: true);
      expect(seat, findsOneWidget);
      expect(recent, findsOneWidget);
      final control = find.byKey(const Key('canonical-group-members-toggle'));
      final panel = find.byKey(const Key('canonical-group-members-panel'));
      final center = tester.getCenter(control);
      expect(center.dx, greaterThan(width - 80));
      for (var i = 0; i < 4; i++) {
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(tester.getCenter(control), center);
        expect(panel, i.isEven ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  }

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

  for (final remount in [false, true]) {
    testWidgets(
      'same specialist keeps distinct overrides across restored room drafts (remount: $remount)',
      (tester) async {
        final room = _Room(tester);
        final drafts = <String, String>{};
        Future<void> open(String id) async {
          final previous = room.controller.selectedConversationId;
          if (previous.isNotEmpty) drafts[previous] = room.controller.draft;
          await room.show(
            connectController: true,
            roomId: id,
            restoredDraft: drafts[id] ?? '',
          );
        }

        Future<void> tap(String key) async {
          await tester.tap(find.byKey(Key(key)));
          await tester.pumpAndSettle();
        }

        Future<void> compose(String id, String model, String effort) async {
          await open(id);
          await tester.enterText(find.byType(TextField), 'Review @co');
          await tester.pumpAndSettle();
          await tap('room-mention-model-codex');
          await tap('room-mention-choice-model-codex-$model');
          await tap('room-mention-effort-codex');
          await tap('room-mention-choice-codex-$effort');
          await tap('agent-conversation-mention-codex');
          expect(room.controller.draft, 'Review @Codex ');
        }

        Future<void> send(String id, String model, String effort) async {
          await open(id);
          expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            'Review @Codex ',
          );
          await tap('agent-conversation-composer-send');
          final post = room.fixture.lastPost!;
          expect(post.conversationId, 'group:$id');
          expect(post.mentions.single.toJson(), {
            'agentId': 'codex',
            'displayName': 'Codex',
            'model': model,
            'reasoningEffort': effort,
          });
        }

        await compose('room', 'gpt-6-luna', 'max');
        await compose('room-b', 'alternate', 'low');
        if (remount) {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          expect(find.byType(CanonicalGroupConversationPane), findsNothing);
        }
        await send('room', 'gpt-6-luna', 'max');
        await send('room-b', 'alternate', 'low');
        await open('room');
        expect(room.controller.draft, isEmpty);
        await tester.enterText(find.byType(TextField), '@Codex typed manually');
        await tester.pump();
        await tap('agent-conversation-composer-send');
        expect(room.fixture.lastPost!.mentions, isEmpty);
      },
    );
  }

  for (final input in ['tap', 'tab', 'enter', 'delete']) {
    testWidgets('inline model and effort survive $input mention selection', (
      tester,
    ) async {
      final room = _Room(tester)..legacyRoster = input == 'tab';
      await room.show(connectController: true);
      final field = find.byType(TextField);
      final popup = find.byKey(
        const Key('agent-conversation-mention-suggestions'),
      );
      expect(find.byKey(const Key('prism-open-summon')), findsNothing);
      await tester.enterText(field, 'Review @co');
      await tester.pumpAndSettle();
      expect(popup, findsOneWidget);
      expect(
        find.byKey(const Key('agent-conversation-mention-codex')),
        findsOneWidget,
      );
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      await tap('room-mention-model-codex');
      await tap('room-mention-choice-model-codex-gpt-6-luna');
      expect(popup, findsOneWidget);
      expect(room.controller.draft, 'Review @co');
      await tap('room-mention-effort-codex');
      await tap('room-mention-choice-codex-max');
      expect(popup, findsOneWidget);
      expect(room.controller.draft, 'Review @co');
      if (input == 'tap' || input == 'delete') {
        await tester.tap(find.text('@codex'));
      } else {
        await tester.sendKeyEvent(
          input == 'tab' ? LogicalKeyboardKey.tab : LogicalKeyboardKey.enter,
        );
      }
      await tester.pumpAndSettle();
      expect(room.controller.draft, 'Review @Codex ');
      expect(popup, findsNothing);
      expect(
        room.calls.any((c) => c['action'] == 'conversation.message.post'),
        isFalse,
      );
      final draft = input == 'delete'
          ? 'Review without a specialist'
          : 'Review @Codex this change';
      await tester.enterText(field, draft);
      await tester.pump();
      await tap('agent-conversation-composer-send');
      final post = room.calls
          .where((c) => c['action'] == 'conversation.message.post')
          .single;
      expect(post['content'], draft);
      if (input == 'delete') {
        expect(post.containsKey('mentions'), isFalse);
      } else {
        expect(post['mentions'], [
          {
            'agentId': 'codex',
            'displayName': 'Codex',
            'model': 'gpt-6-luna',
            'reasoningEffort': 'max',
          },
        ]);
      }
      expect(
        room.calls.where(
          (c) => c['action'] == 'conversation.dispatch.after-post',
        ),
        hasLength(1),
      );
      expect(
        room.calls.any((c) => c['action'] == 'conversation.room.summon'),
        isFalse,
      );
      final reads = room.calls.where(
        (c) => c['action'] == 'conversation.room.roster',
      );
      expect(reads.first['refreshModels'], true);
      expect(reads.length, room.legacyRoster ? 2 : 1);
      if (input == 'tap') {
        await room.show(connectController: true);
        await tester.enterText(field, '@Codex another turn');
        await tester.pump();
        await tap('agent-conversation-composer-send');
        final next = room.calls.where(
          (c) => c['action'] == 'conversation.message.post',
        );
        expect(next, hasLength(2));
        expect(next.last.containsKey('mentions'), isFalse);
      }
    });
  }

  testWidgets(
    'unjoined detected agent with an empty catalog can receive a custom model',
    (tester) async {
      final room = _Room(tester);
      await room.show(connectController: true);
      await tester.enterText(find.byType(TextField), '@dev');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-mention-model-devin')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('room-mention-custom-devin')),
        'swe-2-flash-high',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('@devin'));
      await tester.pumpAndSettle();
      expect(room.controller.draft, '@Devin ');
      await tester.enterText(find.byType(TextField), '@Devin run checks');
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('agent-conversation-composer-send')),
      );
      await tester.pumpAndSettle();
      expect(
        room.calls
            .where((c) => c['action'] == 'conversation.message.post')
            .single['mentions'],
        [
          {
            'agentId': 'devin',
            'displayName': 'Devin',
            'model': 'swe-2-flash-high',
          },
        ],
      );
    },
  );

  testWidgets(
    'blackboard rejects other rooms, NUL and UTF-8 overflow before writing',
    (tester) async {
      final room = _Room(tester);
      await room.show(connectController: true);
      Future<RoomBlackboard> save(String id, String text) =>
          room.controller.writeRoomBlackboard(
            id,
            expectedRevision: 1,
            content: text,
            clear: false,
          );
      await expectLater(save('elsewhere', 'note'), throwsA(isA<Exception>()));
      await expectLater(save('room', 'a\x00b'), throwsA(isA<Exception>()));
      await expectLater(save('room', 'é' * 16385), throwsA(isA<Exception>()));
      expect(
        room.calls.where(
          (c) => c['action'] == 'conversation.room.blackboard.write',
        ),
        isEmpty,
      );
      expect((await save('room', 'é' * 16384)).revision, 2);
      room.board['conversationId'] = 'different';
      await expectLater(
        room.controller.readRoomBlackboard('room'),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'blackboard follows author revisions, protects drafts and clears explicitly',
    (tester) async {
      final room = _Room(tester);
      await room.show(connectController: true, docked: true);
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      await tap('canonical-group-blackboard');
      expect(find.text('Revision 1 · Updated by Assistant'), findsOneWidget);
      expect(
        find.textContaining('First note', findRichText: true),
        findsWidgets,
      );
      await tap('room-board-edit');
      await tester.enterText(
        find.byKey(const Key('room-board-editor')),
        'New note',
      );
      await tap('room-board-save');
      expect(room.board['content'], 'New note');
      expect(find.text('Revision 2'), findsOneWidget);
      final write = room.calls
          .where((c) => c['action'] == 'conversation.room.blackboard.write')
          .single;
      expect(write['authorMembershipId'], 'owner');
      expect(write['expectedRevision'], 1);
      expect(write['conversationId'], 'room');
      room.board.addAll({
        'content': 'External note',
        'revision': 3,
        'updatedByMembershipId': 'claude-code',
      });
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('External note', findRichText: true),
        findsWidgets,
      );
      await tap('room-board-edit');
      await tester.enterText(
        find.byKey(const Key('room-board-editor')),
        'Unsaved',
      );
      room.board.addAll({'content': 'Later revision', 'revision': 4});
      await tap('room-board-save');
      expect(find.text('Unsaved'), findsOneWidget);
      expect(room.board['content'], 'Later revision');
      await tap('room-board-reload');
      await tap('room-board-edit');
      await tap('room-board-clear');
      final clear = room.calls.lastWhere(
        (c) => c['action'] == 'conversation.room.blackboard.write',
      );
      expect(clear['clear'], true);
      expect(clear.containsKey('content'), false);
      expect(clear['expectedRevision'], 4);
      expect(find.text('Nothing shared yet'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-blackboard')), findsNothing);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'workcard shows brand and selectable Markdown in ${brightness.name}',
      (tester) async {
        final room = _Room(tester);
        room.add(
          'specialist-turn',
          posture: 'workcard',
          text: '**Results**\n\n```dart\nfinal n = 42;\n```',
          fields: {
            'changedFiles': ['file.txt'],
            'diffStat': '1 file changed, 2 insertions(+)',
            'model': 'gpt-6-luna',
          },
        );
        await room.show(brightness: brightness);
        final card = find.byType(DynamicRoomWorkcard);
        expect(
          find.descendant(of: card, matching: find.byType(AgentBrandIcon)),
          findsOneWidget,
        );
        expect(find.text('Stage Workcard'), findsNothing);
        expect(find.text('1 file changed · 2 insertions(+)'), findsOneWidget);
        expect(find.text('GPT-6 Luna'), findsOneWidget);
        final markdown = find.descendant(
          of: card,
          matching: find.byType(MessageMarkdown),
        );
        expect(markdown, findsOneWidget);
        expect(
          tester.widget<MessageMarkdown>(markdown).data,
          contains('```dart'),
        );
        expect(
          find.descendant(of: card, matching: find.byType(SelectionArea)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        final toggleBtn = find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'dynamic-room-workcard-toggle-',
                ),
          ),
        );
        await tester.tap(toggleBtn);
        await tester.pumpAndSettle();
        expect(markdown, findsNothing);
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
      expect(recent, findsOneWidget);
      expect(find.byIcon(Icons.history_rounded), findsOneWidget);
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
      expect(find.text('Stage Workcard'), findsNothing);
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
      expect(find.text('Stage Workcard'), findsNothing);
      expect(find.text('2 files changed · +1 −2'), findsOneWidget);
      expect(
        find.textContaining('Build output', findRichText: true),
        findsWidgets,
      );
      expect(
        find.byKey(const Key('messaging-agent-message-group')),
        findsNothing,
      );
      final toggleBtn = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(
              'dynamic-room-workcard-toggle-',
            ),
      );
      await tester.tap(toggleBtn);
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
      expect(find.text('驻场工位卡'), findsNothing);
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
      expect(recent, findsOneWidget);
      expect(find.text('主理人已合并沙箱变更（1 个文件）'), findsOneWidget);
      expect(find.text('legacy promotion'), findsNothing);
      expect(find.text('处理失败'), findsOneWidget);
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
    expect(find.byType(DynamicRoomWorkcard), findsOneWidget);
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
  Brightness brightness = Brightness.dark,
}) => MaterialApp(
  theme: buildLicoTheme(
    platformBrightness: brightness,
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
      {
        'id': 'gpt-6-luna',
        'reasoningEfforts': ['low', 'max'],
      },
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
  final board = <String, dynamic>{
    'conversationId': 'room',
    'revision': 1,
    'content': 'First note',
    'updatedByMembershipId': 'claude-code',
  };

  @override
  Future<Map<String, dynamic>> executeClientConversation(
    ClientConversationCommand command,
  ) async {
    calls.add(command.payload);
    if (command.action == 'conversation.room.blackboard.write') {
      if (command.payload['expectedRevision'] != board['revision']) {
        return {
          'ok': false,
          'error': {'code': 'blackboard_revision_conflict'},
        };
      }
      board.addAll({
        'content': command.payload['clear'] == true
            ? ''
            : command.payload['content'],
        'revision': (board['revision'] as int) + 1,
        'updatedByMembershipId': command.payload['authorMembershipId'],
      });
    }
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
        'conversation.room.roster' => {
          'specialists': command.payload['conversationId'] == 'room-b'
              ? [
                  {
                    ..._specialists.first,
                    'models': [
                      {
                        'id': 'alternate',
                        'reasoningEfforts': ['low', 'high'],
                      },
                    ],
                  },
                ]
              : _specialists,
        },
        'conversation.room.blackboard.read' ||
        'conversation.room.blackboard.write' => {...board},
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
    String roomId = 'room',
    String? restoredDraft,
    bool docked = false,
    bool configured = true,
    bool chinese = false,
    bool motion = false,
    bool waiting = false,
    bool recentMember = false,
    bool live = false,
    bool connectController = false,
    Brightness brightness = Brightness.dark,
  }) async {
    snapshot = {
      'id': roomId,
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
          if (recentMember) 'devin',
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
      await controller.selectConversation(roomId);
      if (restoredDraft != null) controller.updateDraft(restoredDraft);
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
            conversationId: roomId,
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
        brightness: brightness,
      ),
    );
    if (motion) {
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
  }
}
