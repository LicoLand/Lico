import 'dart:io';

import 'support/native_launch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/composition/agent_resource_usage_gateway_adapter.dart';
import 'package:licoup/src/application/composition/provider_quota_gateway_adapter.dart';
import 'package:licoup/src/application/features/models/controller/llm_gateway_lifecycle_controller.dart';
import 'package:licoup/src/application/features/plugin_management/controller/package_center_controller.dart';
import 'package:licoup/src/backend/features/agents/services/agent_usage_service.dart';
import 'package:licoup/src/backend/features/devices/devices_service.dart';
import 'package:licoup/src/backend/features/settings/services/client_update_service.dart';
import 'package:licoup/src/backend/features/settings/services/migration_service.dart';
import 'package:licoup/src/backend/features/settings/services/optional_collaboration_service.dart';
import 'package:licoup/src/contracts/agent_resource_usage_models.dart';
import 'package:licoup/src/contracts/conversation_native_port.dart';
import 'package:licoup/src/contracts/llm_vault_authorization.dart';
import 'package:licoup/src/contracts/plugin_window_host_models.dart';
import 'package:licoup/src/contracts/provider_quota_models.dart';
import 'package:licoup/src/platform/native_client/agent_service.dart';
import 'package:licoup/src/platform/native_client/agent_service_stdio_rpc.dart';
import 'package:licoup/src/platform/native_client/native_cli_ports.dart';
import 'package:licoup/src/platform/native_client/native_collaboration_run_port.dart';
import 'package:licoup/src/platform/native_client/native_plugin_window_host_port.dart';
import 'package:licoup/src/projections/settings/settings_autostart_projection_source.dart';

void main() {
  test(
    'non-conversation domains stay 100% healthy when conversation serve --stdio fails',
    () async {
      if (Platform.isWindows) return;
      final tempDir = await Directory.systemTemp.createTemp(
        'licoup-bulkhead-isolation-',
      );
      addTearDown(() => tempDir.delete(recursive: true));

      final fakeCli = File('${tempDir.path}/licoup');
      await fakeCli.writeAsString(r'''#!/bin/sh
test "$1" = --data-home && test "$3" = --owner-pid || exit 1
shift 4
# Fail conversation stdio immediately to simulate a bricked conversation pipe.
if [ "$1" = "conversation" ] && [ "$2" = "serve" ] && [ "$3" = "--stdio" ]; then
  echo "transport_failed" >&2
  exit 1
fi
# Record every invocation for inspection.
printf '%s\n' "$*" >> "$LICO_BULKHEAD_LOG"
case "$1" in
  targets)
    if [ "$2" = "catalog" ]; then
      printf '{"ok":true,"targetIds":["codex"]}\n'
    elif [ "$2" = "scan" ]; then
      cat >/dev/null
      printf '{"ok":true,"results":[{"targetId":"codex","ok":true,"candidate":{"id":"codex","displayName":"Codex","visibleInClient":true}}]}\n'
    else
      printf '{"ok":true}\n'
    fi
    ;;
  statistics)
    if [ "$2" = "token" ]; then
      printf '{"schemaVersion":7,"mode":"local-token-usage","tokenSourceMode":"native-metadata-first-incremental","reports":[]}\n'
    elif [ "$2" = "quota" ]; then
      printf '{"schemaVersion":"v0.0.1:provider-quota-snapshots-1","generatedAt":"","snapshots":[]}\n'
    elif [ "$2" = "resource" ]; then
      printf '{"schemaVersion":1,"generatedAt":"","agents":[],"summary":{}}\n'
    else
      printf '{"ok":true}\n'
    fi
    ;;
  gateway)
    if [ "$2" = "llm" ]; then
      printf '{"ok":true,"state":"running","managed":true,"port":24174}\n'
    elif [ "$2" = "credentials" ]; then
      printf '{"ok":true,"supported":true,"migrationPending":false,"entries":[]}\n'
    else
      printf '{"ok":true}\n'
    fi
    ;;
  network)
    cat >/dev/null
    printf '{"ok":true,"enrolled":false,"peers":[]}\n'
    ;;
  extensions)
    if [ "$2" = "ui" ] && [ "$3" = "catalog" ]; then
      printf '{"ok":true,"plugins":[{"id":"example.plugin.workflow","name":"Workflow Plugin","entry":"ui/page.json"}]}\n'
    elif [ "$2" = "package" ]; then
      printf '{"schemaVersion":"licoup.package-lifecycle.v1","packages":[]}\n'
    elif [ "$2" = "collaboration" ]; then
      printf '{"capabilityEnabled":false,"pluginInstalled":false,"pluginLoaded":false,"loadPolicy":"explicit-command-only"}\n'
    else
      printf '{"ok":true,"runs":[]}\n'
    fi
    ;;
  system)
    if [ "$2" = "update" ]; then
      printf '{"ok":true,"phase":"idle","runningVersion":"0.6.0","runningReleaseTrack":"stable","targetReleaseTrack":"stable"}\n'
    else
      printf '{"ok":true,"supported":true}\n'
    fi
    ;;
  migrate)
    if [ "$2" = "status" ]; then
      printf '{"schemaVersion":"licoup.migrate.status.v1","activePatchVersion":"1.0.0","hotPatchInstalled":false,"pendingMigrations":[{"domain":"conversation","fromGeneration":"20","itemCount":4}]}\n'
    elif [ "$2" = "run" ]; then
      printf '{"schemaVersion":"licoup.migrate.run.v1","ok":true,"patchVersion":"1.0.0","migratedDomains":["conversation"]}\n'
    else
      printf '{"ok":true}\n'
    fi
    ;;
  *)
    printf '{"ok":false,"error":"unexpected_domain"}\n' >&2
    exit 2
    ;;
esac
''');
      final chmod = await Process.run('chmod', ['+x', fakeCli.path]);
      expect(chmod.exitCode, 0);

      final logFile = File('${tempDir.path}/invocations.log');
      final context = _RecordingProcessContext(
        fakeCli,
        environment: {'LICO_BULKHEAD_LOG': logFile.path},
      );
      final service = AgentService(
        processContext: context,
        persistentStdioRpcEnabled: true,
      );
      addTearDown(service.dispose);

      // Conversation stdio MUST fail immediately when invoked.
      await expectLater(
        service.conversationNativePort.executeClientConversation(
          ClientConversationCommand(const {'action': 'conversation.list'}),
        ),
        throwsA(isA<NativeConversationException>()),
      );
      expect(
        context.startedArguments.first,
        equals(const ['conversation', 'serve', '--stdio']),
      );
      final conversationStartsBefore = context.startedArguments
          .where((args) => args.first == 'conversation')
          .length;

      // 1. Targets (including --stdin-json batch scan).
      final catalogIds = await service.targetCatalogIds();
      expect(catalogIds, {'codex'});
      final scanBatch = await service.scanTargetsBatch(const ['codex']);
      expect(scanBatch.slots.single.targetId, 'codex');

      // 2. Statistics.
      final usageReports = await const AgentUsageService().reports(
        agentService: service,
      );
      expect(usageReports, isEmpty);
      final quota = await ProviderQuotaGatewayAdapter(
        runner: service,
      ).snapshot();
      expect(quota.schemaVersion, providerQuotaSnapshotsSchema);
      expect(quota.snapshots, isEmpty);
      final resource = await AgentResourceUsageGatewayAdapter(
        runner: service,
      ).scan(clientPid: 123);
      expect(
        resource.schemaVersion,
        AgentResourceUsageReport.currentSchemaVersion,
      );

      // 3. Gateway (lifecycle + credentials inventory).
      final gatewayController = LlmGatewayLifecycleController(
        agentService: service,
        readSettings: () async => const {},
      );
      addTearDown(gatewayController.dispose);
      await gatewayController.detect();
      expect(gatewayController.state, LlmGatewayRuntimeState.running);
      final vault = LlmVaultAuthorization();
      await vault.refreshInventory(service);
      expect(vault.inventoryHydrated, isTrue);

      // 4. Network (status + --stdin-json enroll).
      final devices = DevicesService(runner: service);
      final netStatus = await devices.status();
      expect(netStatus.enrolled, isFalse);
      await devices.enroll(
        station: 'https://station.example',
        invitation: 'invite-123',
      );

      // 5. Extensions (ui catalog + collaboration runs + package + collaboration).
      final pluginHost = NativePluginWindowHostPort(
        executor: _ServiceExecutor(service),
        dataRoot: () async => tempDir.path,
      );
      addTearDown(pluginHost.dispose);
      final plugins = await pluginHost.watchCatalog().firstWhere(
        (items) => items.isNotEmpty,
      );
      expect(plugins.single.id, 'example.plugin.workflow');
      expect(plugins.single, isA<PluginWindowManifest>());
      final collabRuns = NativeCollaborationRunPort(
        executor: _ServiceExecutor(service),
        dataRoot: () async => tempDir.path,
      );
      expect(await collabRuns.watchConversation('conv-1').first, isNull);
      final pkgController = PackageCenterController(
        runner: service,
        onStatus: (_) {},
      )..useDataRoot(tempDir.path);
      await pkgController.refresh();
      expect(pkgController.loaded, isTrue);
      final collabState = await OptionalCollaborationService(
        runner: service,
      ).status();
      expect(collabState.capabilityEnabled, isFalse);

      // 6. System (update + autostart).
      final updateStatus = await const ClientUpdateService().status(
        agentService: service,
      );
      expect(updateStatus, isNotNull);
      final autostart = SettingsAutostartProjectionSource(
        runner: service,
        readGatewayPort: () => 24174,
      );
      addTearDown(autostart.dispose);
      await autostart.refresh();
      expect(autostart.current.supported, isTrue);

      // 7. Migrate (status + run + dismiss).
      final migration = MigrationService(runner: service);
      final migStatus = await migration.status();
      expect(migStatus.hasPending, isTrue);
      expect(migStatus.totalItemCount, 4);
      final migRun = await migration.run();
      expect(migRun.ok, isTrue);
      expect(migRun.migratedDomains, ['conversation']);
      await migration.dismiss(domain: 'conversation', fromGeneration: '20');

      // Verify ZERO additional conversation stdio spawns occurred.
      final conversationStartsAfter = context.startedArguments
          .where((args) => args.first == 'conversation')
          .length;
      expect(conversationStartsAfter, conversationStartsBefore);

      // Verify every non-conversation invocation carried `--json`.
      final lines = await logFile.readAsLines();
      expect(lines, isNotEmpty);
      for (final line in lines) {
        expect(line, endsWith('--json'));
      }
    },
  );

  test(
    'NativeStdioRpcClient rejects non-conversation domains with domain_channel_isolated',
    () async {
      final client = NativeStdioRpcClient(
        processContext: _ThrowingProcessContext(),
      );
      addTearDown(client.dispose);

      for (final domain in const [
        'targets',
        'statistics',
        'gateway',
        'network',
        'extensions',
        'migrate',
        'system',
      ]) {
        await expectLater(
          client.execute([domain, 'status']),
          throwsA(
            isA<LicoClientRpcException>().having(
              (error) => error.code,
              'code',
              'domain_channel_isolated',
            ),
          ),
        );
      }
    },
  );
}

final class _ServiceExecutor implements NativeCommandExecutor {
  const _ServiceExecutor(this._service);
  final AgentService _service;

  @override
  Future<Map<String, dynamic>> execute(List<String> arguments) =>
      _service.runCli(arguments);
}

final class _RecordingProcessContext
    implements NativeCliProcessContext, NativeCliLaunchRoot {
  _RecordingProcessContext(this.executable, {this.environment});

  final File executable;
  final Map<String, String>? environment;
  final startedArguments = <List<String>>[];

  @override
  Duration get requestTimeout => const Duration(seconds: 5);

  @override
  Future<String?> launchDataHome() async => executable.parent.path;
  @override
  Future<Map<String, String>?> buildEnvironment() async => {...?environment};

  @override
  Future<File?> resolveCliBinary() async => executable;

  @override
  Future<Process> startProcess(
    String executable,
    List<String> arguments,
    Map<String, String>? environment, {
    ProcessStartMode mode = ProcessStartMode.normal,
  }) {
    startedArguments.add(
      nativeCommand(arguments, dataHome: this.executable.parent.path),
    );
    return Process.start(
      executable,
      arguments,
      environment: environment,
      includeParentEnvironment: false,
      mode: mode,
    );
  }
}

final class _ThrowingProcessContext implements NativeCliProcessContext {
  @override
  Duration get requestTimeout => const Duration(seconds: 1);

  @override
  Future<Map<String, String>?> buildEnvironment() async =>
      throw StateError('must_not_spawn');

  @override
  Future<File?> resolveCliBinary() async => throw StateError('must_not_spawn');

  @override
  Future<Process> startProcess(
    String executable,
    List<String> arguments,
    Map<String, String>? environment, {
    ProcessStartMode mode = ProcessStartMode.normal,
  }) => throw StateError('must_not_spawn');
}
