import 'dart:async';

import 'package:licoup/src/application/state/application_signal.dart';
import 'package:licoup/src/contracts/package_center/plugin_marketplace.dart';
import 'package:licoup/src/platform/native_client/native_marketplace_actions.dart';

/// Prompts the user when a plugin install or update requests new high-risk C14
/// capabilities. Returns `true` only when the user explicitly consents.
typedef MarketplaceConsentPrompt =
    Future<bool> Function(MarketplacePendingConsent request);

/// Pending Marketplace operation paused waiting for C14 capability re-consent.
final class MarketplacePendingConsent {
  const MarketplacePendingConsent({
    required this.pluginId,
    required this.targetVersion,
    this.targetDigest = '',
    required this.delta,
  });

  final String pluginId;
  final String targetVersion;
  final String targetDigest;
  final CapabilityDeltaReport delta;
}

final class _PausedConsentAction {
  const _PausedConsentAction({
    required this.request,
    required this.retryWithConsent,
  });

  final MarketplacePendingConsent request;
  final Future<MarketUpdateOutcome> Function(
    MarketplaceConsentDecision decision,
  )
  retryWithConsent;
}

/// Serialized controller for Lico's Unified Plugin Marketplace.
///
/// Mirrors [PackageCenterController]'s single-lane execution guarantee and
/// enforces default-deny C14 capability-delta re-consent before applying any
/// plugin update that escalates requested host capabilities.
final class PluginMarketplaceController extends ApplicationStateOwner {
  PluginMarketplaceController({
    required NativeMarketplaceActions actions,
    MarketplaceConsentPrompt? onConsentRequired,
  }) : _actions = actions,
       _onConsentRequired = onConsentRequired;

  final NativeMarketplaceActions _actions;
  final MarketplaceConsentPrompt? _onConsentRequired;

  Future<void> _tail = Future<void>.value();
  int _pendingOperations = 0;
  MarketplaceCatalog _catalog = MarketplaceCatalog.empty;
  String _lastErrorCode = '';
  _PausedConsentAction? _pendingConsent;

  MarketplaceCatalog get catalog => _catalog;
  List<MarketplacePluginEntry> get plugins => _catalog.plugins;
  bool get busy => _pendingOperations > 0;
  String get lastErrorCode => _lastErrorCode;
  MarketplacePendingConsent? get pendingConsent => _pendingConsent?.request;

  Future<bool> refreshCatalog({
    String tag = '',
    String platform = '',
    bool compatibleOnly = false,
    bool fetchRemote = false,
  }) => _enqueue(() async {
    try {
      if (fetchRemote) {
        await _actions.refresh();
      }
      _catalog = await _actions.listCatalog(
        tag: tag,
        platform: platform,
        compatibleOnly: compatibleOnly,
      );
      _lastErrorCode = '';
      publishChange();
      return true;
    } on MarketplaceFailure catch (error) {
      _lastErrorCode = error.reasonCode;
      publishChange();
      return false;
    } on FormatException catch (error) {
      _lastErrorCode = error.message;
      publishChange();
      return false;
    } catch (_) {
      _lastErrorCode = 'marketplace_catalog_refresh_failed';
      publishChange();
      return false;
    }
  });

  Future<bool> search(
    String query, {
    String tag = '',
    String platform = '',
    bool compatibleOnly = false,
  }) => _enqueue(() async {
    try {
      _catalog = await _actions.searchCatalog(
        query,
        tag: tag,
        platform: platform,
        compatibleOnly: compatibleOnly,
      );
      _lastErrorCode = '';
      publishChange();
      return true;
    } on MarketplaceFailure catch (error) {
      _lastErrorCode = error.reasonCode;
      publishChange();
      return false;
    } on FormatException catch (error) {
      _lastErrorCode = error.message;
      publishChange();
      return false;
    } catch (_) {
      _lastErrorCode = 'marketplace_catalog_search_failed';
      publishChange();
      return false;
    }
  });

  Future<MarketInstallOutcome> install(
    String pluginId, {
    String version = '',
    String platform = '',
    String catalogId = '',
    MarketplaceConsentDecision? consent,
  }) => _enqueue(() async {
    final result = await _actions.install(
      pluginId,
      version: version,
      platform: platform,
      catalogId: catalogId,
      consent: consent,
    );
    _lastErrorCode = result.installed
        ? ''
        : (result.requiresConsent
              ? 'marketplace_consent_required'
              : 'marketplace_install_refused');
    publishChange();
    return result;
  });

  Future<MarketUpdateOutcome> update(String pluginId, {String platform = ''}) =>
      _enqueue(() async {
        final outcomes = await _actions.update(
          pluginId: pluginId,
          platform: platform,
        );
        if (outcomes.isEmpty) {
          _lastErrorCode = 'marketplace_update_empty';
          publishChange();
          return MarketUpdateOutcome(
            pluginId: pluginId,
            previousVersion: '',
            targetVersion: '',
            status: 'rejected',
            seamless: false,
            capabilityDelta: CapabilityDeltaReport(requiresConsent: false),
            errorCode: 'marketplace_update_empty',
          );
        }
        return _handleUpdateOutcome(outcomes.first, platform: platform);
      });

  Future<List<MarketUpdateOutcome>> updateAll({String platform = ''}) =>
      _enqueue(() async {
        final outcomes = await _actions.update(all: true, platform: platform);
        final resolved = <MarketUpdateOutcome>[];
        for (final outcome in outcomes) {
          resolved.add(await _handleUpdateOutcome(outcome, platform: platform));
        }
        return resolved;
      });

  Future<MarketRollbackOutcome> rollback(String pluginId) => _enqueue(() async {
    final result = await _actions.rollback(pluginId);
    _lastErrorCode = result.succeeded ? '' : 'marketplace_rollback_refused';
    publishChange();
    return result;
  });

  Future<MarketUninstallOutcome> uninstall(
    String pluginId, {
    bool purgeData = false,
  }) => _enqueue(() async {
    final result = await _actions.uninstall(pluginId, purgeData: purgeData);
    _lastErrorCode = result.succeeded ? '' : 'marketplace_uninstall_refused';
    publishChange();
    return result;
  });

  /// Resolves a paused C14 capability-delta re-consent prompt.
  ///
  /// Passing `approved: false` clears the pending request without retrying
  /// (fail-closed default-deny).
  Future<MarketUpdateOutcome> resolvePendingConsent({required bool approved}) =>
      _enqueue(() async {
        final pending = _pendingConsent;
        if (pending == null) {
          return MarketUpdateOutcome(
            pluginId: '',
            previousVersion: '',
            targetVersion: '',
            status: 'rejected',
            seamless: false,
            capabilityDelta: CapabilityDeltaReport(requiresConsent: false),
            errorCode: 'marketplace_no_pending_consent',
          );
        }
        _pendingConsent = null;
        if (!approved) {
          _lastErrorCode = 'marketplace_consent_denied';
          publishChange();
          return MarketUpdateOutcome(
            pluginId: pending.request.pluginId,
            previousVersion: '',
            targetVersion: pending.request.targetVersion,
            targetDigest: pending.request.targetDigest,
            status: 'rejected',
            seamless: false,
            capabilityDelta: pending.request.delta,
            errorCode: 'marketplace_consent_denied',
          );
        }
        final retried = await pending.retryWithConsent(
          MarketplaceConsentDecision(
            pluginId: pending.request.pluginId,
            targetVersion: pending.request.targetVersion,
            expectedDigest: pending.request.targetDigest,
            approvedCapabilities:
                pending.request.delta.addedHighRiskCapabilities,
            approved: true,
          ),
        );
        _lastErrorCode = retried.succeeded ? '' : (retried.errorCode ?? '');
        publishChange();
        return retried;
      });

  Future<MarketUpdateOutcome> _handleUpdateOutcome(
    MarketUpdateOutcome outcome, {
    required String platform,
  }) async {
    if (outcome.requiresConsent) {
      final request = MarketplacePendingConsent(
        pluginId: outcome.pluginId,
        targetVersion: outcome.targetVersion,
        targetDigest: outcome.targetDigest ?? '',
        delta: outcome.capabilityDelta,
      );
      Future<MarketUpdateOutcome> retry(MarketplaceConsentDecision decision) =>
          _actions
              .update(
                pluginId: outcome.pluginId,
                platform: platform,
                consent: decision,
              )
              .then((list) => list.first);
      final prompt = _onConsentRequired;
      if (prompt == null) {
        _pendingConsent = _PausedConsentAction(
          request: request,
          retryWithConsent: retry,
        );
        _lastErrorCode = 'marketplace_consent_required';
        publishChange();
        return outcome;
      }
      final approved = await prompt(request);
      if (!approved) {
        _lastErrorCode = 'marketplace_consent_denied';
        publishChange();
        return MarketUpdateOutcome(
          pluginId: outcome.pluginId,
          previousVersion: outcome.previousVersion,
          targetVersion: outcome.targetVersion,
          targetDigest: outcome.targetDigest,
          status: 'rejected',
          seamless: false,
          capabilityDelta: outcome.capabilityDelta,
          errorCode: 'marketplace_consent_denied',
        );
      }
      final retried = await retry(
        MarketplaceConsentDecision(
          pluginId: outcome.pluginId,
          targetVersion: outcome.targetVersion,
          expectedDigest: outcome.targetDigest ?? '',
          approvedCapabilities:
              outcome.capabilityDelta.addedHighRiskCapabilities,
          approved: true,
        ),
      );
      _lastErrorCode = retried.succeeded ? '' : (retried.errorCode ?? '');
      publishChange();
      return retried;
    }
    _lastErrorCode = outcome.succeeded ? '' : (outcome.errorCode ?? '');
    publishChange();
    return outcome;
  }

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    _pendingOperations += 1;
    publishChange();
    final next = _tail.then((_) => operation()).whenComplete(() {
      _pendingOperations -= 1;
      publishChange();
    });
    _tail = next.then((_) {}, onError: (_) {});
    return next;
  }
}
