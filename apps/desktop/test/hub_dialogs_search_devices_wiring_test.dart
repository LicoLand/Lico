import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:presentation_contract/presentation_contract.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/composition/features/search/search_feature_composition.dart';
import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/client_memory_diagnostics.dart';
import 'package:licoup/src/contracts/conversation_native_port.dart';
import 'package:licoup/src/contracts/package_center/package_facts.dart';
import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_search_palette.dart';
import 'package:licoup/src/frontend/features/agents/ui/assistant_configuration_dialog.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/members_panel.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_conversation_history_menu.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/layout/layout_agents_strategy.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/platform/native_client/agent_service.dart';
import 'package:licoup/src/presentation/plugin_management/plugin_management_binding.dart';
import 'package:licoup/src/presentation/plugin_management/plugin_management_effect.dart';
import 'package:licoup/src/presentation/plugin_management/plugin_management_intent.dart';
import 'package:licoup/src/presentation/plugin_management/plugin_management_projection.dart';
import 'package:licoup/src/presentation/presentation_semantics.dart';
import 'package:licoup/src/presentation/search/search_binding.dart';
import 'package:licoup/src/presentation/search/search_effect.dart';
import 'package:licoup/src/presentation/search/search_intent.dart';
import 'package:licoup/src/presentation/search/search_projection.dart';

import 'fixtures/acativa/acativa_binding_fixture.dart';
import 'fixtures/client_controller/support/fake_agent_service.dart';
import 'fixtures/client_controller/support/no_entry_hook_client_controller.dart';
import 'support/agent_hub_panel_test_support.dart';
import 'support/fake_conversation_transport.dart';

void main() {
  testWidgets(
    'AgentHub detail plugin shelf handles PluginLifecyclePlanReady confirmation and refreshes once on open',
    (tester) async {
      final engine = FakeAgentHubEngine(presentIds: const {'codex'});
      final pluginEffects =
          StreamController<PluginManagementEffect>.broadcast();
      addTearDown(pluginEffects.close);
      final pluginIntents = <PluginManagementIntent>[];
      final plugins = PluginManagementBinding(
        projection: _StaticSource(
          PluginManagementProjection(
            plugins: [
              PluginProjectionItem(
                id: 'codex',
                name: 'Codex',
                description: 'Codex CLI',
                enabled: true,
                installed: true,
                installable: false,
                uninstallable: false,
                runtimeStateLabel: 'ready',
                protocolLabel: 'acp',
                packageId: '',
                packageVersion: '',
                facts: PackageFacts.absent,
                agentInstallation: true,
                capabilities: const [],
                plugins: const [
                  PluginEntryProjection(
                    id: 'mcp-bridge',
                    label: 'MCP Bridge',
                    detail: 'Bridge helper',
                    installationState: 'not-installed',
                    installable: true,
                    uninstallable: false,
                  ),
                ],
              ),
            ],
            workflows: const [],
            phase: PresentationPhase.ready,
          ),
        ),
        intents: _FnSink<PluginManagementIntent>(pluginIntents.add),
        effects: _StreamEffectSource(pluginEffects.stream),
      );

      final harness = buildAgentHubHarness(engine, plugins: plugins);
      await pumpAgentHubPanel(tester, harness);
      await openAgentHubDetail(tester, 'codex');
      await tester.pump();

      expect(pluginIntents.whereType<RefreshPlugins>().length, 1);

      await tester.tap(
        find.byKey(const Key('adapter-install-codex-mcp-bridge')),
      );
      await tester.pump();
      expect(
        pluginIntents.whereType<PlanPluginInstall>().single.pluginId,
        'mcp-bridge',
      );

      pluginEffects.add(
        const PluginLifecyclePlanReady(
          planId: 'plan-1',
          agentId: 'codex',
          pluginId: 'mcp-bridge',
          pluginLabel: 'MCP Bridge',
          action: PluginLifecyclePlanAction.install,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('plugin-lifecycle-plan')), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-adapter-install')));
      await tester.pumpAndSettle();

      expect(
        pluginIntents.whereType<ApplyPluginLifecyclePlan>().single.planId,
        'plan-1',
      );
    },
  );

  testWidgets(
    'AssistantConfigurationDialog saves on non-group Profile direct conversations',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final nativePort = _CanonicalNativePort(isGroup: false);
      final agentService = AgentService(
        processIo: _NoopProcessIo(),
        conversationNativePort: FakeConversationTransport().native,
        persistentStdioRpcEnabled: false,
      );
      final clientController = ClientController(
        memoryDiagnosticSink: const NoopClientMemoryDiagnosticSink(),
        agentService: agentService,
        conversationNativePort: nativePort,
      )..scannedTargets = [_target('codex', 'Codex')];
      final bindings = AcativaBindingFixture(clientController);
      addTearDown(() async {
        await bindings.close();
        await agentService.dispose();
      });
      await clientController.clientConversationController.initialize();
      await clientController.clientConversationController.selectConversation(
        'conversation:group',
      );

      await tester.pumpWidget(
        _harness(
          Builder(
            builder: (context) => FilledButton(
              onPressed: () => unawaited(
                showAssistantConfigurationDialog(
                  context,
                  conversation: bindings.conversation,
                  agents: bindings.agents,
                ),
              ),
              child: const Text('Configure'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Configure'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('assistant-configuration-save')));
      await tester.pumpAndSettle();

      final updates = nativePort.requests
          .where((r) => r['action'] == 'conversation.profile.update')
          .toList();
      expect(updates, hasLength(1));
      clientController.dispose();
    },
  );

  testWidgets(
    'SearchFeatureComposition switches to agents tab & clears group selection, and palette Enter clamps stale index',
    (tester) async {
      final canonicalPort = _CanonicalNativePort(isGroup: true);
      final agentService = AgentService(
        processIo: _NoopProcessIo(),
        conversationNativePort: FakeConversationTransport(
          command: (_, payload) => canonicalPort.executeClientConversation(
            ClientConversationCommand(payload),
          ),
        ).native,
        persistentStdioRpcEnabled: false,
      );
      final controller = NoEntryHookClientController(agentService: agentService)
        ..currentSection = ClientSection.settings
        ..scannedTargets = [_target('codex', 'Codex')]
        ..conversationSessionsByAgent = {
          'codex': [
            AgentConversationSession(
              id: 'c1',
              agentId: 'codex',
              title: 'Alpha',
              createdAt: '2026-09-13T00:00:00Z',
              updatedAt: '2026-09-13T00:00:00Z',
              messages: const [],
            ),
          ],
        };
      addTearDown(() {
        controller.dispose();
        unawaited(agentService.dispose());
      });
      await controller.clientConversationController.initialize();
      await controller.clientConversationController.selectConversation(
        'conversation:group',
      );
      expect(
        controller.clientConversationController.selectedConversationId,
        'conversation:group',
      );

      final search = SearchFeatureComposition(controller);
      addTearDown(search.close);
      search.binding.intents.send(
        const SelectSearchResult('conversation:codex\u0000c1'),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      expect(controller.currentSection, ClientSection.agents);
      expect(
        controller.clientConversationController.selectedConversationId,
        isEmpty,
      );

      final selected = <String>[];
      final source = _MutableProjectionSource(
        SearchProjection(
          query: 'f',
          open: true,
          phase: PresentationPhase.ready,
          results: const [
            SearchResultProjection(
              id: 'r1',
              title: 'First',
              subtitle: '',
              destination: ClientSection.agents,
              resultKind: 'feature',
            ),
            SearchResultProjection(
              id: 'r2',
              title: 'Second',
              subtitle: '',
              destination: ClientSection.agents,
              resultKind: 'feature',
            ),
          ],
        ),
      );
      addTearDown(source.dispose);
      final shrinkingBinding = SearchBinding(
        projection: source,
        intents: _FnSink<SearchIntent>((intent) {
          if (intent is SelectSearchResult) selected.add(intent.resultId);
        }),
        effects: const _EmptyEffectSource<SearchEffect>(),
      );

      await tester.pumpWidget(
        _harness(
          Builder(
            builder: (context) => FilledButton(
              onPressed: () => unawaited(
                showAgentConversationSearchPalette(context, shrinkingBinding),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      source.emit(
        SearchProjection(
          query: 'f',
          open: true,
          phase: PresentationPhase.ready,
          results: const [
            SearchResultProjection(
              id: 'r1',
              title: 'First',
              subtitle: '',
              destination: ClientSection.agents,
              resultKind: 'feature',
            ),
          ],
        ),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selected, ['r1']);
      expect(tester.takeException(), isNull);
      controller.dispose();
    },
  );

  testWidgets(
    'CanonicalGroupMembersPanel shows Add Member button for non-member callable targets',
    (tester) async {
      final added = <TargetCandidate>[];
      final group = ClientConversation.fromJson({
        'id': 'group-1',
        'title': 'Local',
        'archived': false,
        'isGroup': true,
        'revision': 1,
        'createdAtUnixMs': 1,
        'updatedAtUnixMs': 1,
        'eventCount': 0,
        'memberships': [
          {
            'id': 'm-1',
            'conversationId': 'group-1',
            'principal': {
              'id': 'agent:codex',
              'kind': 'agent',
              'displayName': 'Codex',
              'agentId': 'codex',
              'createdAtUnixMs': 1,
            },
            'access': 'member',
            'status': 'active',
            'joinedAtUnixMs': 1,
          },
        ],
      });
      final codex = _target('codex', 'Codex');
      final claude = _target('claude-code', 'Claude Code');

      await tester.pumpWidget(
        _harness(
          CanonicalGroupMembersPanel(
            conversation: group,
            targets: [codex],
            turnPhases: const {},
            onMentionAgent: (_) {},
            availableTargets: [codex, claude],
            onAddMember: added.add,
          ),
        ),
      );
      await tester.pump();

      final addButton = find.byKey(const Key('canonical-group-members-add'));
      expect(addButton, findsOneWidget);
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('canonical-group-members-add-claude-code')),
      );
      await tester.pumpAndSettle();
      expect(added.map((t) => t.target), ['claude-code']);
    },
  );

  testWidgets(
    'showMessagingConversationHistoryMenu renders Load more when hasMore is true',
    (tester) async {
      var loadMoreTapped = 0;
      await tester.pumpWidget(
        _harness(
          Builder(
            builder: (context) => FilledButton(
              onPressed: () => unawaited(
                showMessagingConversationHistoryMenu(
                  context: context,
                  globalPosition: const Offset(20, 40),
                  sessions: [
                    AgentConversationSession(
                      id: 's1',
                      agentId: 'codex',
                      title: 'Session 1',
                      createdAt: '2026-09-13T00:00:00Z',
                      updatedAt: '2026-09-13T00:00:00Z',
                      messages: const [],
                    ),
                  ],
                  selectedSessionId: 's1',
                  onSelect: (_) {},
                  hasMore: true,
                  onLoadMore: () => loadMoreTapped += 1,
                ),
              ),
              child: const Text('History'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      final loadMore = find.byKey(
        const Key('messaging-conversation-history-load-more'),
      );
      expect(loadMore, findsOneWidget);
      await tester.tap(loadMore);
      await tester.pumpAndSettle();
      expect(loadMoreTapped, 1);
    },
  );
}

Widget _harness(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: const Locale('en'),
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
    builder: (context) => LayoutAgentsStrategyScope(
      strategy: const AgentsPresentationStrategy.messaging(),
      child: Scaffold(body: child),
    ),
  ),
);

TargetCandidate _target(String id, String label) => TargetCandidate(
  target: id,
  label: label,
  kind: 'cli',
  status: 'configured',
  configured: true,
  confidence: 1,
  binaryPath: '/synthetic/bin/$id',
  adapterStatus: 'implemented',
  modelCatalog: const {
    'models': [
      {
        'name': 'gpt-5',
        'displayName': 'GPT-5',
        'reasoningEfforts': ['medium', 'high'],
      },
    ],
  },
  adapterCapabilities: const {
    'conversationDriver': 'implemented',
    'conversationProtocol': 'synthetic',
    'conversationReadiness': 'ready',
    'conversationCapabilityMatrix': <String, dynamic>{},
  },
);

final class _NoopProcessIo extends FakeAgentService {}

final class _CanonicalNativePort implements ClientConversationNativePort {
  _CanonicalNativePort({required this.isGroup});

  final bool isGroup;
  final List<Map<String, dynamic>> requests = [];

  @override
  Future<Map<String, dynamic>> executeClientConversation(
    ClientConversationCommand command,
  ) async {
    final request = command.payload;
    requests.add(request);
    final action = (request['action'] ?? '').toString();
    return {
      'ok': true,
      'result': switch (action) {
        'conversation.list' => [
          {
            'id': 'conversation:group',
            'title': 'Profile Direct',
            'archived': false,
            'pinned': true,
            'isGroup': isGroup,
            'revision': 1,
            'updatedAtUnixMs': 10,
            'membershipCount': 2,
            'eventCount': 0,
            'memberAgentIds': const <String>['codex'],
          },
        ],
        'conversation.get' => {
          'id': 'conversation:group',
          'title': 'Profile Direct',
          'archived': false,
          'pinned': true,
          'isGroup': isGroup,
          'assistantMembershipId': 'membership:codex',
          'revision': 1,
          'createdAtUnixMs': 1,
          'updatedAtUnixMs': 10,
          'eventCount': 0,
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
              'id': 'membership:codex',
              'conversationId': 'conversation:group',
              'principal': {
                'id': 'agent:codex',
                'kind': 'agent',
                'displayName': 'Codex',
                'agentId': 'codex',
                'createdAtUnixMs': 1,
              },
              'access': 'member',
              'status': 'active',
              'joinedAtUnixMs': 1,
            },
          ],
        },
        'conversation.profile.get' => {
          'revision': 1,
          'intent': <String, dynamic>{},
        },
        'conversation.events.page' => {
          'events': const <Map<String, dynamic>>[],
          'nextCursor': null,
          'totalCount': 0,
        },
        _ => <String, dynamic>{},
      },
    };
  }
}

class _StaticSource<T> implements ProjectionSource<T> {
  const _StaticSource(this.current);

  @override
  final T current;

  @override
  Stream<ProjectionUpdate<T>> get changes => const Stream.empty();
}

class _MutableProjectionSource<T> implements ProjectionSource<T> {
  _MutableProjectionSource(this._current);

  T _current;
  final _controller = StreamController<ProjectionUpdate<T>>.broadcast();

  @override
  T get current => _current;

  @override
  Stream<ProjectionUpdate<T>> get changes => _controller.stream;

  void emit(T next) {
    _current = next;
    _controller.add(ProjectionUpdate(next));
  }

  void dispose() => unawaited(_controller.close());
}

class _FnSink<T> implements IntentSink<T> {
  _FnSink(this.fn);

  final void Function(T) fn;

  @override
  void send(T intent) => fn(intent);
}

class _EmptyEffectSource<T> implements EffectSource<T> {
  const _EmptyEffectSource();

  @override
  Stream<T> get effects => const Stream.empty();
}

class _StreamEffectSource<T> implements EffectSource<T> {
  const _StreamEffectSource(this.effects);

  @override
  final Stream<T> effects;
}
