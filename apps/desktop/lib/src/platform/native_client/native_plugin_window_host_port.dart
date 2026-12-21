import 'dart:async';
import 'dart:convert';

import 'package:licoup/src/contracts/plugin_page_resource_models.dart';
import 'package:licoup/src/contracts/plugin_window_host_models.dart';
import 'package:licoup/src/contracts/plugin_window_host_port.dart';
import 'package:licoup/src/platform/native_client/agent_service.dart';
import 'package:licoup/src/platform/native_client/native_cli_ports.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

/// Production [PluginWindowHostPort] backed by `licoup extension-host`.
final class NativePluginWindowHostPort implements PluginWindowHostPort {
  NativePluginWindowHostPort({
    required NativeCommandExecutor executor,
    required Future<String> Function() dataRoot,
    bool skipInitialRefresh = false,
  }) : _executor = executor,
       _dataRoot = dataRoot,
       _skipInitialRefresh = skipInitialRefresh;

  factory NativePluginWindowHostPort.fromAgentService({
    required AgentService agentService,
    required PortableDataRoot portableData,
    bool skipInitialRefresh = false,
  }) => NativePluginWindowHostPort(
    executor: _AgentServiceCommandExecutor(agentService),
    dataRoot: () async => (await portableData.dataDirectory()).path,
    skipInitialRefresh: skipInitialRefresh,
  );

  final NativeCommandExecutor _executor;
  final Future<String> Function() _dataRoot;
  final bool _skipInitialRefresh;
  final StreamController<List<PluginWindowManifest>> _catalogController =
      StreamController<List<PluginWindowManifest>>.broadcast();
  List<PluginWindowManifest> _latestCatalog = const [];
  bool _catalogLoaded = false;
  bool _refreshInFlight = false;
  bool _disposed = false;

  static const List<Duration> _transportRetryDelays = <Duration>[
    Duration(milliseconds: 500),
    Duration(milliseconds: 1500),
    Duration(milliseconds: 3000),
  ];

  @override
  Stream<List<PluginWindowManifest>> watchCatalog() {
    if (!_catalogLoaded && !_refreshInFlight && !_skipInitialRefresh) {
      unawaited(_refreshCatalog());
    }
    return Stream<List<PluginWindowManifest>>.multi((controller) {
      if (_latestCatalog.isNotEmpty || _catalogLoaded || _refreshInFlight) {
        // Emit asynchronously so Frame 1 never blocks on subprocesses.
        scheduleMicrotask(() {
          if (!controller.isClosed && !_disposed) {
            controller.add(_latestCatalog);
          }
        });
      }
      final sub = _catalogController.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      controller.onCancel = sub.cancel;
    });
  }

  @override
  PluginWindowSession open(String pluginId) => _NativePluginWindowSession(
    pluginId: pluginId,
    executor: _executor,
    dataRoot: _dataRoot,
    onBadgeCount: (count) => _updateBadgeCount(pluginId, count),
  );

  Future<void> _refreshCatalog() async {
    if (_refreshInFlight || _disposed) return;
    _refreshInFlight = true;
    try {
      for (var attempt = 0; ; attempt++) {
        if (_disposed) return;
        try {
          final root = await _dataRoot();
          final response = await _executor.execute([
            'extensions',
            'ui',
            'catalog',
            root,
          ]);
          final catalog = _parseCatalog(response);
          if (_disposed) return;
          _catalogLoaded = true;
          _latestCatalog = List<PluginWindowManifest>.unmodifiable(catalog);
          _catalogController.add(_latestCatalog);
          return;
        } on LicoClientRpcException {
          if (_disposed) return;
          if (attempt < _transportRetryDelays.length) {
            await Future<void>.delayed(_transportRetryDelays[attempt]);
            continue;
          }
          _latestCatalog = const <PluginWindowManifest>[];
          _catalogController.add(_latestCatalog);
          return;
        } on Object {
          // Degrade cleanly to an empty catalog when the CLI binary is absent
          // or the extension host has no installed UI plugins.
          if (_disposed) return;
          _catalogLoaded = true;
          _latestCatalog = const <PluginWindowManifest>[];
          _catalogController.add(_latestCatalog);
          return;
        }
      }
    } finally {
      _refreshInFlight = false;
    }
  }

  void _updateBadgeCount(String pluginId, int badgeCount) {
    if (_disposed || badgeCount < 0) return;
    var changed = false;
    final updated = <PluginWindowManifest>[
      for (final item in _latestCatalog)
        if (item.id == pluginId && item.badgeCount != badgeCount)
          (() {
            changed = true;
            return PluginWindowManifest(
              id: item.id,
              name: item.name,
              publisher: item.publisher,
              iconPath: item.iconPath,
              entry: item.entry,
              permissions: item.permissions,
              badgeCount: badgeCount,
            );
          })()
        else
          item,
    ];
    if (changed) {
      _latestCatalog = List<PluginWindowManifest>.unmodifiable(updated);
      _catalogController.add(_latestCatalog);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _catalogController.close();
  }
}

final class _NativePluginWindowSession implements PluginWindowSession {
  _NativePluginWindowSession({
    required this.pluginId,
    required NativeCommandExecutor executor,
    required Future<String> Function() dataRoot,
    required void Function(int badgeCount) onBadgeCount,
  }) : _executor = executor,
       _dataRoot = dataRoot,
       _onBadgeCount = onBadgeCount {
    unawaited(reload());
  }

  @override
  final String pluginId;
  final NativeCommandExecutor _executor;
  final Future<String> Function() _dataRoot;
  final void Function(int badgeCount) _onBadgeCount;

  final StreamController<PluginWindowState> _states =
      StreamController<PluginWindowState>.broadcast();
  final StreamController<PluginBridgeRequest> _requests =
      StreamController<PluginBridgeRequest>.broadcast();

  PluginWindowState _latestState = PluginWindowLoading();
  String? _pendingCapability;
  bool _closed = false;

  @override
  Stream<PluginWindowState> get states => Stream<PluginWindowState>.multi((c) {
    scheduleMicrotask(() {
      if (!c.isClosed && !_closed) {
        c.add(_latestState);
      }
    });
    final sub = _states.stream.listen(c.add, onError: c.addError);
    c.onCancel = sub.cancel;
  });

  @override
  Stream<PluginBridgeRequest> get requests => _requests.stream;

  @override
  Future<void> respond(String requestId, PluginBridgeResponse response) =>
      Future<void>.value();

  @override
  Future<void> reload() =>
      _runAndApply((root) => ['extensions', 'ui', 'open', root, pluginId]);

  @override
  Future<void> dispatchAction(
    String actionId, {
    String? targetId,
    Map<String, Object?> values = const {},
  }) => _runAndApply(
    (root) => [
      'extensions',
      'ui',
      'action',
      root,
      pluginId,
      '--action',
      actionId,
      if (targetId != null && targetId.isNotEmpty) ...['--target-id', targetId],
      if (values.isNotEmpty) ...['--payload', jsonEncode(values)],
    ],
  );

  @override
  Future<void> decidePermission(PluginPermissionDecision decision) async {
    final capability = _pendingCapability;
    if (capability == null || capability.isEmpty) {
      return;
    }
    final wireDecision = switch (decision) {
      PluginPermissionDecision.allowOnce => 'allow-once',
      PluginPermissionDecision.allowAlways => 'allow-always',
      PluginPermissionDecision.deny => 'deny',
    };
    if (_closed) return;
    try {
      final root = await _dataRoot();
      final response = await _executor.execute([
        'extensions',
        'ui',
        'permission-decide',
        root,
        pluginId,
        '--capability',
        capability,
        '--decision',
        wireDecision,
      ]);
      if (_closed) return;
      final payload = _unwrapData(response);
      if (payload['isError'] == true) {
        _emit(_mapResponse(response));
        return;
      }
      _pendingCapability = null;
      await reload();
    } on LicoClientRpcException catch (error) {
      if (_closed) return;
      _emit(PluginWindowError(error.code));
    } on Object {
      if (_closed) return;
      _emit(PluginWindowError(pluginWindowFailed));
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _states.close();
    await _requests.close();
  }

  Future<void> _runAndApply(
    List<String> Function(String root) buildArgs,
  ) async {
    if (_closed) return;
    try {
      final root = await _dataRoot();
      final response = await _executor.execute(buildArgs(root));
      if (_closed) return;
      _emit(_mapResponse(response));
    } on LicoClientRpcException catch (error) {
      if (_closed) return;
      _emit(PluginWindowError(error.code));
    } on Object {
      if (_closed) return;
      _emit(PluginWindowError(pluginWindowFailed));
    }
  }

  PluginWindowState _mapResponse(Map<String, dynamic> raw) {
    final payload = _unwrapData(raw);
    final status = payload['status'] ?? payload['state'];
    if (status == 'permission_request') {
      final capability =
          (payload['permissionCapability'] ?? payload['capability'])
              ?.toString() ??
          '';
      final detail =
          (payload['permissionDetail'] ?? payload['detail'])?.toString() ?? '';
      _pendingCapability = capability;
      try {
        return PluginWindowPermissionRequest(
          capability: capability,
          detail: detail,
        );
      } on FormatException {
        return PluginWindowError(pluginWindowFailed);
      }
    }
    if (status == 'offline') {
      _pendingCapability = null;
      return const PluginWindowOffline();
    }
    if (status == 'unsupported') {
      _pendingCapability = null;
      return const PluginWindowUnsupported();
    }
    if (status == 'error' || payload['isError'] == true) {
      _pendingCapability = null;
      final errorCode =
          (payload['errorCode'] ?? payload['reasonCode'] ?? payload['code'])
              ?.toString() ??
          pluginWindowFailed;
      return PluginWindowError(errorCode);
    }
    final pageMap =
        _asMap(payload['page']) ??
        (payload['schema'] == pluginPageResourceSchema ? payload : null);
    if (status == 'ready' || pageMap != null) {
      _pendingCapability = null;
      if (pageMap == null) {
        return PluginWindowError(pluginPageInvalidPayload);
      }
      try {
        final parsed = PluginPageResource.fromJson(pageMap);
        _onBadgeCount(parsed.badgeCount);
        return PluginWindowReady(
          PluginWindowContentView(
            viewType: pluginPageResourceSchema,
            parameters: {'pageJson': jsonEncode(pageMap)},
          ),
        );
      } on FormatException catch (error) {
        return PluginWindowError(error.message);
      }
    }
    return PluginWindowError(pluginWindowFailed);
  }

  void _emit(PluginWindowState state) {
    _latestState = state;
    if (!_closed) _states.add(state);
  }
}

List<PluginWindowManifest> _parseCatalog(Map<String, dynamic> raw) {
  final payload = _unwrapData(raw);
  final rawList =
      payload['plugins'] ??
      payload['catalog'] ??
      payload['items'] ??
      const <Object?>[];
  if (rawList is! List) return const [];
  final manifests = <PluginWindowManifest>[];
  for (final entry in rawList) {
    final map = _asMap(entry);
    if (map == null) continue;
    try {
      final publisherWire = map['publisher']?.toString() ?? 'thirdParty';
      final publisher = publisherWire == PluginPublisher.official.wire
          ? PluginPublisher.official
          : PluginPublisher.thirdParty;
      final permsMap = _asMap(map['permissions']) ?? const <String, dynamic>{};
      final clipboardWire = permsMap['clipboard']?.toString() ?? 'none';
      final clipboard = PluginClipboardAccess.values.firstWhere(
        (c) => c.wire == clipboardWire,
        orElse: () => PluginClipboardAccess.none,
      );
      final network = _stringList(permsMap['network']);
      final capabilities = _stringList(permsMap['capabilities']);
      final rawEntry = map['entry'];
      final PluginWindowEntry windowEntry;
      if (rawEntry is Map && rawEntry['origin'] is String) {
        windowEntry = PluginWindowOriginEntry(rawEntry['origin'] as String);
      } else if (rawEntry is Map && rawEntry['path'] is String) {
        windowEntry = PluginWindowBundleEntry(rawEntry['path'] as String);
      } else if (rawEntry is String && rawEntry.startsWith('https://')) {
        windowEntry = PluginWindowOriginEntry(rawEntry);
      } else if (rawEntry is String && rawEntry.isNotEmpty) {
        windowEntry = PluginWindowBundleEntry(rawEntry);
      } else {
        windowEntry = PluginWindowBundleEntry('ui/page.json');
      }
      final badgeRaw = map['badgeCount'];
      final badgeCount = badgeRaw is int && badgeRaw >= 0 ? badgeRaw : 0;
      manifests.add(
        PluginWindowManifest(
          id: map['id']?.toString() ?? '',
          name: (map['name'] ?? map['displayName'])?.toString() ?? '',
          publisher: publisher,
          iconPath: map['iconPath']?.toString() ?? '',
          entry: windowEntry,
          permissions: PluginWindowPermissions(
            network: network,
            clipboard: clipboard,
            capabilities: capabilities,
          ),
          badgeCount: badgeCount,
        ),
      );
    } on FormatException {
      // Skip malformed catalog entries without failing the entire catalog.
    }
  }
  return manifests;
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

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is String && item.isNotEmpty) item,
  ];
}

final class _AgentServiceCommandExecutor implements NativeCommandExecutor {
  const _AgentServiceCommandExecutor(this._service);

  final AgentService _service;

  @override
  Future<Map<String, dynamic>> execute(List<String> arguments) =>
      _service.runCli(arguments);
}
