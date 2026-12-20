import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/frontend/layout/layout_agents_strategy.dart';
import 'package:licoup/src/platform/native_client/agent_service.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/apple_glass.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

import 'layout/fixtures/layout_destination_presentation_fixture.dart';
import 'fixtures/client_controller/support/fake_agent_service.dart';
import 'support/agent_conversation_workspace_fixture.dart';

void main() {
  for (final prewarmed in [false, true]) {
    testWidgets(
      'direct model picker ensures one live scan for the selected agent (prewarmed: $prewarmed)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final service = FakeAgentService();
        final target = service.scanTargetsResult.single.withModelCatalog(const {
          'sources': ['codex-app-server'],
          'models': [
            {'id': 'cached-id'},
            {'name': 'stale-model', 'source': 'builtin-fallback'},
          ],
        });
        service.scanTargetsResult = [target];
        final controller = ClientController(agentService: service)
          ..scannedTargets = [target]
          ..selectedConversationAgentId = target.target;
        addTearDown(controller.dispose);
        if (prewarmed) {
          await controller.targetController.warmConversationModelCatalogs();
        }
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
                  targets: [target],
                  scanning: false,
                  adding: false,
                  onAddTarget: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(service.catalogLookups, prewarmed ? [true] : <bool>[]);
        await tester.tap(find.byKey(const Key('conversation-model-button')));
        await tester.pumpAndSettle();
        expect(find.text('cached-id'), findsOneWidget);
        expect(find.text('stale-model'), findsNothing);
        expect(service.scannedBatchTargetIds, [target.target]);
        expect(service.catalogLookups, [true]);
        await tester.tap(find.text('cached-id'));
        await tester.pumpAndSettle();
        expect(controller.selectedConversationModel, 'cached-id');
        await tester.tap(find.byKey(const Key('conversation-model-button')));
        await tester.pumpAndSettle();
        expect(service.catalogLookups, [true]);
      },
    );
  }

  testWidgets(
    'agent conversation composer uses Apple glass without gold send chrome',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = ClientController();
      addTearDown(controller.dispose);
      controller.scannedTargets = [
        TargetCandidate(
          target: 'codex',
          label: 'Codex',
          kind: 'native-history',
          status: 'detected',
          configured: true,
          confidence: 1,
          adapterStatus: 'implemented',
          adapterCapabilities: const {'conversationReadiness': 'ready'},
          supportedActions: const ['runtime.message.send'],
        ),
      ];
      controller.selectedConversationAgentId = 'codex';

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              FixtureLayoutPresentationScope(child: child!),
          supportedLocales: LicoStrings.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          theme: buildLicoTheme(
            platformBrightness: Brightness.dark,
          ).copyWith(platform: TargetPlatform.macOS),
          home: Scaffold(
            body: SizedBox(
              width: 1200,
              height: 900,
              child: AgentConversationWorkspaceFixture(
                controller: controller,
                targets: controller.scannedTargets,
                scanning: false,
                adding: false,
                onAddTarget: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(
        find.byKey(const Key('agent-conversation-composer-field')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('agent-conversation-composer-send')),
        findsOneWidget,
      );
      expect(find.byType(AppleGlassSurface), findsWidgets);

      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('agent-conversation-composer-field')),
          matching: find.byType(TextField),
        ),
      );
      final theme = buildLicoTheme(platformBrightness: Brightness.dark);
      final colors = theme.extension<LicoThemeColors>()!;
      // The caret and selection are interaction state, so they come from the
      // accent. They are set once on textSelectionTheme rather than overridden
      // per field, so every input in the client agrees.
      expect(field.cursorColor, isNull);
      expect(theme.textSelectionTheme.cursorColor, colors.accent);
      expect(theme.textSelectionTheme.selectionHandleColor, colors.accent);
      expect(field.decoration?.filled, isFalse);
    },
  );
}
