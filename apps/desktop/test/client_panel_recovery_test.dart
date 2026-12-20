import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/app.dart';
import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/composition/client_app_composition.dart';
import 'package:licoup/src/composition/client_hydration.dart';
import 'package:licoup/src/contracts/presentation/built_in_layout_spec.dart';
import 'package:licoup/src/contracts/presentation/layout_environment.dart';
import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/contracts/target_management.dart';
import 'package:licoup/src/frontend/layout/profiles/desktop/desktop/shell/desktop_traffic_light_anchor.dart';
import 'package:licoup/src/frontend/shared/client_platform_ports.dart';
import 'package:licoup/src/frontend/shared/messaging/messaging_traffic_light_anchor.dart';
import 'package:licoup/src/frontend/shell/client_shell.dart';
import 'package:licoup/src/presentation/environment/locale_preferences.dart';

import 'fixtures/client_controller/support/client_controller_scenario_environment.dart';
import 'fixtures/client_controller/support/fake_agent_service.dart';
import 'layout/fixtures/production_client_shell_fixture.dart';

const _size = Size(1280, 800);

final class _Discovery extends FakeAgentService {
  int batches = 0;

  @override
  Future<TargetScanBatch> scanTargetsBatch(
    List<String> targetIds, {
    bool enableAgentCliModelLookup = false,
    String modelCatalogSourceId = '',
  }) {
    batches++;
    return super.scanTargetsBatch(
      targetIds,
      enableAgentCliModelLookup: enableAgentCliModelLookup,
    );
  }
}

Future<ClientAppComposition> _mount(
  WidgetTester tester,
  ClientController controller,
  Future<void> Function() conversations, {
  Future<void>? admission,
}) async {
  tester.view.physicalSize = _size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final composition = ClientAppComposition(controller: controller);
  await tester.pumpWidget(
    LicoApp(
      compositionFactory: () => composition,
      overrides: [
        hydrationPortsProvider.overrideWithValue(
          ClientHydrationPorts(
            lifecycle: (admitted) async {
              await admission;
              admitted();
            },
            conversations: conversations,
            catalog: () async {},
            gateway: () async {},
          ),
        ),
      ],
    ),
  );
  await tester.pump();
  await tester.pump();
  return composition;
}

void main() {
  final retry = find.byKey(const Key('hydration-retry'));
  final empty = find.text('No available agents found');
  final macOS = TargetPlatformVariant.only(TargetPlatform.macOS);

  for (final (profile, style) in [
    (BuiltInLayoutSpec.dashboard.id, BuiltInLayoutSpec.dashboardPlainStyleId),
    (BuiltInLayoutSpec.dashboard.id, BuiltInLayoutSpec.dashboardCardStyleId),
    (BuiltInLayoutSpec.desktop.id, null),
  ]) {
    testWidgets(
      '${style?.value ?? profile.value} keeps window controls in place through recovery',
      (tester) async {
        final fixture = await ProductionClientShellFixture.create(
          profileId: profile,
          surface: LayoutRuntimeSurface.desktop,
          destination: ClientSection.agents,
          size: _size,
          brightness: Brightness.dark,
          layoutStyleId: style,
        );
        addTearDown(fixture.dispose);
        final first = Completer<void>();
        var attempts = 0;
        final composition = await _mount(tester, fixture.controller, () async {
          if (++attempts == 1) await first.future;
        });
        final shell = find.byType(ClientShell);
        final anchor = find.byType(
          style == null
              ? DesktopTrafficLightAnchor
              : MessagingTrafficLightAnchor,
        );
        final initial = tester.getRect(anchor);
        final original = tester.element(shell);
        expect(initial.top, lessThan(24));
        void checkWindow() {
          expect(tester.element(shell), same(original));
          expect(tester.getRect(shell), Offset.zero & _size);
          expect(tester.getRect(anchor), initial);
          expect(tester.takeException(), isNull);
        }

        checkWindow();
        first.completeError(StateError('conversation load failed'));
        await tester.pump();
        await tester.pump();
        checkWindow();
        expect(retry.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(retry).dy, greaterThan(initial.bottom));
        expect(empty, findsNothing);
        if (style == BuiltInLayoutSpec.dashboardPlainStyleId) {
          final search = find.byKey(const Key('messaging-sidebar-search'));
          expect(search.hitTestable(), findsOneWidget);
          expect(tester.getCenter(search).dy, initial.center.dy);
          expect(
            find.byKey(const Key('messaging-contact-scroll')),
            findsOneWidget,
          );
          final previous = ClientPlatformPorts.dragWindow;
          addTearDown(() => ClientPlatformPorts.dragWindow = previous);
          var drags = 0;
          ClientPlatformPorts.dragWindow = () async {
            drags++;
          };
          await tester.drag(
            find.byKey(const Key('dashboard-plain-drag-strip')),
            const Offset(50, 0),
          );
          expect(drags, 1);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.drag(
            find.byKey(const Key('messaging-contact-scroll')),
            const Offset(0, 320),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 500));
        } else {
          await tester.tap(retry);
        }
        await tester.pump();
        await tester.pump();
        expect(attempts, 2);
        expect(retry, findsNothing);
        checkWindow();
        await tester.runAsync(composition.dispose);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: macOS,
    );
  }

  testWidgets(
    'only a settled empty list reports no agents, scan retry is independent',
    (tester) async {
      final service = _Discovery();
      final detected = service.scanTargetsResult;
      service.scanTargetsResult = [];
      final controller =
          ClientController(
              portableData: ThrowingPortableDataRoot(),
              agentService: service,
              mobileClientRuntimePlatformOverride: false,
            )
            ..currentSection = ClientSection.agents
            ..localePreference = LocalePreference.english;
      final root = Completer<void>();
      final first = Completer<void>();
      var attempts = 0;
      final composition = await _mount(tester, controller, () async {
        if (++attempts == 1) await first.future;
      }, admission: root.future);
      expect(service.batches, 0);
      controller.targetController.beginInitialDiscovery();
      expect(empty, findsNothing);
      expect(find.text('Loading...'), findsWidgets);
      root.complete();
      await tester.pump();
      await tester.pump();
      expect(attempts, 1);
      first.completeError(StateError('unavailable'));
      await tester.pump();
      await tester.pump();
      expect(empty, findsNothing);
      expect(find.text('Conversations: Unavailable'), findsOneWidget);
      expect(find.text('Unavailable'), findsNothing);
      expect(find.text('Add target'), findsNothing);
      expect(
        find.byKey(const Key('messaging-list-refresh-indicator')),
        findsNothing,
      );
      expect(find.text('Open Settings').hitTestable(), findsOneWidget);
      await tester.tap(retry);
      await tester.pump();
      await tester.pump();
      expect(empty, findsNothing);
      expect(find.text('Scanning available agents...'), findsOneWidget);
      final groups = find.byKey(
        const Key('messaging-conversation-filter-groups'),
      );
      final all = find.byKey(const Key('messaging-conversation-filter-all'));
      final noGroups = find.byKey(
        const Key('messaging-contact-list-no-groups'),
      );
      final filters = find.byKey(const Key('messaging-sidebar-filters'));
      expect(tester.getSize(filters).height, 44);
      expect(tester.getCenter(groups).dy, tester.getCenter(all).dy);
      expect(groups.hitTestable(), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pump(const Duration(milliseconds: 400));
      expect(groups.hitTestable(), findsOneWidget);
      await tester.tap(groups);
      await tester.pump();
      expect(noGroups, findsOneWidget);
      await tester.tap(all);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pump();
      await tester.runAsync(() => controller.scanTargets());
      await tester.pump();
      await tester.pump();
      expect(empty, findsOneWidget);

      await tester.tap(find.byKey(const Key('dashboard-rail-settings')));
      await tester.pump();
      expect(controller.currentSection, ClientSection.settings);
      final beforeReentry = service.batches;
      service.throwScanTargets = true;
      await tester.tap(find.byKey(const Key('dashboard-rail-messages')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(service.batches, greaterThan(beforeReentry));
      await tester.pump(const Duration(milliseconds: 400));
      expect(empty, findsNothing);
      expect(find.text('Agent detection failed'), findsOneWidget);
      await tester.tap(groups);
      await tester.pump();
      expect(noGroups, findsOneWidget);
      expect(find.text('Unavailable'), findsNothing);
      await tester.tap(all);
      await tester.pump();
      final previous = service.batches;
      service.scanTargetsResult = detected;
      service.throwScanTargets = false;
      await tester.tap(find.byKey(const Key('target-scan-retry')));
      await tester.pump();
      await tester.pump();
      expect(service.batches, previous + 1);
      expect(attempts, 2);
      expect(find.text('Agent detection failed'), findsNothing);
      expect(find.byKey(const Key('messaging-contact-scroll')), findsOneWidget);
      await tester.runAsync(composition.dispose);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: macOS,
  );
}
