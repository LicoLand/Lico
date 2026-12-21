import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/application/features/agents/contracts/agent_usage_gateway.dart';
import 'package:licoup/src/application/features/agents/controller/agent_usage_controller.dart';
import 'package:licoup/src/backend/features/agents/services/agent_usage_service.dart';
import 'package:licoup/src/composition/features/monitoring/monitoring_feature_composition.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_usage_panel.dart';
import 'package:licoup/src/frontend/shared/ui/lico_activity_animations.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/presentation_semantics.dart';

import 'fixtures/agent_usage_panel/usage_agent_service_fakes.dart';

void main() {
  testWidgets(
    'a panel mounted while the app is inactive still loads the retained report',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final service = _GatedUsageService(fullWindow: true);
      final harness = _Harness(service);
      addTearDown(harness.close);

      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();

      expect(service.reportCalls, 1);
      expect(harness.usage.report?.totalTokens, greaterThan(0));
      expect(harness.usage.report?.agentCount, 3);
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(find.text('Claude Code'), findsWidgets);
      // Suspension retains the registration but stops all timer work.
      expect(harness.usage.pollingOwnerCount, 1);
      await tester.pump(const Duration(minutes: 6));
      expect(service.scanRequests, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(harness.usage.pollingOwnerCount, 1);
      expect(service.scanRequests, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(harness.usage.pollingOwnerCount, 0);
    },
  );

  testWidgets(
    'suspending multiple owners during a poll does not restart a timer',
    (tester) async {
      final service = _GatedUsageService(fullWindow: true);
      final harness = _Harness(service);
      addTearDown(harness.close);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();
      harness.usage.startPolling();
      expect(harness.usage.pollingOwnerCount, 2);
      service.scanGate = Completer<void>();
      await tester.pump(const Duration(minutes: 5));
      expect(service.scanRequests, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      service.scanGate!.complete();
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(harness.usage.pollingOwnerCount, 1);
      await tester.pump(const Duration(minutes: 10));
      expect(service.scanRequests, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(minutes: 5));
      expect(service.scanRequests, 2);
      harness.usage.stopPolling();
    },
  );

  testWidgets(
    'a settled load with no data shows the empty state, not a skeleton',
    (tester) async {
      final service = _GatedUsageService(emptyRetained: true, emptyScan: true);
      final harness = _Harness(service);
      addTearDown(harness.close);

      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();

      expect(harness.usage.loading, isFalse);
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(find.text('No agent usage in the latest report'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a settled empty report can refresh again after a manual failure',
    (tester) async {
      final service = _GatedUsageService(emptyRetained: true, emptyScan: true);
      final harness = _Harness(service);
      addTearDown(harness.close);
      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();
      expect(harness.usage.hasFreshScanCoverage, isTrue);
      expect(harness.usage.report?.hasUsage, isFalse);
      expect(service.scanRequests, 1);

      final refresh = find.byKey(const Key('agent-usage-refresh'));
      final empty = find.text('No agent usage in the latest report');
      service.scanGate = Completer<void>();
      await tester.tap(refresh);
      await tester.pump();
      expect(service.scanRequests, 2);
      expect(find.byType(LicoSpinningRefreshIcon), findsOneWidget);
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(empty, findsWidgets);

      service.scanGate!.completeError(StateError('synthetic scan failure'));
      await tester.pump();
      expect(harness.usage.loadFailed, isTrue);
      expect(
        harness.monitoring.binding.projection.current.phase,
        PresentationPhase.ready,
      );
      expect(harness.controller.lastError, 'agent_usage_scan_failed');
      expect(find.byKey(const Key('agent-usage-retry')), findsNothing);
      expect(find.byType(LicoSpinningRefreshIcon), findsNothing);
      expect(empty, findsWidgets);

      service.scanGate = null;
      await tester.tap(refresh);
      await tester.pump();
      expect(service.scanRequests, 3);
      expect(service.refreshRequests, 2);
      expect(harness.usage.loadFailed, isFalse);
      expect(empty, findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('an idle panel with no report shows the empty state', (
    tester,
  ) async {
    final harness = _Harness(_GatedUsageService());
    addTearDown(harness.close);

    await tester.pumpWidget(
      _app(
        AgentUsagePanel(binding: harness.monitoring.binding, autoLoad: false),
      ),
    );
    await tester.pump();

    expect(
      harness.monitoring.binding.projection.current.phase,
      PresentationPhase.idle,
    );
    expect(find.byType(LicoLoadingIndicator), findsNothing);
    expect(find.text('No agent usage in the latest report'), findsWidgets);
    expect(find.byKey(const Key('agent-usage-refresh')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a newer single-agent diagnostic report never shadows the workspace report',
    (tester) async {
      final service = _GatedUsageService(
        fullWindow: true,
        newerDiagnosticReport: true,
      )..scanGate = Completer<void>();
      final harness = _Harness(service);
      addTearDown(harness.close);

      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();

      expect(harness.usage.reports, hasLength(2));
      expect(harness.usage.report?.agentCount, 3);
      expect(harness.usage.report?.totalTokens, greaterThan(0));
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(find.text('Claude Code'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      service.scanGate!.complete();
    },
  );

  testWidgets(
    'the retained report renders while the scan and directory read are pending',
    (tester) async {
      final service = _GatedUsageService()
        ..scanGate = Completer<void>()
        ..registryGate = Completer<void>();
      final harness = _Harness(service);
      addTearDown(harness.close);

      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();

      expect(service.scanRequests, 1);
      expect(service.scanGate!.isCompleted, isFalse);
      expect(harness.usage.loading, isTrue);
      expect(
        harness.monitoring.binding.projection.current.phase,
        PresentationPhase.loading,
      );
      expect(harness.usage.report?.totalTokens, greaterThan(0));
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(find.text('Claude Code'), findsWidgets);

      service.scanGate!.complete();
      await tester.pump();
      expect(harness.usage.loading, isTrue);
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(find.text('Claude Code'), findsWidgets);

      service.registryGate!.complete();
      await tester.pump();
      expect(harness.usage.loading, isFalse);
      expect(find.text('Claude Code'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a cold scan past its deadline fails visibly and Retry recovers',
    (tester) async {
      final service = _GatedUsageService(emptyRetained: true)
        ..scanGate = Completer<void>()
        ..registryGate = Completer<void>();
      final harness = _Harness(
        service,
        usageService: const AgentUsageService(
          scanTimeout: Duration(seconds: 2),
        ),
      );
      addTearDown(harness.close);

      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();
      expect(find.byType(LicoLoadingIndicator), findsOneWidget);
      expect(find.byKey(const Key('agent-usage-retry')), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      // The model-directory read is still pending, but it cannot produce
      // usage, so it does not hold the failure behind the loading frame.
      expect(service.registryGate!.isCompleted, isFalse);
      expect(harness.usage.report, isNull);
      expect(harness.usage.loadFailed, isTrue);
      expect(harness.usage.loading, isFalse);
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(
        find.text('Usage could not be loaded. Refresh to retry.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('agent-usage-retry')), findsOneWidget);

      // The native scan finished after the deadline and retained its report.
      service.scanGate!.complete();
      await tester.pump();
      service
        ..emptyRetained = false
        ..scanGate = null;
      await tester.tap(find.byKey(const Key('agent-usage-retry')));
      await tester.pump();
      expect(harness.usage.loadFailed, isFalse);
      expect(harness.usage.report?.totalTokens, greaterThan(0));
      expect(find.byKey(const Key('agent-usage-retry')), findsNothing);
      expect(find.text('Claude Code'), findsWidgets);

      service.registryGate!.complete();
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Retry joins a timed-out native scan while reports stay empty', (
    tester,
  ) async {
    final service = _GatedUsageService(emptyRetained: true)
      ..scanGate = Completer<void>();
    final harness = _Harness(
      service,
      usageService: const AgentUsageService(scanTimeout: Duration(seconds: 2)),
    );
    addTearDown(harness.close);
    await tester.pumpWidget(_app(harness.panel));
    await tester.pump(const Duration(seconds: 3));
    expect(harness.usage.reports, isEmpty);
    expect(service.scanRequests, 1);
    await tester.tap(find.byKey(const Key('agent-usage-retry')));
    await tester.pump();
    expect(service.reportCalls, 2);
    expect(service.scanRequests, 1);
    expect(harness.usage.loading, isTrue);
    await tester.pump(const Duration(seconds: 1));
    service.scanGate!.complete();
    await tester.pump();
    expect(harness.usage.loading, isFalse);
    expect(harness.usage.loadFailed, isFalse);
    expect(find.text('Claude Code'), findsWidgets);
    expect(find.byKey(const Key('agent-usage-retry')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final summaryOnly in [false, true]) {
    testWidgets(
      'request-only rows survive pending refresh and timeout (summary only: $summaryOnly)',
      (tester) async {
        final service = _GatedUsageService(
          requestOnly: true,
          summaryOnly: summaryOnly,
        )..scanGate = Completer<void>();
        final harness = _Harness(
          service,
          usageService: const AgentUsageService(
            scanTimeout: Duration(seconds: 2),
          ),
        );
        addTearDown(harness.close);
        await tester.pumpWidget(_app(harness.panel));
        await tester.pump();
        expect(harness.usage.report?.totalTokens, 0);
        expect(service.scanRequests, 1);
        await tester.tap(find.byKey(const Key('agent-usage-grouping-model')));
        await tester.pump();
        expect(find.text('Included · 5 requests'), findsOneWidget);
        expect(find.byType(LicoLoadingIndicator), findsNothing);
        expect(find.byType(LicoSpinningRefreshIcon), findsOneWidget);

        await tester.pump(const Duration(seconds: 3));
        expect(harness.usage.loadFailed, isTrue);
        expect(find.byType(LicoSpinningRefreshIcon), findsNothing);
        expect(find.byKey(const Key('agent-usage-retry')), findsNothing);
        expect(
          find.text('Usage could not be loaded. Refresh to retry.'),
          findsNothing,
        );
        expect(find.text('Included · 5 requests'), findsOneWidget);
        service.scanGate!.complete();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'a scan past its deadline keeps an already retained report on screen',
    (tester) async {
      final service = _GatedUsageService()..scanGate = Completer<void>();
      final harness = _Harness(
        service,
        usageService: const AgentUsageService(
          scanTimeout: Duration(seconds: 2),
        ),
      );
      addTearDown(harness.close);

      await tester.pumpWidget(_app(harness.panel));
      await tester.pump();
      expect(find.text('Claude Code'), findsWidgets);

      await tester.pump(const Duration(seconds: 3));
      expect(harness.usage.loading, isFalse);
      expect(harness.usage.report?.totalTokens, greaterThan(0));
      expect(find.byType(LicoLoadingIndicator), findsNothing);
      expect(
        find.text('Usage could not be loaded. Refresh to retry.'),
        findsNothing,
      );
      expect(find.text('Claude Code'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      service.scanGate!.complete();
    },
  );

  group('retained report selection', () {
    test(
      'prefers the newest multi-agent report over newer scoped ones',
      () async {
        final now = DateTime.now().toUtc();
        final workspace = _report(
          agents: 19,
          tokens: 1900,
          generatedAt: now.subtract(const Duration(minutes: 5)),
        );
        final olderWorkspace = _report(
          agents: 18,
          tokens: 1800,
          generatedAt: now.subtract(const Duration(hours: 3)),
        );
        final gateway = _ListGateway([
          _report(agents: 1, tokens: 0, generatedAt: now),
          _report(
            agents: 0,
            tokens: 0,
            generatedAt: now.add(const Duration(seconds: 1)),
          ),
          olderWorkspace,
          workspace,
        ]);
        final controller = _controller(gateway);
        addTearDown(controller.dispose);

        await controller.loadReports(showProgress: false);

        expect(controller.report?.agentCount, 19);
        expect(controller.report?.totalTokens, 1900);
      },
    );

    test(
      'falls back to the newest report when none covers several agents',
      () async {
        final now = DateTime.now().toUtc();
        final gateway = _ListGateway([
          _report(
            agents: 1,
            tokens: 10,
            generatedAt: now.subtract(const Duration(hours: 1)),
          ),
          _report(agents: 1, tokens: 20, generatedAt: now),
        ]);
        final controller = _controller(gateway);
        addTearDown(controller.dispose);

        await controller.loadReports(showProgress: false);

        expect(controller.report?.agentCount, 1);
        expect(controller.report?.totalTokens, 20);
      },
    );
  });

  group('usage command deadlines', () {
    testWidgets('registry refresh stays joinable until the transport settles', (
      tester,
    ) async {
      final runner = _GatedUsageService()..refreshGate = Completer<void>();
      const service = AgentUsageService(
        registryRefreshTimeout: Duration(seconds: 2),
      );
      final deadline = expectLater(
        service.refreshModelRegistry(agentService: runner),
        throwsA(isA<TimeoutException>()),
      );
      await tester.pump(const Duration(seconds: 3));
      await deadline;
      final retry = service.refreshModelRegistry(agentService: runner);
      expect(runner.refreshRequests, 1);
      runner.refreshGate!.complete();
      expect((await retry).ok, isTrue);
      await service.refreshModelRegistry(agentService: runner);
      expect(runner.refreshRequests, 2);
    });

    test('scan flights isolate runners and normalized arguments', () async {
      final first = _GatedUsageService();
      final second = _GatedUsageService();
      const service = AgentUsageService();
      await Future.wait([
        service.scan(agentService: first, agentId: ' codex ', historyDays: 91),
        service.scan(agentService: first, agentId: 'codex'),
        service.scan(agentService: first, agentId: 'codex', historyDays: 7),
        service.scan(agentService: first, agentId: 'codex', forceRefresh: true),
        service.scan(agentService: first),
        service.scan(agentService: second, agentId: 'codex'),
      ]);
      expect(first.scanRequests, 4);
      expect(second.scanRequests, 1);
      await service.scan(agentService: first, agentId: 'codex');
      expect(first.scanRequests, 5);
    });

    test(
      'report and scan reject with TimeoutException past the deadline',
      () async {
        final runner = _HangingService();
        const service = AgentUsageService(
          reportTimeout: Duration(milliseconds: 20),
          scanTimeout: Duration(milliseconds: 20),
          registryReadTimeout: Duration(milliseconds: 20),
        );
        await expectLater(
          service.reports(agentService: runner),
          throwsA(isA<TimeoutException>()),
        );
        await expectLater(
          service.scan(agentService: runner),
          throwsA(isA<TimeoutException>()),
        );
        await expectLater(
          service.readModelRegistry(agentService: runner),
          throwsA(isA<TimeoutException>()),
        );
        runner.release();
      },
    );
  });
}

final class _Harness {
  _Harness(UsageAgentService service, {AgentUsageService? usageService})
    : controller = ClientController(
        agentService: service,
        agentUsageService: usageService,
      ) {
    monitoring = MonitoringFeatureComposition(controller);
    panel = AgentUsagePanel(binding: monitoring.binding);
  }

  final ClientController controller;
  late final MonitoringFeatureComposition monitoring;
  late final AgentUsagePanel panel;

  AgentUsageController get usage => controller.agentUsageController;

  Future<void> close() async {
    await monitoring.close();
    controller.dispose();
  }
}

Widget _app(Widget body) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: const [Locale('zh'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  theme: buildLicoTheme(),
  home: Scaffold(body: body),
);

/// Synthetic `licoup` responses only; no test reads a real data home.
final class _GatedUsageService extends UsageAgentService {
  _GatedUsageService({
    this.fullWindow = false,
    this.requestOnly = false,
    this.summaryOnly = false,
    this.emptyRetained = false,
    this.emptyScan = false,
    this.newerDiagnosticReport = false,
  }) : super(
         reportGeneratedAt: DateTime.now()
             .toUtc()
             .subtract(const Duration(minutes: 10))
             .toIso8601String(),
       );

  final bool fullWindow;
  final bool requestOnly;
  final bool summaryOnly;
  bool emptyRetained;
  final bool emptyScan;
  final bool newerDiagnosticReport;
  Completer<void>? scanGate;
  Completer<void>? registryGate;
  Completer<void>? refreshGate;
  int refreshRequests = 0;
  int scanRequests = 0;

  @override
  Future<Map<String, dynamic>> runCli(List<String> args) async {
    if (args.length >= 4 &&
        args[0] == 'statistics' &&
        args[1] == 'token' &&
        args[2] == 'usage' &&
        args[3] == 'report') {
      final response = await super.runCli(args);
      if (emptyRetained) {
        return {...response, 'reports': <Object>[]};
      }
      if (requestOnly) {
        const requests = {
          'totalRequests': 5,
          'modelTokenUsage': {
            'included': {'requestCount': 5, 'tokenUnavailableRequests': 5},
          },
        };
        return {
          ...response,
          'reports': [
            {
              ...(response['reports'] as List).first as Map<String, dynamic>,
              'summary': {
                'agentCount': summaryOnly ? 0 : 1,
                if (summaryOnly) ...requests,
              },
              'agents': [
                if (!summaryOnly)
                  {
                    'agentId': 'copilot',
                    'label': 'Copilot',
                    'status': 'detected',
                    'history': requests,
                  },
              ],
            },
          ],
        };
      }
      final retained = [
        for (final entry in response['reports'] as List)
          {
            ...entry as Map<String, dynamic>,
            if (fullWindow) 'window': {'days': 90},
          },
      ];
      if (newerDiagnosticReport) {
        final workspace = retained.first;
        retained.insert(0, {
          ...workspace,
          'generatedAt': DateTime.now().toUtc().toIso8601String(),
          'window': {'days': 90},
          'summary': {'agentCount': 1, 'totalTokens': 0, 'confidence': ''},
          'agents': [
            {
              'agentId': 'codex',
              'label': 'Codex',
              'status': 'detected',
              'history': {'totalTokens': 0},
            },
          ],
        });
      }
      return {...response, 'reports': retained};
    }
    if (args.length >= 4 &&
        args[0] == 'statistics' &&
        args[1] == 'token' &&
        args[2] == 'usage' &&
        args[3] == 'scan') {
      scanRequests += 1;
      await scanGate?.future;
      final response = await super.runCli(args);
      return emptyScan
          ? {
              ...response,
              'agents': <Object>[],
              'summary': {
                'agentCount': 0,
                'totalTokens': 0,
                'totalRequests': 0,
              },
            }
          : response;
    }
    if (args.length >= 2 &&
        args.length >= 3 &&
        args[0] == 'statistics' &&
        args[1] == 'models' &&
        args[2] == 'refresh') {
      refreshRequests++;
      await refreshGate?.future;
      return {'ok': true, 'status': 'ready'};
    }
    if (args.length >= 3 &&
        args[0] == 'statistics' &&
        args[1] == 'models' &&
        args[2] == 'read') {
      await registryGate?.future;
      return {'ok': true, 'status': 'ready', 'revision': 'synthetic-registry'};
    }
    return super.runCli(args);
  }
}

final class _HangingService extends UsageAgentService {
  final _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<Map<String, dynamic>> runCli(List<String> args) async {
    await _gate.future;
    return super.runCli(args);
  }
}

final class _ListGateway implements AgentUsageGateway {
  _ListGateway(this.retained);

  final List<AgentUsageReport> retained;

  @override
  Future<List<AgentUsageReport>> reports({int limit = 10}) async => retained;

  @override
  Future<AgentUsageReport> scan({
    String agentId = '',
    bool forceRefresh = false,
    int historyDays = 90,
  }) async => retained.first;

  @override
  Future<AgentModelRegistryResult> readModelRegistry() async =>
      const AgentModelRegistryResult(ok: true, status: 'ready', revision: 'x');

  @override
  Future<AgentModelRegistryResult> refreshModelRegistry() async =>
      const AgentModelRegistryResult(ok: true, status: 'ready', revision: 'x');
}

AgentUsageController _controller(AgentUsageGateway gateway) =>
    AgentUsageController(
      gateway: gateway,
      selectedAgentId: () => '',
      onStatus:
          ({
            required chinese,
            required english,
            required caption,
            errorCode = '',
          }) {},
    );

AgentUsageReport _report({
  required int agents,
  required int tokens,
  required DateTime generatedAt,
}) {
  final perAgent = agents == 0 ? 0 : tokens ~/ agents;
  return AgentUsageReport(
    schemaVersion: AgentUsageReport.currentSchemaVersion,
    generatedAt: generatedAt.toIso8601String(),
    summary: {
      'agentCount': agents,
      'totalTokens': tokens,
      'confidence': 'high',
    },
    agents: [
      for (var index = 0; index < agents; index++)
        AgentUsageAgentSummary(
          agentId: 'agent-$index',
          label: 'Agent $index',
          status: 'detected',
          history: {'totalTokens': perAgent},
          confidence: 'high',
        ),
    ],
    warnings: const [],
    window: const {'days': 90},
  );
}
