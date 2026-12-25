import 'dart:collection';

/// Canonical wire schema for Lico's Unified Plugin Marketplace catalog index.
const marketplaceCatalogSchema = 'lico.marketplace-catalog.v1';

/// Response schema versions emitted by `lico extensions market|rollback|uninstall`.
const marketplaceSourceAddSchema = 'lico.marketplace.source-add.v1';
const marketplaceSourceListSchema = 'lico.marketplace.source-list.v1';
const marketplaceRefreshSchema = 'lico.marketplace.refresh.v1';
const marketplaceListSchema = 'lico.marketplace.list.v1';
const marketplaceSearchSchema = 'lico.marketplace.search.v1';
const marketplaceInfoSchema = 'lico.marketplace.info.v1';
const marketplaceInstallSchema = 'lico.marketplace.install.v1';
const marketplaceUpdateSchema = 'lico.marketplace.update.v1';
const marketplaceRollbackSchema = 'lico.marketplace.rollback.v1';
const marketplaceUninstallSchema = 'lico.marketplace.uninstall.v1';
const marketplaceErrorSchema = 'lico.marketplace.error.v1';

/// Sandbox execution policy required for all Marketplace-distributed plugins.
const marketplaceRequiredSandboxMode = 'restricted';

/// Configured Marketplace catalog source returned by `source add` / `source list`.
final class MarketplaceSource {
  const MarketplaceSource({
    required this.id,
    required this.url,
    required this.requireSignature,
  });

  factory MarketplaceSource.fromJson(Map<Object?, Object?> json) {
    final id = json['id'] ?? json['sourceId'];
    final url = json['url'];
    if (id is! String ||
        id.trim().isEmpty ||
        url is! String ||
        url.trim().isEmpty) {
      throw const FormatException('marketplace_source_invalid');
    }
    return MarketplaceSource(
      id: id.trim(),
      url: url.trim(),
      requireSignature: json['requireSignature'] == true,
    );
  }

  final String id;
  final String url;
  final bool requireSignature;
}

/// Platform-targeted, SHA-256-pinned `.licopkg` artifact descriptor.
final class MarketplaceArtifact {
  const MarketplaceArtifact({
    required this.platform,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
  });

  factory MarketplaceArtifact.fromJson(Map<Object?, Object?> json) {
    final platform = _requiredString(
      json,
      'platform',
      'marketplace_artifact_invalid',
    );
    final url = _requiredString(json, 'url', 'marketplace_artifact_invalid');
    final sha256 = _requiredString(
      json,
      'sha256',
      'marketplace_artifact_invalid',
    );
    final sizeBytes = json['sizeBytes'];
    if (sizeBytes is! int || sizeBytes <= 0) {
      throw const FormatException('marketplace_artifact_invalid');
    }
    return MarketplaceArtifact(
      platform: platform,
      url: url,
      sha256: sha256,
      sizeBytes: sizeBytes,
    );
  }

  final String platform;
  final String url;
  final String sha256;
  final int sizeBytes;
}

/// One versioned, digest-pinned plugin release inside a catalog listing.
final class MarketplaceRelease {
  MarketplaceRelease({
    required this.version,
    required this.publishedAtUnixMs,
    this.changelog = '',
    required this.minContractVersion,
    required this.maxContractVersion,
    this.contractRange,
    List<String> requestedCapabilities = const [],
    List<Map<String, Object?>> permissions = const [],
    this.sandboxMode = marketplaceRequiredSandboxMode,
    required List<MarketplaceArtifact> artifacts,
  }) : requestedCapabilities = List.unmodifiable(requestedCapabilities),
       permissions = List.unmodifiable(permissions),
       artifacts = List.unmodifiable(artifacts);

  factory MarketplaceRelease.fromJson(Map<Object?, Object?> json) {
    final sandboxMode = _optionalString(json, 'sandboxMode').isEmpty
        ? marketplaceRequiredSandboxMode
        : _optionalString(json, 'sandboxMode');
    if (sandboxMode != marketplaceRequiredSandboxMode) {
      throw const FormatException('marketplace_sandbox_mode_rejected');
    }
    final published = json['publishedAtUnixMs'];
    final rawArtifacts = json['artifacts'];
    if (published is! int || rawArtifacts is! List || rawArtifacts.isEmpty) {
      throw const FormatException('marketplace_release_invalid');
    }
    final rawPermissions = json['permissions'];
    final permissions = <Map<String, Object?>>[
      if (rawPermissions is List)
        for (final item in rawPermissions)
          if (item is Map)
            Map<String, Object?>.unmodifiable(Map<String, Object?>.from(item)),
    ];
    final contractRange = _optionalString(json, 'contractRange');
    return MarketplaceRelease(
      version: _requiredString(json, 'version', 'marketplace_release_invalid'),
      publishedAtUnixMs: published,
      changelog: _optionalString(json, 'changelog'),
      minContractVersion: _requiredString(
        json,
        'minContractVersion',
        'marketplace_release_invalid',
      ),
      maxContractVersion: _requiredString(
        json,
        'maxContractVersion',
        'marketplace_release_invalid',
      ),
      contractRange: contractRange.isEmpty ? null : contractRange,
      requestedCapabilities: _stringList(
        json,
        'requestedCapabilities',
        'marketplace_release_invalid',
      ),
      permissions: permissions,
      sandboxMode: sandboxMode,
      artifacts: [
        for (final raw in rawArtifacts)
          if (raw is Map)
            MarketplaceArtifact.fromJson(raw)
          else
            throw const FormatException('marketplace_artifact_invalid'),
      ],
    );
  }

  final String version;
  final int publishedAtUnixMs;
  final String changelog;
  final String minContractVersion;
  final String maxContractVersion;
  final String? contractRange;
  final List<String> requestedCapabilities;
  final List<Map<String, Object?>> permissions;
  final String sandboxMode;
  final List<MarketplaceArtifact> artifacts;
}

/// One plugin listing inside a Marketplace catalog (`MarketplacePluginEntry`).
final class MarketplacePluginEntry {
  MarketplacePluginEntry({
    required this.catalogId,
    required this.id,
    required this.displayName,
    required this.publisher,
    this.description = '',
    this.homepage,
    List<String> tags = const [],
    required List<MarketplaceRelease> releases,
  }) : tags = List.unmodifiable(tags),
       releases = List.unmodifiable(releases);

  factory MarketplacePluginEntry.fromJson(
    Map<Object?, Object?> json, {
    String catalogId = '',
  }) {
    final rawReleases = json['releases'];
    if (rawReleases is! List || rawReleases.isEmpty) {
      throw const FormatException('marketplace_plugin_invalid');
    }
    final homepage = _optionalString(json, 'homepage');
    return MarketplacePluginEntry(
      catalogId: catalogId,
      id: _requiredString(json, 'id', 'marketplace_plugin_invalid'),
      displayName: _requiredString(
        json,
        'displayName',
        'marketplace_plugin_invalid',
      ),
      publisher: _requiredString(
        json,
        'publisher',
        'marketplace_plugin_invalid',
      ),
      description: _optionalString(json, 'description'),
      homepage: homepage.isEmpty ? null : homepage,
      tags: _stringList(json, 'tags', 'marketplace_plugin_invalid'),
      releases: [
        for (final raw in rawReleases)
          if (raw is Map)
            MarketplaceRelease.fromJson(raw)
          else
            throw const FormatException('marketplace_release_invalid'),
      ],
    );
  }

  final String catalogId;
  final String id;
  final String displayName;
  final String publisher;
  final String description;
  final String? homepage;
  final List<String> tags;
  final List<MarketplaceRelease> releases;

  MarketplaceRelease get latestRelease => releases.last;
}

/// Parsed response from `extensions market list` or `extensions market search`.
final class MarketplaceCatalog {
  MarketplaceCatalog({
    required this.schemaVersion,
    required List<MarketplacePluginEntry> plugins,
    this.query,
  }) : plugins = UnmodifiableListView(plugins);

  static final empty = MarketplaceCatalog(
    schemaVersion: marketplaceListSchema,
    plugins: const [],
  );

  factory MarketplaceCatalog.fromJson(Map<String, dynamic> json) {
    _throwIfMarketplaceError(json, 'marketplace_catalog_refused');
    final schemaVersion = _optionalString(json, 'schemaVersion');
    if (schemaVersion != marketplaceListSchema &&
        schemaVersion != marketplaceSearchSchema) {
      throw const FormatException('marketplace_catalog_schema_invalid');
    }
    final rawPlugins = json['plugins'];
    if (rawPlugins is! List) {
      throw const FormatException('marketplace_catalog_invalid');
    }
    final plugins = <MarketplacePluginEntry>[];
    for (final raw in rawPlugins) {
      if (raw is! Map) {
        throw const FormatException('marketplace_catalog_invalid');
      }
      final wrapped = raw['plugin'];
      if (wrapped is Map) {
        plugins.add(
          MarketplacePluginEntry.fromJson(
            wrapped,
            catalogId: _optionalString(raw, 'catalogId'),
          ),
        );
      } else {
        plugins.add(MarketplacePluginEntry.fromJson(raw));
      }
    }
    plugins.sort((left, right) => left.id.compareTo(right.id));
    final query = _optionalString(json, 'query');
    return MarketplaceCatalog(
      schemaVersion: schemaVersion,
      plugins: plugins,
      query: query.isEmpty ? null : query,
    );
  }

  final String schemaVersion;
  final List<MarketplacePluginEntry> plugins;
  final String? query;

  MarketplacePluginEntry? byId(String pluginId) {
    for (final entry in plugins) {
      if (entry.id == pluginId) return entry;
    }
    return null;
  }
}

/// Result of `extensions market refresh`.
final class MarketplaceRefreshResult {
  const MarketplaceRefreshResult({
    required this.fetchedAtUnixMs,
    required this.catalogCount,
    required this.pluginCount,
  });

  factory MarketplaceRefreshResult.fromJson(Map<String, dynamic> json) {
    _throwIfMarketplaceError(json, 'marketplace_refresh_refused');
    if (json['schemaVersion'] != marketplaceRefreshSchema) {
      throw const FormatException('marketplace_refresh_schema_invalid');
    }
    final fetched = json['fetchedAtUnixMs'];
    final catalogs = json['catalogCount'];
    final plugins = json['pluginCount'];
    if (fetched is! int || catalogs is! int || plugins is! int) {
      throw const FormatException('marketplace_refresh_invalid');
    }
    return MarketplaceRefreshResult(
      fetchedAtUnixMs: fetched,
      catalogCount: catalogs,
      pluginCount: plugins,
    );
  }

  final int fetchedAtUnixMs;
  final int catalogCount;
  final int pluginCount;
}

/// Persisted state of one Marketplace-managed plugin installation
/// (`InstalledMarketRecord`).
final class InstalledMarketRecord {
  InstalledMarketRecord({
    required this.pluginId,
    required this.catalogId,
    required this.activeVersion,
    required this.activeDigest,
    required this.activeGenerationDir,
    this.previousVersion,
    this.previousDigest,
    this.previousGenerationDir,
    required this.sandboxDataDir,
    required this.sandboxMode,
    List<String> approvedCapabilities = const [],
    required this.installedAtUnixMs,
    required this.updatedAtUnixMs,
  }) : approvedCapabilities = List.unmodifiable(approvedCapabilities);

  factory InstalledMarketRecord.fromJson(Map<Object?, Object?> json) {
    final installed = json['installedAtUnixMs'];
    final updated = json['updatedAtUnixMs'];
    if (installed is! int || updated is! int) {
      throw const FormatException('marketplace_installed_record_invalid');
    }
    String? optionalNullable(String key) {
      final value = _optionalString(json, key);
      return value.isEmpty ? null : value;
    }

    return InstalledMarketRecord(
      pluginId: _requiredString(
        json,
        'pluginId',
        'marketplace_installed_record_invalid',
      ),
      catalogId: _requiredString(
        json,
        'catalogId',
        'marketplace_installed_record_invalid',
      ),
      activeVersion: _requiredString(
        json,
        'activeVersion',
        'marketplace_installed_record_invalid',
      ),
      activeDigest: _requiredString(
        json,
        'activeDigest',
        'marketplace_installed_record_invalid',
      ),
      activeGenerationDir: _requiredString(
        json,
        'activeGenerationDir',
        'marketplace_installed_record_invalid',
      ),
      previousVersion: optionalNullable('previousVersion'),
      previousDigest: optionalNullable('previousDigest'),
      previousGenerationDir: optionalNullable('previousGenerationDir'),
      sandboxDataDir: _requiredString(
        json,
        'sandboxDataDir',
        'marketplace_installed_record_invalid',
      ),
      sandboxMode: _requiredString(
        json,
        'sandboxMode',
        'marketplace_installed_record_invalid',
      ),
      approvedCapabilities: _stringList(
        json,
        'approvedCapabilities',
        'marketplace_installed_record_invalid',
      ),
      installedAtUnixMs: installed,
      updatedAtUnixMs: updated,
    );
  }

  final String pluginId;
  final String catalogId;
  final String activeVersion;
  final String activeDigest;
  final String activeGenerationDir;
  final String? previousVersion;
  final String? previousDigest;
  final String? previousGenerationDir;
  final String sandboxDataDir;
  final String sandboxMode;
  final List<String> approvedCapabilities;
  final int installedAtUnixMs;
  final int updatedAtUnixMs;
}

/// Result of `extensions market info <plugin-id>`.
final class MarketplacePluginInfo {
  const MarketplacePluginInfo({
    required this.pluginId,
    this.catalogId,
    this.plugin,
    this.installed,
  });

  factory MarketplacePluginInfo.fromJson(Map<String, dynamic> json) {
    _throwIfMarketplaceError(json, 'marketplace_info_refused');
    if (json['schemaVersion'] != marketplaceInfoSchema) {
      throw const FormatException('marketplace_info_schema_invalid');
    }
    final catalogId = _optionalString(json, 'catalogId');
    final rawPlugin = json['plugin'];
    final rawInstalled = json['installed'];
    return MarketplacePluginInfo(
      pluginId: _requiredString(json, 'pluginId', 'marketplace_info_invalid'),
      catalogId: catalogId.isEmpty ? null : catalogId,
      plugin: rawPlugin is Map
          ? MarketplacePluginEntry.fromJson(rawPlugin, catalogId: catalogId)
          : null,
      installed: rawInstalled is Map
          ? InstalledMarketRecord.fromJson(rawInstalled)
          : null,
    );
  }

  final String pluginId;
  final String? catalogId;
  final MarketplacePluginEntry? plugin;
  final InstalledMarketRecord? installed;
}

/// Exact wire match for `CapabilityDeltaReport` in `lico-extension-contracts`.
final class CapabilityDeltaReport {
  CapabilityDeltaReport({
    List<String> addedCapabilities = const [],
    List<String> addedHighRiskCapabilities = const [],
    List<String> removedCapabilities = const [],
    required this.requiresConsent,
  }) : addedCapabilities = List.unmodifiable(addedCapabilities),
       addedHighRiskCapabilities = List.unmodifiable(addedHighRiskCapabilities),
       removedCapabilities = List.unmodifiable(removedCapabilities);

  factory CapabilityDeltaReport.fromJson(Map<Object?, Object?> json) {
    final addedHighRisk = _stringList(
      json,
      'addedHighRiskCapabilities',
      'marketplace_capability_delta_invalid',
    );
    return CapabilityDeltaReport(
      addedCapabilities: _stringList(
        json,
        'addedCapabilities',
        'marketplace_capability_delta_invalid',
      ),
      addedHighRiskCapabilities: addedHighRisk,
      removedCapabilities: _stringList(
        json,
        'removedCapabilities',
        'marketplace_capability_delta_invalid',
      ),
      requiresConsent: json['requiresConsent'] is bool
          ? json['requiresConsent']! as bool
          : addedHighRisk.isNotEmpty,
    );
  }

  final List<String> addedCapabilities;
  final List<String> addedHighRiskCapabilities;
  final List<String> removedCapabilities;
  final bool requiresConsent;
}

/// Exact wire match for `MarketInstallOutcome`.
final class MarketInstallOutcome {
  const MarketInstallOutcome({
    required this.pluginId,
    required this.version,
    required this.digest,
    required this.status,
    this.generationDir,
    this.sandboxDataDir,
    required this.capabilityDelta,
  });

  factory MarketInstallOutcome.fromJson(Map<String, dynamic> json) {
    _throwIfMarketplaceError(json, 'marketplace_install_refused');
    if (json['schemaVersion'] != marketplaceInstallSchema) {
      throw const FormatException('marketplace_install_schema_invalid');
    }
    final rawDelta = json['capabilityDelta'];
    if (rawDelta is! Map) {
      throw const FormatException('marketplace_install_invalid');
    }
    final genDir = _optionalString(json, 'generationDir');
    final dataDir = _optionalString(json, 'sandboxDataDir');
    return MarketInstallOutcome(
      pluginId: _requiredString(
        json,
        'pluginId',
        'marketplace_install_invalid',
      ),
      version: _requiredString(json, 'version', 'marketplace_install_invalid'),
      digest: _requiredString(json, 'digest', 'marketplace_install_invalid'),
      status: _requiredString(json, 'status', 'marketplace_install_invalid'),
      generationDir: genDir.isEmpty ? null : genDir,
      sandboxDataDir: dataDir.isEmpty ? null : dataDir,
      capabilityDelta: CapabilityDeltaReport.fromJson(rawDelta),
    );
  }

  final String pluginId;
  final String version;
  final String digest;
  final String status;
  final String? generationDir;
  final String? sandboxDataDir;
  final CapabilityDeltaReport capabilityDelta;

  bool get installed => status == 'installed';
  bool get requiresConsent =>
      status == 'consent_required' || capabilityDelta.requiresConsent;
}

/// Exact wire match for one entry in `MarketUpdateOutcome` (`updates[]`).
final class MarketUpdateOutcome {
  const MarketUpdateOutcome({
    required this.pluginId,
    required this.previousVersion,
    required this.targetVersion,
    this.targetDigest,
    required this.status,
    required this.seamless,
    required this.capabilityDelta,
    this.errorCode,
  });

  factory MarketUpdateOutcome.fromJson(Map<Object?, Object?> json) {
    final rawDelta = json['capabilityDelta'];
    if (rawDelta is! Map) {
      throw const FormatException('marketplace_update_invalid');
    }
    final digest = _optionalString(json, 'targetDigest');
    final errorCode = _optionalString(json, 'errorCode');
    return MarketUpdateOutcome(
      pluginId: _requiredString(json, 'pluginId', 'marketplace_update_invalid'),
      previousVersion: _requiredString(
        json,
        'previousVersion',
        'marketplace_update_invalid',
      ),
      targetVersion: _requiredString(
        json,
        'targetVersion',
        'marketplace_update_invalid',
      ),
      targetDigest: digest.isEmpty ? null : digest,
      status: _requiredString(json, 'status', 'marketplace_update_invalid'),
      seamless: json['seamless'] == true,
      capabilityDelta: CapabilityDeltaReport.fromJson(rawDelta),
      errorCode: errorCode.isEmpty ? null : errorCode,
    );
  }

  final String pluginId;
  final String previousVersion;
  final String targetVersion;
  final String? targetDigest;

  /// One of `"updated"`, `"consent_required"`, `"up_to_date"`,
  /// `"incompatible"`, `"rejected"`.
  final String status;
  final bool seamless;
  final CapabilityDeltaReport capabilityDelta;
  final String? errorCode;

  bool get updated => status == 'updated';
  bool get upToDate => status == 'up_to_date';
  bool get requiresConsent => status == 'consent_required';
  bool get succeeded => updated || upToDate;
}

/// Exact wire match for `MarketRollbackOutcome`.
final class MarketRollbackOutcome {
  const MarketRollbackOutcome({
    required this.pluginId,
    required this.rolledBackFromVersion,
    required this.activeVersion,
    required this.activeDigest,
    required this.activeGenerationDir,
    required this.status,
  });

  factory MarketRollbackOutcome.fromJson(Map<String, dynamic> json) {
    _throwIfMarketplaceError(json, 'marketplace_rollback_refused');
    if (json['schemaVersion'] != marketplaceRollbackSchema) {
      throw const FormatException('marketplace_rollback_schema_invalid');
    }
    return MarketRollbackOutcome(
      pluginId: _requiredString(
        json,
        'pluginId',
        'marketplace_rollback_invalid',
      ),
      rolledBackFromVersion: _requiredString(
        json,
        'rolledBackFromVersion',
        'marketplace_rollback_invalid',
      ),
      activeVersion: _requiredString(
        json,
        'activeVersion',
        'marketplace_rollback_invalid',
      ),
      activeDigest: _requiredString(
        json,
        'activeDigest',
        'marketplace_rollback_invalid',
      ),
      activeGenerationDir: _requiredString(
        json,
        'activeGenerationDir',
        'marketplace_rollback_invalid',
      ),
      status: _requiredString(json, 'status', 'marketplace_rollback_invalid'),
    );
  }

  final String pluginId;
  final String rolledBackFromVersion;
  final String activeVersion;
  final String activeDigest;
  final String activeGenerationDir;
  final String status;

  bool get succeeded => status == 'rolled_back';
}

/// Exact wire match for `MarketUninstallOutcome`.
final class MarketUninstallOutcome {
  MarketUninstallOutcome({
    required this.pluginId,
    List<String> removedVersions = const [],
    required this.dataPurged,
    required this.status,
  }) : removedVersions = List.unmodifiable(removedVersions);

  factory MarketUninstallOutcome.fromJson(Map<String, dynamic> json) {
    _throwIfMarketplaceError(json, 'marketplace_uninstall_refused');
    if (json['schemaVersion'] != marketplaceUninstallSchema) {
      throw const FormatException('marketplace_uninstall_schema_invalid');
    }
    return MarketUninstallOutcome(
      pluginId: _requiredString(
        json,
        'pluginId',
        'marketplace_uninstall_invalid',
      ),
      removedVersions: _stringList(
        json,
        'removedVersions',
        'marketplace_uninstall_invalid',
      ),
      dataPurged: json['dataPurged'] == true,
      status: _requiredString(json, 'status', 'marketplace_uninstall_invalid'),
    );
  }

  final String pluginId;
  final List<String> removedVersions;
  final bool dataPurged;
  final String status;

  bool get succeeded => status == 'uninstalled';
}

/// Explicit user decision answering a C14 capability-delta re-consent prompt.
final class MarketplaceConsentDecision {
  MarketplaceConsentDecision({
    required this.pluginId,
    required this.targetVersion,
    this.expectedDigest = '',
    List<String> approvedCapabilities = const [],
    required this.approved,
  }) : approvedCapabilities = List.unmodifiable(approvedCapabilities);

  final String pluginId;
  final String targetVersion;
  final String expectedDigest;
  final List<String> approvedCapabilities;
  final bool approved;
}

/// Typed Marketplace refusal parsed from `lico.marketplace.error.v1`.
final class MarketplaceFailure implements Exception {
  const MarketplaceFailure({
    required this.reasonCode,
    this.stage = '',
    this.retryable = false,
  });

  final String reasonCode;
  final String stage;
  final bool retryable;

  @override
  String toString() => 'MarketplaceFailure($reasonCode)';
}

void _throwIfMarketplaceError(Map<String, dynamic> json, String fallbackCode) {
  if (json['isError'] == true ||
      json['schemaVersion'] == marketplaceErrorSchema) {
    final reason = _optionalString(json, 'reasonCode');
    throw MarketplaceFailure(
      reasonCode: reason.isEmpty ? fallbackCode : reason,
      stage: _optionalString(json, 'stage'),
      retryable: json['retryable'] == true,
    );
  }
}

String _requiredString(
  Map<Object?, Object?> json,
  String key,
  String errorCode,
) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException(errorCode);
  }
  return value.trim();
}

String _optionalString(Map<Object?, Object?> json, String key) {
  final value = json[key];
  return value is String ? value.trim() : '';
}

List<String> _stringList(
  Map<Object?, Object?> json,
  String key,
  String errorCode,
) {
  final raw = json[key];
  if (raw == null) return const [];
  if (raw is! List) {
    throw FormatException(errorCode);
  }
  return [
    for (final item in raw)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
}
