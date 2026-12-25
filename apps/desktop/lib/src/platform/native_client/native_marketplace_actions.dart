import 'package:licoup/src/contracts/package_center/plugin_marketplace.dart';
import 'package:licoup/src/platform/native_client/native_cli_ports.dart';

/// Isolated one-shot gateway for Lico's Unified Plugin Marketplace CLI routes.
///
/// Mirrors the exact `lico-contracts` route descriptors and flags:
/// - `extensions market source add <source-id> <url> [--require-signature true]`
/// - `extensions market source list`
/// - `extensions market refresh`
/// - `extensions market list [--tag <t>] [--platform <p>] [--compatible-only true]`
/// - `extensions market search <query> [--tag <t>] [--platform <p>] [--compatible-only true]`
/// - `extensions market info <plugin-id>`
/// - `extensions market install <plugin-id> [--version <v>] [--platform <p>] [--catalog-id <c>] [--approve-capabilities <caps>] [--expected-digest <hex>]`
/// - `extensions market update [--plugin-id <id>] [--all true] [--platform <p>] [--approve-capabilities <caps>] [--expected-digest <hex>]`
/// - `extensions rollback <plugin-id>`
/// - `extensions uninstall <plugin-id> [--purge-data true]`
final class NativeMarketplaceActions {
  const NativeMarketplaceActions({
    required NativeCommandExecutor commandExecutor,
  }) : _commandExecutor = commandExecutor;

  final NativeCommandExecutor _commandExecutor;

  Future<MarketplaceSource> addSource({
    required String sourceId,
    required String url,
    bool requireSignature = false,
  }) async {
    final output = await _commandExecutor.execute(<String>[
      'extensions',
      'market',
      'source',
      'add',
      sourceId.trim(),
      url.trim(),
      if (requireSignature) ...['--require-signature', 'true'],
    ]);
    final raw = output['source'];
    if (output['isError'] == true || raw is! Map) {
      throw MarketplaceFailure(
        reasonCode: output['reasonCode'] is String
            ? output['reasonCode']! as String
            : 'marketplace_source_add_refused',
      );
    }
    return MarketplaceSource.fromJson(raw);
  }

  Future<List<MarketplaceSource>> listSources() async {
    final output = await _commandExecutor.execute(const <String>[
      'extensions',
      'market',
      'source',
      'list',
    ]);
    final raw = output['sources'];
    if (output['isError'] == true || raw is! List) {
      throw MarketplaceFailure(
        reasonCode: output['reasonCode'] is String
            ? output['reasonCode']! as String
            : 'marketplace_source_list_refused',
      );
    }
    return [
      for (final item in raw)
        if (item is Map) MarketplaceSource.fromJson(item),
    ];
  }

  Future<MarketplaceRefreshResult> refresh() async =>
      MarketplaceRefreshResult.fromJson(
        await _commandExecutor.execute(const <String>[
          'extensions',
          'market',
          'refresh',
        ]),
      );

  Future<MarketplaceCatalog> listCatalog({
    String tag = '',
    String platform = '',
    bool compatibleOnly = false,
  }) async => MarketplaceCatalog.fromJson(
    await _commandExecutor.execute(<String>[
      'extensions',
      'market',
      'list',
      ..._filterArgs(
        tag: tag,
        platform: platform,
        compatibleOnly: compatibleOnly,
      ),
    ]),
  );

  Future<MarketplaceCatalog> searchCatalog(
    String query, {
    String tag = '',
    String platform = '',
    bool compatibleOnly = false,
  }) async => MarketplaceCatalog.fromJson(
    await _commandExecutor.execute(<String>[
      'extensions',
      'market',
      'search',
      query.trim(),
      ..._filterArgs(
        tag: tag,
        platform: platform,
        compatibleOnly: compatibleOnly,
      ),
    ]),
  );

  Future<MarketplacePluginInfo> info(String pluginId) async =>
      MarketplacePluginInfo.fromJson(
        await _commandExecutor.execute(<String>[
          'extensions',
          'market',
          'info',
          pluginId.trim(),
        ]),
      );

  Future<MarketInstallOutcome> install(
    String pluginId, {
    String version = '',
    String platform = '',
    String catalogId = '',
    MarketplaceConsentDecision? consent,
  }) async => MarketInstallOutcome.fromJson(
    await _commandExecutor.execute(<String>[
      'extensions',
      'market',
      'install',
      pluginId.trim(),
      if (version.trim().isNotEmpty) ...['--version', version.trim()],
      if (platform.trim().isNotEmpty) ...['--platform', platform.trim()],
      if (catalogId.trim().isNotEmpty) ...['--catalog-id', catalogId.trim()],
      ..._consentArgs(consent),
    ]),
  );

  Future<List<MarketUpdateOutcome>> update({
    String pluginId = '',
    bool all = false,
    String platform = '',
    MarketplaceConsentDecision? consent,
  }) async {
    final trimmedId = pluginId.trim();
    if (!all && trimmedId.isEmpty) {
      throw const FormatException('marketplace_plugin_id_required');
    }
    final output = await _commandExecutor.execute(<String>[
      'extensions',
      'market',
      'update',
      if (all) ...['--all', 'true'] else ...['--plugin-id', trimmedId],
      if (platform.trim().isNotEmpty) ...['--platform', platform.trim()],
      ..._consentArgs(consent),
    ]);
    if (output['isError'] == true ||
        output['schemaVersion'] == marketplaceErrorSchema) {
      throw MarketplaceFailure(
        reasonCode: output['reasonCode'] is String
            ? output['reasonCode']! as String
            : 'marketplace_update_refused',
        stage: output['stage'] is String ? output['stage']! as String : '',
        retryable: output['retryable'] == true,
      );
    }
    if (output['schemaVersion'] != marketplaceUpdateSchema ||
        output['updates'] is! List) {
      throw const FormatException('marketplace_update_schema_invalid');
    }
    return [
      for (final item in output['updates']! as List)
        if (item is Map)
          MarketUpdateOutcome.fromJson(item)
        else
          throw const FormatException('marketplace_update_invalid'),
    ];
  }

  Future<MarketRollbackOutcome> rollback(String pluginId) async =>
      MarketRollbackOutcome.fromJson(
        await _commandExecutor.execute(<String>[
          'extensions',
          'rollback',
          pluginId.trim(),
        ]),
      );

  Future<MarketUninstallOutcome> uninstall(
    String pluginId, {
    bool purgeData = false,
  }) async => MarketUninstallOutcome.fromJson(
    await _commandExecutor.execute(<String>[
      'extensions',
      'uninstall',
      pluginId.trim(),
      if (purgeData) ...['--purge-data', 'true'],
    ]),
  );

  List<String> _filterArgs({
    required String tag,
    required String platform,
    required bool compatibleOnly,
  }) => <String>[
    if (tag.trim().isNotEmpty) ...['--tag', tag.trim()],
    if (platform.trim().isNotEmpty) ...['--platform', platform.trim()],
    if (compatibleOnly) ...['--compatible-only', 'true'],
  ];

  List<String> _consentArgs(MarketplaceConsentDecision? consent) {
    if (consent == null || !consent.approved) return const [];
    return <String>[
      if (consent.approvedCapabilities.isNotEmpty) ...[
        '--approve-capabilities',
        consent.approvedCapabilities.join(','),
      ],
      if (consent.expectedDigest.isNotEmpty) ...[
        '--expected-digest',
        consent.expectedDigest,
      ],
    ];
  }
}
