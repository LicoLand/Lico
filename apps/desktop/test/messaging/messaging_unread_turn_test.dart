import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/contracts/agent_conversation_session.dart';
import 'package:licoup/src/contracts/conversation_native_port.dart';
import 'package:licoup/src/contracts/generated/conversation_protocol.g.dart';
import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/contracts/presentation/messaging_unread_cursors.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/layout/layout_agents_strategy.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

import '../fixtures/client_controller/support/fake_agent_service.dart';
import '../fixtures/client_controller/support/client_controller_scenario_json.dart';
import '../layout/fixtures/layout_destination_presentation_fixture.dart';
import '../support/agent_conversation_workspace_fixture.dart';

class _DelayedAgent extends FakeAgentService {
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<Map<String, dynamic>> handleFakeConversationCommand(
    ConversationProtocolMethod method,
    Map<String, dynamic> request,
  ) async {
    if (method == ConversationProtocolMethod.agentConversationSend) {
      if (!entered.isCompleted) entered.complete();
      await release.future;
    }
    return super.handleFakeConversationCommand(method, request);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'a first reply stays read in the active dialog and follows the durable catalog identity',
    () async {
      final service = _DelayedAgent();
      final controller = ClientController(agentService: service)
        ..scannedTargets = service.scanTargetsResult
        ..selectedConversationAgentId = 'codex';
      addTearDown(controller.dispose);
      controller.startNewConversationSession();
      final unread = controller.conversationPresentationSignals.unread;
      final send = controller.sendConversationMessage('first');
      await service.entered.future;
      service.release.complete();
      expect(await send, isTrue);
      final active = controller.conversationSessionsByAgent['codex']!.single;
      expect(unread.seen(active.id), 2);
      final catalog = AgentConversationSession.fromJson(
        conversationSessionJson(
          id: 'stable-id',
          nativeSessionId: active.nativeSessionId,
          agentId: 'codex',
          text: 'first',
        ),
      );
      unread.reconcileSessions([active], [catalog]);
      expect(unread.seen(active.id), isNull);
      expect(unread.seen(catalog.id), 2);
    },
  );

  test(
    'leaving a fresh direct session for Prism before an ID arrives leaves exactly one unread reply',
    () async {
      final service = _DelayedAgent();
      final room = _Canonical(true);
      final controller =
          ClientController(agentService: service, conversationNativePort: room)
            ..scannedTargets = service.scanTargetsResult
            ..selectedConversationAgentId = 'codex';
      addTearDown(controller.dispose);
      controller.startNewConversationSession();
      final send = controller.sendConversationMessage('first');
      await service.entered.future;
      await controller.clientConversationController.selectConversation(room.id);
      service.release.complete();
      expect(await send, isTrue);
      final session = controller.conversationSessionsByAgent['codex']!.single;
      final unread = controller.conversationPresentationSignals.unread;
      expect(unread.seen(room.id), isNull);
      expect(session.unreadMessageTotal - unread.seen(session.id)!, 1);
    },
  );

  for (final stay in [false, true]) {
    test(
      'resumed paged chat accounts for the sent prompt and only visible replies (stay: $stay)',
      () async {
        final service = _DelayedAgent()..recordRuntimeMessageInHistory = false;
        final original = AgentConversationSession.fromJson({
          ...conversationSessionJson(
            id: 'provider-id',
            nativeSessionId: 'same-native',
            agentId: 'codex',
            text: 'existing',
          ),
          'messageCount': 50,
        });
        final controller = ClientController(agentService: service)
          ..scannedTargets = service.scanTargetsResult
          ..selectedConversationAgentId = 'codex'
          ..conversationSessionsByAgent = {
            'codex': [original],
          }
          ..selectedConversationSessionId = original.id;
        addTearDown(controller.dispose);
        final unread = controller.conversationPresentationSignals.unread;
        expect(original.unreadMessageTotal, 50);
        final sent = controller.sendConversationMessage('resume');
        expect(unread.seen(original.id), 51);
        await service.entered.future;
        if (!stay) controller.currentSection = ClientSection.settings;
        service.release.complete();
        expect(await sent, isTrue);
        final result = controller.conversationSessionsByAgent['codex']!.single;
        expect(result.unreadMessageTotal, 52);
        expect(unread.seen(result.id), stay ? 52 : 51);
      },
    );
  }
  for (final group in [true, false]) {
    test(
      'canonical posts engage only after acceptance and freeze while away (group: $group)',
      () async {
        final transport = _Canonical(group);
        final client = ClientController(
          agentService: FakeAgentService(),
          conversationNativePort: transport,
        );
        addTearDown(client.dispose);
        final controller = client.clientConversationController;
        final unread = client.conversationPresentationSignals.unread;
        await controller.selectConversation(transport.id);
        expect(unread.seen(transport.id), isNull);
        transport.reject = true;
        expect(await controller.postMessage('refused'), isFalse);
        expect(unread.seen(transport.id), isNull);
        transport.reject = false;
        final post = controller.postMessage('local question');
        await transport.dispatchStarted.future;
        expect(unread.seen(transport.id), transport.count);
        client.currentSection = ClientSection.monitoring;
        transport.reply.complete();
        expect(await post, isTrue);
        expect(
          controller.selectedConversation!.eventCount -
              unread.seen(transport.id)!,
          2,
        );
        client.currentSection = ClientSection.agents;
        await controller.reloadSelected();
        expect(
          unread.seen(transport.id),
          controller.selectedConversation!.eventCount,
        );
      },
    );
  }
  testWidgets(
    'a new direct turn badges only its reply after leaving before the native ID exists',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = _DelayedAgent();
      final targets = [
        service.scanTargetsResult.single,
        TargetCandidate(
          target: 'claude-code',
          label: 'Claude Code',
          kind: 'cli',
          status: 'detected',
          configured: true,
          confidence: 1,
          binaryPath: '/fixture/claude',
          adapterStatus: 'implemented',
          adapterCapabilities: parityReadyAdapterCapabilities,
        ),
      ];
      AgentConversationSession external(int n) => AgentConversationSession(
        id: 'external',
        nativeSessionId: 'external',
        agentId: 'claude-code',
        title: 'External',
        createdAt: '',
        updatedAt: '',
        messageCount: n,
        messages: const [],
      );
      final controller = ClientController(agentService: service)
        ..scannedTargets = targets
        ..selectedConversationAgentId = 'codex'
        ..conversationSessionsByAgent = {
          'codex': [],
          'claude-code': [external(50)],
        };
      addTearDown(controller.dispose);
      controller.startNewConversationSession();
      final unread = controller.conversationPresentationSignals.unread;
      Future<void> mount() async {
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) =>
                FixtureLayoutPresentationScope(child: child!),
            supportedLocales: LicoStrings.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: buildLicoTheme(
              platformBrightness: Brightness.dark,
            ).copyWith(platform: TargetPlatform.macOS),
            home: Scaffold(
              body: LayoutAgentsStrategyScope(
                strategy: const AgentsPresentationStrategy.messaging(),
                child: AgentConversationWorkspaceFixture(
                  controller: controller,
                  targets: targets,
                  scanning: false,
                  adding: false,
                  onAddTarget: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await mount();
      await tester.enterText(
        find.byKey(const Key('agent-conversation-composer-input')),
        'local prompt',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('agent-conversation-composer-send')),
      );
      await tester.pump();
      expect(service.entered.isCompleted, isTrue);
      controller.currentSection = ClientSection.monitoring;
      await tester.pumpWidget(const SizedBox.shrink());
      service.release.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final session = controller.conversationSessionsByAgent['codex']!.single;
      expect(session.unreadMessageTotal, 2);
      expect(unread.seen(session.id), 1);
      controller.conversationSessionsByAgent = {
        ...controller.conversationSessionsByAgent,
        'claude-code': [external(160)],
      };
      controller.selectedConversationAgentId = 'claude-code';
      controller.currentSection = ClientSection.agents;
      await mount();
      final badge = find.byKey(Key('messaging-unread-badge-${session.id}'));
      expect(
        find.descendant(of: badge, matching: find.text('1')),
        findsOneWidget,
      );
      expect(unread.seen('external'), isNull);
      expect(
        find.byKey(const Key('messaging-unread-badge-external')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('messaging-contact-codex')));
      await tester.pumpAndSettle();
      expect(unread.seen(session.id), 2);
      expect(badge, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );
}

class _Canonical implements ClientConversationNativePort {
  _Canonical(this.group);
  final bool group;
  final dispatchStarted = Completer<void>();
  final reply = Completer<void>();
  String get id => group ? 'lico-group-default' : 'persona';
  int count = 16;
  bool reject = false;
  Map<String, dynamic> get summary => {
    'id': id,
    'title': group ? 'Prism' : 'Persona',
    'isGroup': group,
    'eventCount': count,
    'revision': count,
  };
  @override
  Future<Map<String, dynamic>> executeClientConversation(
    ClientConversationCommand request,
  ) async {
    if (request.action == 'conversation.message.post') {
      if (reject) {
        return {
          'ok': false,
          'error': {'code': 'invalid_request'},
        };
      }
      count += group ? 2 : 1;
      return {
        'ok': true,
        'result': {
          'event': {'id': 'e$count'},
        },
      };
    }
    if (request.action == 'conversation.dispatch.after-post') {
      dispatchStarted.complete();
      await reply.future;
      count += 2;
    }
    return {
      'ok': true,
      'result': switch (request.action) {
        'conversation.get' => {
          ...summary,
          'memberships': [
            {
              'id': 'owner',
              'status': 'active',
              'access': 'owner',
              'principal': {
                'kind': 'human',
                'id': 'human:local',
                'displayName': 'Local User',
              },
            },
          ],
        },
        'conversation.list' => [summary],
        'conversation.events.page' => {
          'totalCount': count,
          'events': [
            for (int i = 1; i <= count; i++)
              {
                'id': 'e$i',
                'conversationId': id,
                'sequence': i,
                'kind': 'message',
                'authorMembershipId': 'owner',
                'parts': [
                  {'kind': 'text', 'content': 'text'},
                ],
              },
          ],
        },
        _ => <String, dynamic>{},
      },
    };
  }
}
