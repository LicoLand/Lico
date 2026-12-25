import 'dart:convert';
import 'dart:io';

import '../../support/native_launch.dart';

import 'package:licoup/src/backend/features/agents/services/agent_conversation_service.dart';
import 'package:licoup/src/platform/native_client/agent_service.dart';
import 'package:flutter_test/flutter_test.dart';

void registerAgentConversationArchiveScenarios() {
  test('collects native conversation snapshots by topic and agent', () async {
    final captured = <List<String>>[];
    final agentService = AgentService(
      runCliExecutable: (executable, launch, env) async {
        final args = nativeCommand(launch);
        captured.add(List<String>.from(args));
        return ProcessResult(
          0,
          0,
          jsonEncode({
            'ok': true,
            'status': 'materialized',
            'selectedCount': 1,
          }),
          '',
        );
      },
    );
    const service = AgentConversationService();

    final result = await service.collectSnapshots(
      agentService: agentService,
      agentId: 'codex',
      topic: ' codex spark ',
    );

    expect(result['status'], 'materialized');
    expect(captured.single, [
      'system',
      'snapshots',
      'collect',
      '--topic',
      'codex spark',
      '--agent',
      'codex',
      '--json',
    ]);
  });

  test(
    'previews, binds, creates, and drains native conversation archive jobs',
    () async {
      final captured = <List<String>>[];
      final agentService = AgentService(
        runCliExecutable: (executable, launch, env) async {
          final args = nativeCommand(launch);
          captured.add(List<String>.from(args));
          return ProcessResult(
            0,
            0,
            jsonEncode({
              'ok': true,
              'jobId': 'archive-job-1',
              'status': args.contains('drain') ? 'drained' : 'queued',
            }),
            '',
          );
        },
      );
      const service = AgentConversationService();

      final preview = await service.previewArchiveJob(
        agentService: agentService,
        selectionMode: 'exact-keyword',
        query: ' ExampleProject ',
        sourceAgentId: 'codex',
        path: ' test-data/example-project ',
      );
      final created = await service.createArchiveJob(
        agentService: agentService,
        selectionMode: 'exact-keyword',
        query: ' ExampleProject ',
        sourceAgentId: 'codex',
        path: ' test-data/example-project ',
        planBinding: 'sha256:fixture-plan',
      );
      await service.archiveJobStatus(
        agentService: agentService,
        jobId: 'archive-job-1',
      );
      await service.archiveJobEvents(
        agentService: agentService,
        jobId: 'archive-job-1',
      );
      await service.drainArchiveJobs(
        agentService: agentService,
        jobId: 'archive-job-1',
      );

      expect(preview['jobId'], 'archive-job-1');
      expect(created['jobId'], 'archive-job-1');
      expect(captured[0], [
        'system',
        'snapshots',
        'archive',
        'jobs',
        'preview',
        '--selection-mode',
        'exact-keyword',
        '--query',
        'ExampleProject',
        '--agent',
        'codex',
        '--path',
        'test-data/example-project',
        '--json',
      ]);
      expect(captured[1], [
        'system',
        'snapshots',
        'archive',
        'jobs',
        'create',
        '--selection-mode',
        'exact-keyword',
        '--query',
        'ExampleProject',
        '--agent',
        'codex',
        '--path',
        'test-data/example-project',
        '--plan-binding',
        'sha256:fixture-plan',
        '--max-attempts',
        '2',
        '--json',
      ]);
      expect(captured[2], [
        'system',
        'snapshots',
        'archive',
        'jobs',
        'status',
        '--job-id',
        'archive-job-1',
        '--json',
      ]);
      expect(captured[3], [
        'system',
        'snapshots',
        'archive',
        'jobs',
        'events',
        '--job-id',
        'archive-job-1',
        '--json',
      ]);
      expect(captured[4], [
        'system',
        'snapshots',
        'archive',
        'jobs',
        'drain',
        '--job-id',
        'archive-job-1',
        '--json',
      ]);
    },
  );

  test('manages snapshot root collections and bridge commands', () async {
    final captured = <List<String>>[];
    final agentService = AgentService(
      runCliExecutable: (executable, launch, env) async {
        final args = nativeCommand(launch);
        captured.add(List<String>.from(args));
        if (args.length >= 3 && args[2] == 'collections') {
          return ProcessResult(
            0,
            0,
            jsonEncode({
              'ok': true,
              'collections': [
                {'topicKey': 'codex-spark'},
              ],
            }),
            '',
          );
        }
        if (args.length >= 3 && args[2] == 'profiles') {
          return ProcessResult(
            0,
            0,
            jsonEncode({
              'ok': true,
              'profiles': [
                {'profileId': 'licoup'},
              ],
            }),
            '',
          );
        }
        return ProcessResult(
          0,
          0,
          jsonEncode({'ok': true, 'snapshotRoot': 'test-data/archive'}),
          '',
        );
      },
    );
    const service = AgentConversationService();

    await service.getSnapshotRoot(agentService: agentService);
    await service.setSnapshotRoot(
      agentService: agentService,
      path: 'test-data/archive',
    );
    final collections = await service.listSnapshotCollections(
      agentService: agentService,
    );
    final profiles = await service.listArchiveProfiles(
      agentService: agentService,
    );
    await service.runArchiveProfile(
      agentService: agentService,
      profileId: 'licoup',
      trigger: 'agent',
    );
    await service.verifyArchiveProfile(
      agentService: agentService,
      profileId: 'licoup',
    );
    await service.reportArchiveProfile(
      agentService: agentService,
      profileId: 'licoup',
    );

    expect(collections.single['topicKey'], 'codex-spark');
    expect(profiles.single['profileId'], 'licoup');
    expect(captured[0], ['system', 'snapshots', 'root', 'get', '--json']);
    expect(captured[1], [
      'system',
      'snapshots',
      'root',
      'set',
      '--path',
      'test-data/archive',
      '--json',
    ]);
    expect(captured[2], [
      'system',
      'snapshots',
      'collections',
      'list',
      '--json',
    ]);
    expect(captured[3], ['system', 'snapshots', 'profiles', 'list', '--json']);
    expect(captured[4], [
      'system',
      'snapshots',
      'archive',
      'run',
      '--profile',
      'licoup',
      '--trigger',
      'agent',
      '--json',
    ]);
    expect(captured[5], [
      'system',
      'snapshots',
      'archive',
      'verify',
      '--profile',
      'licoup',
      '--json',
    ]);
    expect(captured[6], [
      'system',
      'snapshots',
      'archive',
      'report',
      '--profile',
      'licoup',
      '--json',
    ]);
  });
}

void main() => registerAgentConversationArchiveScenarios();
