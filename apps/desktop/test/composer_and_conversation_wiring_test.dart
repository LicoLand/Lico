import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:presentation_contract/presentation_contract.dart';

import 'package:licoup/src/frontend/binding/projection_builder.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/application/features/conversations/client_conversation_controller.dart';
import 'package:licoup/src/composition/features/conversation/conversation_feature_composition.dart';
import 'package:licoup/src/contracts/agent_conversation_attachment.dart';
import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/conversation_native_port.dart';
import 'package:licoup/src/contracts/presentation/work_control_models.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_pane.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane.dart';
import 'package:licoup/src/frontend/features/runtime_control/work_control_scope.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/layout/layout_agents_strategy.dart';
import 'package:licoup/src/frontend/layout/layout_palette.dart';
import 'package:licoup/src/frontend/shared/layout_palette_projection.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/platform/client_clipboard_service.dart';
import 'package:licoup/src/presentation/conversation/conversation_binding.dart';
import 'package:licoup/src/presentation/conversation/conversation_intent.dart';
import 'package:licoup/src/presentation/conversation/conversation_projection.dart';

import 'fixtures/client_controller/support/fake_agent_service.dart';
import 'support/canonical_group/canonical_group_binding_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'TargetCandidate.matchesDiscoveredModel and ClientController accept Fusion pairs',
    () {
      expect(
        TargetCandidate.matchesDiscoveredModel(
          TargetCandidate.composeFusionModelId('model-a', 'model-b'),
          const ['model-a', 'model-b'],
        ),
        isTrue,
      );
      expect(
        TargetCandidate.matchesDiscoveredModel(
          TargetCandidate.composeFusionModelId('model-a', 'model-a'),
          const ['model-a', 'model-b'],
        ),
        isFalse,
      );
      expect(
        TargetCandidate.matchesDiscoveredModel(
          TargetCandidate.composeFusionModelId('model-a', 'missing'),
          const ['model-a', 'model-b'],
        ),
        isFalse,
      );

      final target = _agentTarget(
        'codex',
        'Codex',
        models: const [
          {
            'name': 'model-a',
            'reasoningEfforts': ['medium', 'high'],
          },
          {'name': 'model-b'},
        ],
      );
      final controller = ClientController(agentService: FakeAgentService())
        ..scannedTargets = [target]
        ..selectedConversationAgentId = 'codex';
      addTearDown(controller.dispose);

      final fusion = TargetCandidate.composeFusionModelId('model-a', 'model-b');
      controller.selectConversationModel(fusion);
      expect(controller.lastError, isEmpty);
      expect(controller.selectedConversationModel, fusion);
      expect(controller.selectedConversationReasoningEffortOptions, [
        'medium',
        'high',
      ]);

      controller.selectConversationModel(
        TargetCandidate.composeFusionModelId('model-a', 'unknown'),
      );
      expect(controller.lastError, 'native_agent_model_not_discovered');
    },
  );

  test(
    'PasteConversationAttachment completes consumed=false for text and consumed=true for image',
    () async {
      final clipboard = _ToggleClipboardService();
      final target = _agentTarget('codex', 'Codex', multimodal: true);
      final controller =
          ClientController(
              agentService: FakeAgentService(),
              clientClipboardService: clipboard,
            )
            ..scannedTargets = [target]
            ..selectedConversationAgentId = 'codex';
      addTearDown(controller.dispose);
      final composition = ConversationFeatureComposition(controller);
      addTearDown(composition.close);

      final scope = controller.conversationComposerScopeKey;
      final textConsumed = Completer<bool>();
      composition.binding.intents.send(
        PasteConversationAttachment(scope, consumed: textConsumed),
      );
      expect(await textConsumed.future, isFalse);
      expect(
        controller.conversationPresentationSignals.composerAttachmentsFor(
          scope,
        ),
        isEmpty,
      );

      final tempDir = await Directory.systemTemp.createTemp(
        'licoup-paste-test-',
      );
      addTearDown(() => tempDir.delete(recursive: true));
      final pngFile = File('${tempDir.path}/clip.png');
      await pngFile.writeAsBytes(const <int>[
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x48,
        0x44,
        0x52,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x01,
        0x08,
        0x06,
        0x00,
        0x00,
        0x00,
        0x1F,
        0x15,
        0xC4,
        0x89,
        0x00,
        0x00,
        0x00,
        0x0A,
        0x49,
        0x44,
        0x41,
        0x54,
        0x78,
        0x9C,
        0x63,
        0x00,
        0x01,
        0x00,
        0x00,
        0x05,
        0x00,
        0x01,
        0x0D,
        0x0A,
        0x2D,
        0xB4,
        0x00,
        0x00,
        0x00,
        0x00,
        0x49,
        0x45,
        0x4E,
        0x44,
        0xAE,
        0x42,
        0x60,
        0x82,
      ]);
      clipboard.nextResult = ClientClipboardAttachmentResult.success(
        ConversationAttachment(
          id: 'clip-1',
          name: 'clip.png',
          mediaType: 'image/png',
          path: pngFile.path,
        ),
      );
      final imageConsumed = Completer<bool>();
      composition.binding.intents.send(
        PasteConversationAttachment(scope, consumed: imageConsumed),
      );
      expect(await imageConsumed.future, isTrue);
      for (var i = 0; i < 20; i++) {
        if (controller.conversationPresentationSignals
            .composerAttachmentsFor(scope)
            .isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(
        controller.conversationPresentationSignals
            .composerAttachmentsFor(scope)
            .map((a) => a.id),
        ['clip-1'],
      );
    },
  );

  test(
    'in-group member native session routes composer & PostConversationMessage to native instead of silent group post',
    () async {
      final nativePort = _RecordingGroupNativePort();
      final runtimeAgent = FakeAgentService();
      final target = _agentTarget('codex', 'Codex');
      final controller =
          ClientController(
              agentService: runtimeAgent,
              conversationNativePort: nativePort,
            )
            ..scannedTargets = [target]
            ..selectedConversationAgentId = 'codex';
      addTearDown(controller.dispose);
      await controller.clientConversationController.initialize();
      await controller.clientConversationController.selectConversation(
        'conversation:group',
      );
      final group =
          controller.clientConversationController.selectedConversation!;
      controller.groupNativeSessions.synchronize(group);
      controller.groupNativeSessions.put(
        controller.groupNativeSessions.generation,
        controller.groupNativeSessions.identities.single,
        AgentConversationSession(
          id: 'catalog:codex:native-member-1',
          agentId: 'codex',
          nativeSessionId: 'native-member-1',
          title: 'Member session',
          createdAt: '2026-09-13T00:00:00Z',
          updatedAt: '2026-09-13T00:00:00Z',
          workingDirectory: '',
          messages: const [],
        ),
      );
      final composition = ConversationFeatureComposition(controller);
      addTearDown(composition.close);

      controller.selectGroupConversationSession(
        'conversation:group',
        'codex',
        'catalog:codex:native-member-1',
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.viewingGroupMemberNativeSession, isTrue);
      expect(
        composition.binding.composer.current.conversationId,
        'session:codex:catalog:codex:native-member-1',
      );

      final nativeScope = composition.binding.composer.current.conversationId;
      composition.binding.intents.send(
        PostConversationMessage(
          conversationId: nativeScope,
          content: 'follow up inside member session',
          addressedMembershipIds: const [],
          dispatchCanonical: false,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(runtimeAgent.runtimeMessageCalls, 1);
      expect(
        runtimeAgent.lastRuntimeMessageRequest['text'],
        'follow up inside member session',
      );
      expect(nativePort.postedMessages, isEmpty);

      composition.binding.intents.send(
        const SelectCanonicalConversation('conversation:group'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.viewingGroupMemberNativeSession, isFalse);
      expect(
        composition.binding.composer.current.conversationId,
        'group:conversation:group',
      );
    },
  );

  testWidgets(
    'CanonicalGroupConversationPane handles assistantMembership with empty targets and cancels all active turns',
    (tester) async {
      final nativePort = _RecordingGroupNativePort();
      final controller = ClientConversationController(native: nativePort);
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.selectConversation('conversation:group');

      final fixture = CanonicalGroupBindingFixture(
        controller: controller,
        targets: const [],
      );
      addTearDown(controller.dispose);

      final recordedIntents = <ConversationIntent>[];
      final originalBinding = fixture.conversation;
      final turnsProjection = PersistentTurnProjection(
        conversationId: 'conversation:group',
        memberships: [
          MembershipTurnProjection(
            membershipId: 'm-1',
            agentLabel: 'Codex',
            participantAgentId: 'codex',
            participantRole: 'assistant',
            turnHandle: 'turn-1',
            phase: PersistentTurnPhase.running,
            inputEnabled: true,
            liveParts: const [],
            cancelEnabled: true,
          ),
          MembershipTurnProjection(
            membershipId: 'm-2',
            agentLabel: 'Claude',
            participantAgentId: 'claude-code',
            participantRole: 'member',
            turnHandle: 'turn-2',
            phase: PersistentTurnPhase.running,
            inputEnabled: true,
            liveParts: const [],
            cancelEnabled: true,
          ),
        ],
      );
      final wrappedConversation = ConversationBinding(
        projection: originalBinding.projection,
        nativeCatalog: originalBinding.nativeCatalog,
        canonicalEvents: originalBinding.canonicalEvents,
        persistentTurns: _StaticSource(turnsProjection),
        composer: originalBinding.composer,
        attachments: originalBinding.attachments,
        tabActivity: originalBinding.tabActivity,
        notifications: originalBinding.notifications,
        archive: originalBinding.archive,
        intents: _RecordingIntentSink(
          originalBinding.intents,
          recordedIntents.add,
        ),
        effects: originalBinding.effects,
      );

      await tester.pumpWidget(
        _harness(
          ProjectionBuilder<
            CanonicalConversationProjection,
            CanonicalConversationProjection
          >(
            source: wrappedConversation.canonicalEvents,
            select: (p) => p,
            builder: (context, canonical) => CanonicalGroupConversationPane(
              conversation: wrappedConversation,
              agents: fixture.agents,
              canonical: canonical,
              turns: turnsProjection,
              composer: wrappedConversation.composer.current,
              attachments: wrappedConversation.attachments.current,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      final cancelButton = find.byKey(
        const Key('agent-conversation-composer-send'),
      );
      expect(cancelButton, findsOneWidget);
      await tester.tap(cancelButton);
      await tester.pump();

      final interrupted = recordedIntents
          .whereType<InterruptConversationTurn>()
          .map((e) => e.membershipId)
          .toList();
      expect(interrupted, ['m-1', 'm-2']);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets(
    'WorkControlScope surfaces WorkStopIndicator in AgentConversationActivePane and invokes onForceStop',
    (tester) async {
      final notifier = ValueNotifier<int>(0);
      addTearDown(notifier.dispose);
      var forceStopCalls = 0;

      await tester.pumpWidget(
        _harness(
          WorkControlScope(
            listenable: notifier,
            stageFor: ({required bool observedActive}) =>
                WorkStopStage.unconfirmed,
            diagnosticReferenceFor: () => 'ref-42',
            onForceStop: (_) async {
              forceStopCalls += 1;
            },
            child: AgentConversationActivePane(
              state: AgentConversationPaneState(
                target: _agentTarget('codex', 'Codex'),
                session: null,
                liveMessages: const [],
                recentSessions: const [],
                loading: false,
                turnActive: true,
                composerBusy: false,
                inputEnabled: true,
                cancelEnabled: false,
                preparingNewConversation: false,
                composerEnabled: true,
                sendGateReasonCode: '',
                composerDraft: '',
                hasAttachments: false,
                conversationLabel: 'Codex',
                modelOptions: const [],
                selectedModel: '',
                defaultModel: '',
                reasoningEffortOptions: const [],
                selectedReasoningEffort: '',
              ),
              actions: AgentConversationPaneActions(
                onModelChanged: (_) {},
                onReasoningEffortChanged: (_) {},
                onDraftChanged: (_) {},
                onSend: (_) async => null,
                onSelectSession: (_) {},
                onLoadEarlierMessages: () async {},
              ),
              header: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('work-stop-indicator')), findsOneWidget);
      expect(find.byKey(const Key('work-stop-force')), findsOneWidget);
      await tester.tap(find.byKey(const Key('work-stop-force')));
      await tester.pump();
      expect(forceStopCalls, 1);
    },
  );
}

Widget _harness(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: const Locale('zh', 'CN'),
  supportedLocales: LicoStrings.supportedLocales,
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  theme: buildLicoTheme(
    platformBrightness: Brightness.light,
  ).copyWith(platform: TargetPlatform.macOS),
  home: Builder(
    builder: (context) => LayoutPaletteScope(
      palette: layoutPaletteFromColors(context.licoColors),
      child: LayoutAgentsStrategyScope(
        strategy: const AgentsPresentationStrategy.messaging(),
        child: Scaffold(body: child),
      ),
    ),
  ),
);

TargetCandidate _agentTarget(
  String id,
  String label, {
  bool multimodal = false,
  List<Map<String, dynamic>> models = const [],
}) => TargetCandidate(
  target: id,
  label: label,
  kind: 'cli',
  status: 'configured',
  configured: true,
  confidence: 1,
  binaryPath: '/synthetic/bin/$id',
  adapterStatus: 'implemented',
  modelCatalog: models.isEmpty ? const {} : {'models': models},
  adapterCapabilities: {
    'conversationDriver': 'implemented',
    'conversationProtocol': 'synthetic',
    'conversationReadiness': 'ready',
    'conversationCapabilityMatrix': {'multimodal': multimodal},
  },
);

final class _ToggleClipboardService extends ClientClipboardService {
  ClientClipboardAttachmentResult nextResult =
      const ClientClipboardAttachmentResult.absent();

  @override
  Future<ClientClipboardAttachmentResult> readImageAttachment() async =>
      nextResult;
}

final class _RecordingGroupNativePort implements ClientConversationNativePort {
  final List<String> postedMessages = [];

  @override
  Future<Map<String, dynamic>> executeClientConversation(
    ClientConversationCommand command,
  ) async {
    final request = command.payload;
    final action = (request['action'] ?? '').toString();
    if (action == 'conversation.message.post') {
      postedMessages.add((request['content'] ?? '').toString());
    }
    return {
      'ok': true,
      'result': switch (action) {
        'conversation.list' => [
          {
            'id': 'conversation:group',
            'title': 'Local',
            'archived': false,
            'pinned': true,
            'isGroup': true,
            'revision': 1,
            'updatedAtUnixMs': 10,
            'membershipCount': 2,
            'eventCount': 0,
            'memberAgentIds': ['codex'],
          },
        ],
        'conversation.get' => {
          'id': 'conversation:group',
          'title': 'Local',
          'archived': false,
          'pinned': true,
          'isGroup': true,
          'revision': 1,
          'createdAtUnixMs': 1,
          'updatedAtUnixMs': 10,
          'eventCount': 0,
          'assistantMembershipId': 'membership:assistant',
          'nativeSessionReferences': [
            {
              'membershipId': 'membership:assistant',
              'agentId': 'codex',
              'nativeSessionId': 'native-member-1',
            },
          ],
          'memberships': [
            {
              'id': 'membership:owner',
              'conversationId': 'conversation:group',
              'principal': {
                'id': 'human:local',
                'kind': 'human',
                'displayName': 'Local User',
                'createdAtUnixMs': 1,
              },
              'access': 'owner',
              'status': 'active',
              'joinedAtUnixMs': 1,
            },
            {
              'id': 'membership:assistant',
              'conversationId': 'conversation:group',
              'principal': {
                'id': 'agent:codex',
                'kind': 'agent',
                'displayName': 'Codex',
                'agentId': 'codex',
                'nativeSessionId': 'native-member-1',
                'createdAtUnixMs': 1,
              },
              'access': 'member',
              'status': 'active',
              'joinedAtUnixMs': 1,
            },
          ],
        },
        'conversation.events.page' => {
          'events': <Map<String, dynamic>>[],
          'nextCursor': null,
          'totalCount': 0,
        },
        _ => <String, dynamic>{},
      },
    };
  }
}

class _StaticSource<T> implements ProjectionSource<T> {
  _StaticSource(this.current);

  @override
  final T current;

  @override
  Stream<ProjectionUpdate<T>> get changes => const Stream.empty();
}

class _RecordingIntentSink implements IntentSink<ConversationIntent> {
  _RecordingIntentSink(this.delegate, this.onRecord);

  final IntentSink<ConversationIntent> delegate;
  final void Function(ConversationIntent) onRecord;

  @override
  void send(ConversationIntent intent) {
    onRecord(intent);
    delegate.send(intent);
  }
}
