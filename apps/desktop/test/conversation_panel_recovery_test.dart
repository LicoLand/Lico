import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:licoup/src/application/features/navigation/controller/client_current_view_tracker.dart';
import 'package:licoup/src/composition/client_hydration.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/conversation_native_port.dart';
import 'package:licoup/src/contracts/presentation/client_current_view.dart';

import 'fixtures/client_controller/support/client_controller_scenario_dependencies.dart';
import 'fixtures/client_controller/support/fake_agent_service.dart';

const _local = ClientConversation.defaultLocalAgentGroupId;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ClientController client;
  late _ConversationPort native;
  late _Discovery agents;

  setUp(() async {
    final root = await Directory.systemTemp.createTemp('panel-recovery-');
    native = _ConversationPort();
    agents = _Discovery();
    client = ClientController(
      portableData: PortableDataRoot(dataDirectoryOverride: root),
      agentService: agents,
      conversationNativePort: native,
      currentViewTracker: ClientCurrentViewTracker(),
    );
    addTearDown(() async {
      await client.close();
      await client.currentViewTracker.flush();
      client.currentViewTracker.dispose();
      await root.delete(recursive: true);
    });
  });

  test(
    'list failure waits for explicit retry; failed discovery retries too',
    () async {
      native.failure = 'conversation.list';
      agents.scanTargetsResult = [];
      agents.throwScanTargets = true;
      late Future<void> panel;
      await client.initializeWithOptions(
        runBackgroundSteps: false,
        startPanelHydration: () {
          panel = expectLater(
            client.hydrateConversationPanel(),
            throwsStateError,
          );
        },
      );
      await panel;
      await client.interfaceEntryHookController.awaitEntry(
        ClientSection.agents,
      );
      expect(native.lists, 1);
      expect(client.targetController.initialDiscoveryPending, isFalse);
      expect(client.targetController.lastErrorCode, 'target_scan_failed');
      final attempts = agents.scanTargetsCalls;
      expect(attempts, greaterThan(0));
      expect(agents.batches, 1);
      expect(
        agents.scannedBatchTargetIds,
        unorderedEquals(AgentService.packagedScanTargetIds),
      );
      native.failure = null;
      agents.throwScanTargets = false;
      await client.hydrateConversationPanel();
      expect(native.lists, 2);
      expect(
        client.clientConversationController.groupConversations.single.id,
        _local,
      );
      expect(client.targetController.lastErrorCode, isEmpty);
      expect(agents.scanTargetsCalls, greaterThan(attempts));
      expect(agents.batches, 2);
      expect(client.scannedTargets, isEmpty);
    },
  );

  test('discovery stays pending between Local and scan completion', () async {
    agents.scanTargetsResult = [];
    final release = agents.scanGate = Completer<void>();
    final startup = client.initializeWithOptions(
      runBackgroundSteps: false,
      startPanelHydration: () {
        expect(client.targetController.initialDiscoveryPending, isTrue);
        expect(agents.scanTargetsCalls, 0);
      },
    );
    await agents.scanStarted.future;
    expect(client.clientConversationController.catalogAvailable, isTrue);
    expect(client.targetController.initialDiscoveryPending, isTrue);
    release.complete();
    await startup;
    await client.interfaceEntryHookController.awaitEntry(ClientSection.agents);
    expect(client.targetController.initialDiscoveryPending, isFalse);
  });

  for (final switchToLocal in [true, false]) {
    test(
      'failed saved read consumes restore, user switch: $switchToLocal',
      () async {
        native.list = [_ConversationPort.local, _ConversationPort.saved];
        native.savedGate = Completer<void>();
        await client.currentViewStore.save(
          client.portableData,
          ClientCurrentView.group(conversationId: 'saved'),
        );
        final startup = client.initializeWithOptions(runBackgroundSteps: false);
        await native.savedStarted.future;
        final conversations = client.clientConversationController;
        if (switchToLocal) await conversations.selectConversation(_local);
        native.savedGate!.complete();
        await startup;
        expect(native.savedReads, 1);
        expect(agents.scanTargetsCalls, greaterThan(0));
        if (switchToLocal) {
          expect(conversations.selectedConversation?.id, _local);
          expect(
            client.currentViewTracker.current?.groupConversationId,
            _local,
          );
          await client.currentViewTracker.flush();
          final stored = await client.currentViewStore.load(
            client.portableData,
          );
          expect(stored?.groupConversationId, _local);
        } else {
          expect(conversations.failureStage, 'view-restore');
          native.savedGate = null;
          await conversations.selectConversation('saved');
          expect(conversations.selectedConversation?.id, 'saved');
        }
        expect(conversations.failureCode, isEmpty);
      },
    );
  }

  testWidgets('panel retry resumes polling without a second list refresh', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        hydrationPortsProvider.overrideWithValue(
          ClientHydrationPorts(
            lifecycle: (_) async {},
            catalog: () async {},
            gateway: () async {},
            conversations: client.hydrateConversationPanel,
          ),
        ),
      ],
    );
    final panel = panelHydrationProvider(HydrationPanel.conversations);
    final controller = client.clientConversationController;
    try {
      native.failure = 'conversation.list';
      await expectLater(container.read(panel.future), throwsStateError);
      native.failure = null;
      await container.refresh(panel.future);
      expect(container.read(panel).hasError, isFalse);
      // Selection and shutdown enqueue real diagnostic file writes. Keep
      // those outside the widget clock so close can drain the same queue.
      await tester.runAsync(() => controller.selectConversation(_local));
      expect(native.lists, 2);
      expect(native.localReads, 1);
      await tester.pump(const Duration(seconds: 31));
      expect(native.localReads, 2);
      expect(native.lists, 2);
    } finally {
      container.dispose();
      await tester.runAsync(client.close);
    }
  });

  test(
    'entry joins the list read and unrelated errors cannot poison it',
    () async {
      native.gate = Completer<void>();
      final panel = client.hydrateConversationPanel();
      await native.started.future;
      final controller = client.clientConversationController;
      final entry = controller.initialize(retry: false);
      native.gate!.complete();
      await Future.wait([panel, entry]);
      controller.surfaceFailure('send', 'conversation_operation_failed');
      await client.hydrateConversationPanel();
      expect(native.lists, 1);
      expect(controller.failureStage, 'send');
      expect(controller.groupConversations.single.id, _local);
    },
  );

  for (final action in ['conversation.get', 'conversation.events.page']) {
    test(
      '$action failure keeps Local visible and selection retries just Local',
      () async {
        native.failure = action;
        await client.hydrateConversationPanel();
        final controller = client.clientConversationController;
        expect(controller.groupConversations.single.id, _local);
        expect(controller.failureConversationId, _local);
        expect(controller.failureStage, 'preload');
        native.failure = null;
        await controller.selectConversation(_local);
        expect(controller.selectedConversation?.id, _local);
        expect(controller.failureCode, isEmpty);
        expect(native.lists, 1);
      },
    );
  }

  test('a missing probe is not evidence that no agent is installed', () async {
    agents.scanTargetsResult = [];
    agents.omitFirst = true;
    await client.scanTargets(showProgress: false, surfaceErrors: true);
    expect(client.targetController.lastErrorCode, 'target_scan_failed');
    agents.omitFirst = false;
    await client.scanTargets(forceRescanKnown: true);
    expect(client.targetController.lastErrorCode, isEmpty);
  });

  test('discovery survives a failed Local prefetch', () async {
    native.failure = 'conversation.events.page';
    await client.initializeWithOptions(runBackgroundSteps: false);
    expect(client.clientConversationController.failureConversationId, _local);
    expect(client.scannedTargets.map((item) => item.target), contains('codex'));
    expect(client.targetController.lastErrorCode, isEmpty);
    expect(native.lists, 1);
  });

  test('invalid list is not a successful empty result', () async {
    native.list = {'unexpected': <Object>[]};
    await expectLater(client.hydrateConversationPanel(), throwsStateError);
    expect(client.clientConversationController.failureCode, 'invalid_response');
    native.list = [];
    await client.hydrateConversationPanel();
    expect(client.clientConversationController.groupConversations, isEmpty);
    expect(client.clientConversationController.failureCode, isEmpty);
  });

  test('quiet discovery signals progress until empty results settle', () async {
    agents.scanTargetsResult = [];
    final scan = client.scanTargets(showProgress: false, surfaceErrors: true);
    expect(client.isScanningTargets, isTrue);
    await scan;
    expect(client.isScanningTargets, isFalse);
    expect(client.targetController.lastErrorCode, isEmpty);
  });
}

final class _Discovery extends FakeAgentService {
  bool omitFirst = false;
  int batches = 0;
  Completer<void>? scanGate;
  final scanStarted = Completer<void>();

  @override
  Future<TargetScanBatch> scanTargetsBatch(
    List<String> targetIds, {
    bool enableAgentCliModelLookup = false,
  }) async {
    batches++;
    if (!scanStarted.isCompleted) scanStarted.complete();
    await scanGate?.future;
    final batch = await super.scanTargetsBatch(
      targetIds,
      enableAgentCliModelLookup: enableAgentCliModelLookup,
    );
    return omitFirst ? TargetScanBatch(batch.slots.skip(1).toList()) : batch;
  }
}

final class _ConversationPort implements ClientConversationNativePort {
  static const local = {'id': _local, 'isGroup': true};
  static const saved = {'id': 'saved', 'isGroup': true};
  final savedStarted = Completer<void>();
  Completer<void>? savedGate;
  int savedReads = 0;
  int localReads = 0;
  Object list = [local];
  int lists = 0;
  String? failure;
  Completer<void>? gate;
  final started = Completer<void>();

  @override
  Future<Map<String, dynamic>> executeClientConversation(
    ClientConversationCommand command,
  ) async {
    if (command.action == 'conversation.list') {
      lists++;
      if (!started.isCompleted) started.complete();
      await gate?.future;
    }
    if (command.action == 'conversation.get') {
      if (command.payload['conversationId'] == 'saved') {
        savedReads++;
        if (!savedStarted.isCompleted) savedStarted.complete();
        if (savedGate != null) {
          await savedGate!.future;
          throw const NativeConversationException('transport_failed');
        }
        return {'ok': true, 'result': saved};
      }
      localReads++;
    }
    if (command.action == failure) {
      throw const NativeConversationException('transport_failed');
    }
    return {
      'ok': true,
      'result': switch (command.action) {
        'conversation.list' => list,
        'conversation.get' => local,
        'conversation.events.page' => {'events': <Object>[]},
        _ => <Object>[],
      },
    };
  }
}
