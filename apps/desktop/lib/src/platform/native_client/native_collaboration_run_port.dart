import 'dart:async';
import 'dart:convert';

import 'package:licoup/src/contracts/collaboration_run_models.dart';
import 'package:licoup/src/contracts/collaboration_run_port.dart';
import 'package:licoup/src/platform/native_client/agent_service.dart';
import 'package:licoup/src/platform/native_client/native_cli_ports.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

/// Production [CollaborationRunPort] backed by `licoup extension-host`.
final class NativeCollaborationRunPort implements CollaborationRunPort {
  const NativeCollaborationRunPort({
    required NativeCommandExecutor executor,
    required Future<String> Function() dataRoot,
  }) : _executor = executor,
       _dataRoot = dataRoot;

  factory NativeCollaborationRunPort.fromAgentService({
    required AgentService agentService,
    required PortableDataRoot portableData,
  }) => NativeCollaborationRunPort(
    executor: _AgentServiceCommandExecutor(agentService),
    dataRoot: () async => (await portableData.dataDirectory()).path,
  );

  final NativeCommandExecutor _executor;
  final Future<String> Function() _dataRoot;

  @override
  Stream<CollaborationRunSnapshot?> watchConversation(String conversationId) =>
      Stream<CollaborationRunSnapshot?>.fromFuture(
        _fetchConversationSnapshot(conversationId),
      );

  Future<CollaborationRunSnapshot?> _fetchConversationSnapshot(
    String conversationId,
  ) async {
    try {
      final root = await _dataRoot();
      final raw = await _executor.execute([
        'extensions',
        'host',
        'collaboration-runs',
        root,
        '--conversation-id',
        conversationId,
      ]);
      final payload = _unwrapData(raw);
      final snapshotMap =
          _asMap(payload['snapshot']) ??
          _asMap(payload['run']) ??
          (payload.containsKey('runId') ? payload : null);
      if (snapshotMap != null) {
        return CollaborationRunSnapshot.fromJson(snapshotMap);
      }
      final runs = payload['runs'];
      if (runs is List) {
        if (runs.isEmpty) return null;
        final first = _asMap(runs.first);
        if (first != null) {
          return CollaborationRunSnapshot.fromJson(first);
        }
      }
      return null;
    } on FormatException {
      rethrow;
    } on Object {
      throw StateError(collaborationRunUnavailable);
    }
  }

  @override
  Future<CollaborationGraph> loadRevision(String runId, int number) async {
    try {
      final root = await _dataRoot();
      final raw = await _executor.execute([
        'extensions',
        'host',
        'collaboration-runs',
        root,
        '--run-id',
        runId,
        '--revision',
        '$number',
      ]);
      final payload = _unwrapData(raw);
      final graphMap = _asMap(payload['graph']) ?? payload;
      return CollaborationGraph.fromJson(graphMap);
    } on FormatException {
      rethrow;
    } on Object {
      throw StateError(collaborationRunUnavailable);
    }
  }

  @override
  Future<CollaborationCommandResult> send(
    String runId,
    CollaborationCommand command,
  ) async {
    try {
      final root = await _dataRoot();
      final raw = await _executor.execute([
        'extensions',
        'host',
        'collaboration-runs',
        root,
        '--run-id',
        runId,
        '--command',
        jsonEncode(command.toJson()),
      ]);
      final payload = _unwrapData(raw);
      final commandResultMap = _asMap(payload['commandResult']) ?? payload;
      return CollaborationCommandResult.fromJson(commandResultMap);
    } on LicoClientRpcException catch (error) {
      return CollaborationCommandResultRejected(error.code);
    } on FormatException {
      return const CollaborationCommandResultRejected(
        collaborationRunInvalidPayload,
      );
    } on Object {
      return const CollaborationCommandResultRejected(
        collaborationRunUnavailable,
      );
    }
  }
}

Map<String, dynamic> _unwrapData(Map<String, dynamic> raw) {
  final data = _asMap(raw['data']);
  return data ?? raw;
}

Map<String, dynamic>? _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, val) => MapEntry(key.toString(), val));
  }
  return null;
}

final class _AgentServiceCommandExecutor implements NativeCommandExecutor {
  const _AgentServiceCommandExecutor(this._service);

  final AgentService _service;

  @override
  Future<Map<String, dynamic>> execute(List<String> arguments) =>
      _service.runCli(arguments);
}
