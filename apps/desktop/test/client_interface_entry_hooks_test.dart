import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/application/features/navigation/controller/client_current_view_tracker.dart';
import 'package:licoup/src/application/features/navigation/controller/client_interface_entry_hook_controller.dart';
import 'package:licoup/src/composition/features/monitoring/monitoring_feature_composition.dart';
import 'package:licoup/src/contracts/presentation/client_current_view.dart';
import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_usage_panel.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/platform/native_client/native_rpc_priority.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

import 'fixtures/client_controller/support/fake_agent_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'restored replacement is Hook-free and bootstrap entry starts one cycle',
    () async {
      final context = await _createInstrumentedController();
      final controller = context.controller;

      // Restore is pure state replacement: no entry work at all.
      controller.currentSection = ClientSection.settings;
      await controller.initialize();

      expect(controller.entryEvents, isEmpty);

      controller.selectSection(ClientSection.agents);
      await _until(() => controller.agentsCalls == 1);

      expect(controller.entryEvents, ['agents']);
    },
  );

  test(
    'interactive selection converges on the Facade and routes once',
    () async {
      final context = await _createInstrumentedController();
      final controller = context.controller;

      await controller.initialize();
      expect(controller.entryEvents, ['agents']);

      // Communication slice: models leads at foreground, devices is a
      // background sibling; both run exactly once per group cycle.
      controller.selectSection(ClientSection.models);
      await _until(
        () => controller.modelsCalls == 1 && controller.devicesCalls == 1,
      );
      expect(controller.modelsBackground, [false]);
      expect(controller.devicesBackground, [true]);
      expect(
        controller.entryEvents.where((event) => event == 'models').length,
        1,
      );
      expect(
        controller.entryEvents.where((event) => event == 'devices').length,
        1,
      );

      // Movement inside the active communication slice only promotes.
      controller.selectSection(ClientSection.devices);
      await Future<void>.delayed(Duration.zero);
      expect(controller.devicesCalls, 1);

      // Conversation re-entry starts a fresh conversation cycle.
      controller.selectSection(ClientSection.agents);
      await _until(() => controller.agentsCalls == 2);
      expect(
        controller.entryEvents.where((event) => event == 'agents').length,
        2,
      );
    },
  );

  test(
    'feature slice shares one cycle and re-entry schedules a fresh one',
    () async {
      final context = await _createInstrumentedController();
      final controller = context.controller;
      await controller.initialize();

      controller.selectSection(ClientSection.skillHub);
      await _until(
        () =>
            controller.skillHubCalls == 1 &&
            controller.agentHubCalls == 1 &&
            controller.pluginCalls == 1,
      );
      expect(controller.skillHubBackground, [false]);
      expect(controller.agentHubBackground, [true]);
      expect(controller.pluginBackground, [true]);

      controller.selectSection(ClientSection.agentHub);
      controller.selectSection(ClientSection.pluginManagement);
      await Future<void>.delayed(Duration.zero);
      expect(controller.skillHubCalls, 1);
      expect(controller.agentHubCalls, 1);
      expect(controller.pluginCalls, 1);

      controller.selectSection(ClientSection.settings);
      controller.selectSection(ClientSection.skillHub);
      await _until(
        () =>
            controller.skillHubCalls == 2 &&
            controller.agentHubCalls == 2 &&
            controller.pluginCalls == 2,
      );
    },
  );

  test(
    'monitoring selection uses only its overridden foreground lane',
    () async {
      final context = await _createInstrumentedController();
      final controller = context.controller;
      final service = controller.agentService as FakeAgentService;
      await controller.initialize();

      controller.selectSection(ClientSection.monitoring);
      await _until(() => controller.monitoringCalls == 1);
      expect(controller.monitoringBackground, [false]);
      expect(service.agentUsageReportCalls, 0);
      expect(service.agentUsageScanCalls, 0);
      expect(controller.agentUsageController.pollingOwnerCount, 1);

      controller.selectSection(ClientSection.monitoring);
      await Future<void>.delayed(Duration.zero);
      expect(controller.monitoringCalls, 1);

      controller.selectSection(ClientSection.settings);
      expect(controller.agentUsageController.pollingOwnerCount, 0);
      controller.selectSection(ClientSection.monitoring);
      await _until(() => controller.monitoringCalls == 2);
      expect(controller.agentUsageController.pollingOwnerCount, 1);
      expect(service.agentUsageReportCalls, 0);
      expect(service.agentUsageScanCalls, 0);
    },
  );

  test(
    'restored monitoring loads once at foreground and refreshes on re-entry',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'lico-entry-monitoring-',
      );
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final service = _PriorityUsageAgentService();
      final controller = ClientController(
        portableData: PortableDataRoot(dataDirectoryOverride: directory),
        agentService: service,
      );
      addTearDown(controller.currentViewTracker.flush);
      addTearDown(controller.dispose);
      await controller.currentViewStore.save(
        controller.portableData,
        ClientCurrentView.welcome(section: ClientSection.monitoring),
      );

      await controller.initialize();
      await _until(() => service.agentUsageScanCalls == 1);
      expect(controller.currentSection, ClientSection.monitoring);
      expect(service.agentUsageReportCalls, 1);
      expect(service.usageBackgrounds, [false, false]);
      expect(controller.agentUsageController.pollingOwnerCount, 1);

      controller.selectSection(ClientSection.monitoring);
      await Future<void>.delayed(Duration.zero);
      expect(service.agentUsageReportCalls, 1);
      expect(service.agentUsageScanCalls, 1);

      controller.selectSection(ClientSection.settings);
      expect(controller.agentUsageController.pollingOwnerCount, 0);
      controller.selectSection(ClientSection.monitoring);
      await _until(() => service.agentUsageScanCalls == 2);
      expect(service.agentUsageReportCalls, 1);
      expect(service.usageBackgrounds, [false, false, false]);
      expect(controller.agentUsageController.pollingOwnerCount, 1);
    },
  );

  testWidgets('leaving monitoring cancels queued polling after settlement', (
    tester,
  ) async {
    final service = _PriorityUsageAgentService()
      ..agentUsageReportGate = Completer<void>();
    final controller = ClientController(
      currentViewTracker: ClientCurrentViewTracker(),
      agentService: service,
    );
    addTearDown(controller.dispose);
    controller.selectSection(ClientSection.monitoring);
    expect(service.agentUsageReportCalls, 1);
    controller.selectSection(ClientSection.settings);
    controller.selectSection(ClientSection.monitoring);
    controller.selectSection(ClientSection.settings);
    expect(controller.agentUsageController.pollingOwnerCount, 0);
    service.agentUsageReportGate!.complete();
    await tester.pump();
    await controller.interfaceEntryHookController.awaitEntry(
      ClientSection.monitoring,
    );

    expect(controller.currentSection, ClientSection.settings);
    expect(controller.agentUsageController.pollingOwnerCount, 0);
    expect(service.agentUsageScanCalls, 1);
    await tester.pump(const Duration(minutes: 11));
    expect(service.agentUsageScanCalls, 1);
  });

  testWidgets(
    'restored panel defers to foreground entry and pauses all polls',
    (tester) async {
      final service = _PriorityUsageAgentService();
      final directory = Directory.systemTemp.createTempSync('lico-mounted-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final controller = ClientController(
        currentViewTracker: ClientCurrentViewTracker(),
        portableData: PortableDataRoot(dataDirectoryOverride: directory),
        agentService: service,
      );
      addTearDown(controller.dispose);
      final monitoring = MonitoringFeatureComposition(controller);
      addTearDown(monitoring.close);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await tester.runAsync(() async {
        await controller.currentViewStore.save(
          controller.portableData,
          ClientCurrentView.welcome(section: ClientSection.monitoring),
        );
        await controller.loadCurrentViewRestore();
      });
      expect(controller.currentSection, ClientSection.monitoring);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLicoTheme(),
          home: Scaffold(body: AgentUsagePanel(binding: monitoring.binding)),
        ),
      );
      await tester.pump();
      expect(service.usageBackgrounds, isEmpty);
      // Dispatch the restored lane under the widget clock, not the real I/O
      // clock, so advancing five minutes exercises its actual polling timer.
      controller.interfaceEntryHookController.requestEntry(
        controller.currentSection,
      );
      await tester.pump();
      await controller.interfaceEntryHookController.awaitEntry(
        controller.currentSection,
      );
      expect(service.usageBackgrounds, [false, false]);
      expect(service.agentUsageReportCalls, 1);
      expect(service.agentUsageScanCalls, 1);
      expect(controller.agentUsageController.pollingOwnerCount, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(minutes: 11));
      expect(controller.agentUsageController.pollingOwnerCount, 1);
      expect(service.agentUsageScanCalls, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(minutes: 4));
      expect(service.agentUsageScanCalls, 1);
      await tester.pump(const Duration(minutes: 1));
      expect(service.agentUsageScanCalls, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.clientExitMonitoringSection();
    },
  );

  test('mobile interactive entry keeps the deferred target contract', () async {
    final context = await _createInstrumentedController(
      mobileClientRuntimePlatformOverride: true,
    );
    final controller = context.controller;

    controller.selectSection(ClientSection.skillHub);
    await Future<void>.delayed(Duration.zero);
    expect(controller.entryEvents, isEmpty);
  });

  test('devices entry reads the CLI devices status', () async {
    final directory = await Directory.systemTemp.createTemp(
      'lico-entry-devices-',
    );
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });
    final agentService = FakeAgentService();
    final controller = ClientController(
      portableData: PortableDataRoot(dataDirectoryOverride: directory),
      agentService: agentService,
    );
    addTearDown(controller.currentViewTracker.flush);
    addTearDown(controller.dispose);

    await controller.initialize();
    controller.selectSection(ClientSection.devices);
    await _until(
      () => agentService.cliCalls.any(
        (call) =>
            call.length == 2 && call[0] == 'network' && call[1] == 'status',
      ),
    );
  });
}

Future<void> _until(bool Function() condition) async {
  for (var attempt = 0; attempt < 400 && !condition(); attempt += 1) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(condition(), isTrue);
}

Future<_InstrumentedEntryContext> _createInstrumentedController({
  bool mobileClientRuntimePlatformOverride = false,
}) async {
  final directory = await Directory.systemTemp.createTemp('lico-entry-hooks-');
  addTearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });
  final controller = _InstrumentedEntryController(
    portableData: PortableDataRoot(dataDirectoryOverride: directory),
    agentService: FakeAgentService(),
    mobileClientRuntimePlatformOverride: mobileClientRuntimePlatformOverride,
  );
  addTearDown(controller.currentViewTracker.flush);
  addTearDown(controller.dispose);
  return _InstrumentedEntryContext(controller);
}

final class _InstrumentedEntryContext {
  _InstrumentedEntryContext(this.controller);

  final _InstrumentedEntryController controller;
}

/// Instrumented entry lanes that record order, priority, and exact counts
/// through the real Facade and scheduler bindings.
final class _InstrumentedEntryController extends ClientController {
  _InstrumentedEntryController({
    super.portableData,
    super.agentService,
    super.mobileClientRuntimePlatformOverride,
  });

  final List<String> entryEvents = [];
  int agentsCalls = 0;
  int modelsCalls = 0;
  int devicesCalls = 0;
  int agentHubCalls = 0;
  int skillHubCalls = 0;
  int pluginCalls = 0;
  int monitoringCalls = 0;
  final List<bool> modelsBackground = [];
  final List<bool> devicesBackground = [];
  final List<bool> agentHubBackground = [];
  final List<bool> skillHubBackground = [];
  final List<bool> pluginBackground = [];
  final List<bool> monitoringBackground = [];

  @override
  Map<ClientSection, ClientInterfaceEntryHookTask>
  resolveInterfaceEntryHookTasks() => {
    ClientSection.agents: _lane('agents', () => agentsCalls += 1),
    ClientSection.monitoring: _lane(
      'monitoring',
      () => monitoringCalls += 1,
      backgrounds: monitoringBackground,
    ),
    ClientSection.models: _lane(
      'models',
      () => modelsCalls += 1,
      backgrounds: modelsBackground,
    ),
    ClientSection.devices: _lane(
      'devices',
      () => devicesCalls += 1,
      backgrounds: devicesBackground,
    ),
    ClientSection.agentHub: _lane(
      'agentHub',
      () => agentHubCalls += 1,
      backgrounds: agentHubBackground,
    ),
    ClientSection.skillHub: _lane(
      'skillHub',
      () => skillHubCalls += 1,
      backgrounds: skillHubBackground,
    ),
    ClientSection.pluginManagement: _lane(
      'pluginManagement',
      () => pluginCalls += 1,
      backgrounds: pluginBackground,
    ),
  };

  ClientInterfaceEntryHookTask _lane(
    String name,
    void Function() record, {
    List<bool>? backgrounds,
  }) {
    return ClientInterfaceEntryHookTask(
      section: ClientSection.values.byName(name),
      action: () async {
        final token = currentRpcPriorityToken();
        backgrounds?.add(token?.background ?? true);
        entryEvents.add(name);
        record();
      },
    );
  }
}

final class _PriorityUsageAgentService extends FakeAgentService {
  final List<bool> usageBackgrounds = [];

  @override
  Future<Map<String, dynamic>> runCli(List<String> args) {
    if (args.length >= 3 &&
        args[0] == 'statistics' &&
        args[1] == 'token' &&
        args[2] == 'usage') {
      usageBackgrounds.add(currentRpcPriorityToken()?.background ?? true);
    }
    return super.runCli(args);
  }
}
