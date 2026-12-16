import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/agent_conversation_tab_activity.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/conversation_profile.dart';
import 'package:licoup/src/contracts/presentation/dashboard_feature_order.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_image_attachments.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_message_view.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_truncation_notice.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_contact_list.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_conversation_header_bar.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_member_profile_card.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_sticker_panel.dart';
import 'package:licoup/src/frontend/features/settings/ui/settings_panel.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/layout/layout_agents_strategy.dart';
import 'package:licoup/src/frontend/layout/layout_palette.dart';
import 'package:licoup/src/frontend/shared/client_platform_ports.dart';
import 'package:licoup/src/frontend/shared/dashboard_feature_order_store.dart';
import 'package:licoup/src/frontend/shared/layout_palette_projection.dart';
import 'package:licoup/src/frontend/shared/mascot/mascot_catalog.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_profile_registry.dart';
import 'package:licoup/src/frontend/shared/messaging/messaging_self_avatar.dart';
import 'package:licoup/src/frontend/shared/messaging/messaging_sidebar_navigation.dart';
import 'package:licoup/src/frontend/shared/messaging/messaging_unread_cursor_store.dart';
import 'package:licoup/src/frontend/shared/ui/lico_pane_title_bar.dart';
import 'package:licoup/src/frontend/shared/ui/lico_toast.dart';
import 'package:licoup/src/frontend/shared/ui/lico_window_drag_region.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/platform/conversation/conversation_image_byte_reader.dart';
import 'package:licoup/src/presentation/settings/settings_effect.dart';

import 'fixtures/settings_binding_fixture.dart';
import 'fixtures/settings_presentation_fixture.dart';
import 'layout/fixtures/layout_destination_presentation_fixture.dart';
import 'layout/layout_host_test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '3.1 ConversationImageLoaderScope + PlatformConversationImageByteReader reads temp PNG',
    (tester) async {
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('licoup-batch3-img-'),
      );
      addTearDown(() async {
        if (dir != null && dir.existsSync()) {
          await dir.delete(recursive: true);
        }
      });
      final pngFile = File('${dir!.path}/pixel.png');
      const pngBytes = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
      await tester.runAsync(() => pngFile.writeAsBytes(pngBytes));

      ConversationImageLoader? capturedLoader;
      await tester.pumpWidget(
        MaterialApp(
          home: ConversationImageLoaderScope(
            loader: ({required localPath, required mediaType}) async {
              final result = await PlatformConversationImageByteReader.instance
                  .read(localPath: localPath, mediaType: mediaType);
              return result.succeeded ? result.bytes : null;
            },
            child: Builder(
              builder: (context) {
                capturedLoader = ConversationImageLoaderScope.maybeOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(capturedLoader, isNotNull);
      final loaded = await tester.runAsync(
        () => capturedLoader!(localPath: pngFile.path, mediaType: 'image/png'),
      );
      expect(loaded, pngBytes);
    },
  );

  testWidgets(
    '3.2 SettingsPanel surfaces SettingsActionRejected as an error toast',
    (tester) async {
      final effects = RecordingSettingsEffects();
      final source = SettingsProjectionFixture(settingsProjectionFixture());
      final presentation = SettingsPresentationFixture(
        projection: source.current,
        planContributions: const [],
      );
      addTearDown(() async {
        await effects.dispose();
        await source.dispose();
        presentation.dispose();
      });

      final binding = settingsBindingFixture(source: source, effects: effects);
      await tester.pumpWidget(
        ProviderScope(
          overrides: presentation.overrides,
          child: MaterialApp(
            builder: (context, child) =>
                FixtureLayoutPresentationScope(child: child!),
            locale: const Locale('en'),
            supportedLocales: LicoStrings.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            theme: buildLicoTheme(
              platformBrightness: Brightness.dark,
            ).copyWith(platform: TargetPlatform.macOS),
            home: LicoToastHost(
              child: Scaffold(
                body: SizedBox(
                  width: 980,
                  height: 760,
                  child: SettingsPanel(
                    binding: binding,
                    layoutRegistry: buildFixtureLayoutRuntime().registry,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      effects.emit(const SettingsActionRejected('settings_action_failed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.textContaining('settings_action_failed'), findsOneWidget);
    },
  );

  testWidgets(
    '3.3 MessagingSelfProfileCard updates preview avatar immediately on selection',
    (tester) async {
      final mascotKeys = MascotCatalog.avatars.keys.toList(growable: false);
      final initialId = mascotKeys.first;
      final nextId = mascotKeys[1];
      final selectedIds = <String>[];

      await tester.pumpWidget(
        _harness(
          MessagingSelfProfileCard(
            displayName: 'Local User',
            mascotId: initialId,
            onMascotChanged: selectedIds.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(Key('messaging-mascot-pick-$nextId')));
      await tester.pump();

      expect(selectedIds, [nextId]);
      final avatar = tester.widget<MessagingSelfAvatar>(
        find.byType(MessagingSelfAvatar),
      );
      expect(avatar.mascotId, nextId);
    },
  );

  testWidgets(
    '3.4 MessagingContactList tracks direct conversation unread counts and selects on avatar tap',
    (tester) async {
      resetConversationProfilesForTests();
      addTearDown(resetConversationProfilesForTests);
      addConversationProfile(
        const ConversationProfile(
          id: 'planner',
          name: 'Planner Direct',
          mascotAvatarId: 'luna',
          agentId: 'codex',
          createdAtUnixMs: 1,
          conversationId: 'conv:direct',
        ),
      );
      final store = _FakeUnreadCursorStore(<String, int>{
        'conv:direct': 2,
      }, baselineAtUnixMs: 10);
      final selectedGroupIds = <String>[];

      await tester.pumpWidget(
        _harness(
          SizedBox(
            width: 280,
            height: 600,
            child: MessagingContactList(
              targets: [
                TargetCandidate(
                  target: 'codex',
                  label: 'Codex',
                  kind: 'cli',
                  status: 'configured',
                  configured: true,
                  confidence: 1,
                  adapterStatus: 'implemented',
                ),
              ],
              sessionsByAgent: const {},
              selectedAgentId: '',
              activityFor: (_) => AgentConversationTabActivity.none,
              onSelectAgent: (_) {},
              onNewConversation: () {},
              directConversations: [
                ClientConversationSummary(
                  id: 'conv:direct',
                  title: 'Planner Direct',
                  archived: false,
                  pinned: false,
                  group: false,
                  revision: 1,
                  updatedAtUnixMs: 50,
                  membershipCount: 2,
                  eventCount: 5,
                  memberAgentIds: ['codex'],
                ),
              ],
              onSelectGroupConversation: selectedGroupIds.add,
              unreadCursorStore: store,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3'), findsOneWidget);

      await tester.tap(
        find.byKey(
          const ValueKey<String>('messaging-profile-avatar-conv:direct'),
        ),
      );
      await tester.pumpAndSettle();

      expect(selectedGroupIds, ['conv:direct']);
      expect(find.byKey(const Key('member-profile-card-group')), findsNothing);
      expect(store.stored?['conv:direct'], 5);
    },
  );

  testWidgets(
    '3.5 MessagingStickerPanel renders empty recent state outside GridView',
    (tester) async {
      await tester.pumpWidget(
        _harness(
          MessagingStickerPanel(
            recent: const [],
            onSendSticker: (_) {},
            onInsertEmoji: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byIcon(Icons.schedule_rounded));
      await tester.pump();
      await tester.pump();

      final empty = find.byKey(const Key('sticker-recent-empty'));
      expect(empty, findsOneWidget);
      expect(
        find.ancestor(of: empty, matching: find.byType(GridView)),
        findsNothing,
      );
    },
  );

  testWidgets(
    '3.6 AgentConversationMessageList surfaces truncation notice and headers expose window drag regions',
    (tester) async {
      var dragCount = 0;
      var headerButtonTaps = 0;
      var paneRefreshTaps = 0;
      final previousDrag = ClientPlatformPorts.dragWindow;
      addTearDown(() => ClientPlatformPorts.dragWindow = previousDrag);
      ClientPlatformPorts.dragWindow = () async {
        dragCount += 1;
      };

      final target = TargetCandidate(
        target: 'codex',
        label: 'Codex',
        kind: 'cli',
        status: 'configured',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
      );
      final session = AgentConversationSession(
        id: 'session-1',
        agentId: 'codex',
        title: 'Truncated',
        createdAt: '2026-09-13T00:00:00Z',
        updatedAt: '2026-09-13T00:00:00Z',
        historyTruncated: true,
        messages: [
          AgentConversationMessage(
            id: 'm1',
            role: 'assistant',
            text: 'Earlier messages truncated test',
            createdAt: '2026-09-13T00:00:01Z',
          ),
        ],
      );

      await tester.pumpWidget(
        _harness(
          Column(
            children: [
              MessagingConversationHeaderBar(
                avatar: const SizedBox(width: 24, height: 24),
                title: 'Codex',
                actions: [
                  IconButton(
                    key: const Key('header-test-action'),
                    onPressed: () => headerButtonTaps += 1,
                    icon: const Icon(Icons.more_horiz),
                  ),
                ],
              ),
              LicoPaneTitleBar(
                title: 'Settings',
                refreshTooltip: 'Refresh',
                refreshButtonKey: const Key('pane-test-refresh'),
                onRefresh: () => paneRefreshTaps += 1,
              ),
              Expanded(
                child: AgentConversationMessageList(
                  loading: false,
                  session: session,
                  target: target,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ConversationTruncationNotice), findsOneWidget);
      expect(find.byType(LicoWindowDragRegion), findsNWidgets(2));

      await tester.tap(find.byKey(const Key('header-test-action')));
      await tester.tap(find.byKey(const Key('pane-test-refresh')));
      expect(headerButtonTaps, 1);
      expect(paneRefreshTaps, 1);

      await tester.drag(
        find.byKey(const Key('messaging-conversation-header-bar')),
        const Offset(24, 0),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(dragCount, greaterThanOrEqualTo(1));
    },
  );
}

Widget _harness(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  builder: (context, inner) => FixtureLayoutPresentationScope(child: inner!),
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
    builder: (context) => LayoutPaletteScope(
      palette: layoutPaletteFromColors(context.licoColors),
      child: MessagingFeatureOrderScope(
        orderStore: const _StaticOrderStore(),
        child: LayoutAgentsStrategyScope(
          strategy: const AgentsPresentationStrategy.messaging(),
          child: Scaffold(body: child),
        ),
      ),
    ),
  ),
);

final class _StaticOrderStore extends DashboardFeatureOrderStore {
  const _StaticOrderStore();

  @override
  Future<List<String>> load(Object portableData) async =>
      DashboardFeatureOrder.defaultOrder;

  @override
  Future<void> save(Object portableData, List<String> order) async {}
}

final class _FakeUnreadCursorStore extends MessagingUnreadCursorStore {
  _FakeUnreadCursorStore(this.stored, {this.baselineAtUnixMs = 0});

  Map<String, int>? stored;
  final int baselineAtUnixMs;

  @override
  Future<MessagingUnreadCursorSnapshot?> load(Object portableData) async {
    final cursors = stored;
    if (cursors == null) return null;
    return MessagingUnreadCursorSnapshot(
      cursors: cursors,
      baselineAtUnixMs: baselineAtUnixMs,
    );
  }

  @override
  Future<void> save(Object portableData, Map<String, int> cursors) async {
    stored = Map<String, int>.unmodifiable(cursors);
  }
}
