import 'package:licoup/src/contracts/agent_command_runner.dart';

/// One pending prior-generation data source reported by `licoup migrate status`.
final class PendingMigrationItem {
  const PendingMigrationItem({
    required this.domain,
    required this.fromGeneration,
    this.itemCount = 0,
    this.sourceId = '',
  });

  factory PendingMigrationItem.fromJson(Map<String, dynamic> json) {
    final rawCount =
        json['itemCount'] ??
        json['estimatedRecords'] ??
        json['recordCount'] ??
        json['conversationCount'];
    return PendingMigrationItem(
      domain: '${json['domain'] ?? 'conversation'}'.trim(),
      fromGeneration:
          '${json['fromGeneration'] ?? json['from'] ?? json['generation'] ?? ''}'
              .trim(),
      itemCount: rawCount is int && rawCount >= 0 ? rawCount : 0,
      sourceId: '${json['sourceId'] ?? ''}'.trim(),
    );
  }

  final String domain;
  final String fromGeneration;
  final int itemCount;
  final String sourceId;
}

/// Snapshot of `licoup migrate status`.
final class MigrationStatus {
  const MigrationStatus({
    required this.pendingMigrations,
    this.activePatchVersion = '',
    this.hotPatchInstalled = false,
  });

  factory MigrationStatus.fromJson(Map<String, dynamic> json) {
    final rawPending = json['pendingMigrations'];
    final pending = <PendingMigrationItem>[
      if (rawPending is List)
        for (final entry in rawPending.whereType<Map<dynamic, dynamic>>())
          PendingMigrationItem.fromJson(Map<String, dynamic>.from(entry)),
    ];
    return MigrationStatus(
      pendingMigrations: List<PendingMigrationItem>.unmodifiable(pending),
      activePatchVersion: '${json['activePatchVersion'] ?? ''}'.trim(),
      hotPatchInstalled: json['hotPatchInstalled'] == true,
    );
  }

  static const empty = MigrationStatus(pendingMigrations: []);

  final List<PendingMigrationItem> pendingMigrations;
  final String activePatchVersion;
  final bool hotPatchInstalled;

  bool get hasPending => pendingMigrations.isNotEmpty;

  int get totalItemCount {
    var sum = 0;
    for (final item in pendingMigrations) {
      sum += item.itemCount;
    }
    return sum;
  }
}

/// Result of `licoup migrate run`.
final class MigrationRunResult {
  const MigrationRunResult({
    required this.ok,
    required this.patchVersion,
    required this.migratedDomains,
    required this.raw,
  });

  factory MigrationRunResult.fromJson(Map<String, dynamic> json) {
    final rawDomains = json['migratedDomains'];
    return MigrationRunResult(
      ok: json['ok'] != false,
      patchVersion: '${json['patchVersion'] ?? ''}'.trim(),
      migratedDomains: rawDomains is List
          ? List<String>.unmodifiable(rawDomains.map((e) => '$e'))
          : const [],
      raw: json,
    );
  }

  final bool ok;
  final String patchVersion;
  final List<String> migratedDomains;
  final Map<String, dynamic> raw;
}

/// Wraps the isolated `licoup migrate` domain commands.
final class MigrationService {
  const MigrationService({required AgentCommandRunner runner})
    : _runner = runner;

  final AgentCommandRunner _runner;

  Future<MigrationStatus> status() async {
    final output = await _runner.runCli(const ['migrate', 'status']);
    return MigrationStatus.fromJson(output);
  }

  Future<Map<String, dynamic>> checkPatch({String? manifest}) =>
      _runner.runCli([
        'migrate',
        'patch',
        'check',
        if (manifest != null && manifest.trim().isNotEmpty) ...[
          '--manifest',
          manifest.trim(),
        ],
      ]);

  Future<Map<String, dynamic>> updatePatch({
    required String bundlePath,
    String? trustKeysPath,
  }) => _runner.runCli([
    'migrate',
    'patch',
    'update',
    '--bundle',
    bundlePath.trim(),
    if (trustKeysPath != null && trustKeysPath.trim().isNotEmpty) ...[
      '--trust-keys',
      trustKeysPath.trim(),
    ],
  ]);

  Future<MigrationRunResult> run({
    String? domain,
    String? fromGeneration,
    bool dryRun = false,
  }) async {
    final output = await _runner.runCli([
      'migrate',
      'run',
      if (domain != null && domain.trim().isNotEmpty) ...[
        '--domain',
        domain.trim(),
      ],
      if (fromGeneration != null && fromGeneration.trim().isNotEmpty) ...[
        '--from',
        fromGeneration.trim(),
      ],
      if (dryRun) '--dry-run',
    ]);
    return MigrationRunResult.fromJson(output);
  }

  Future<Map<String, dynamic>> dismiss({
    required String domain,
    required String fromGeneration,
  }) => _runner.runCli([
    'migrate',
    'dismiss',
    '--domain',
    domain.trim(),
    '--from',
    fromGeneration.trim(),
  ]);
}
