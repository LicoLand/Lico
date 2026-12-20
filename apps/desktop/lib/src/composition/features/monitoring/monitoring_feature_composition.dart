import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:presentation_contract/presentation_contract.dart';
import 'package:presentation_runtime/presentation_runtime.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/composition/renderer_intent_trace.dart';
import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/presentation/monitoring/monitoring_binding.dart';
import 'package:licoup/src/presentation/monitoring/monitoring_effect.dart';
import 'package:licoup/src/presentation/monitoring/monitoring_intent.dart';
import 'package:licoup/src/presentation/monitoring/monitoring_projection.dart';
import 'package:licoup/src/presentation/monitoring/monitoring_view.dart';
import 'package:licoup/src/projections/monitoring/monitoring_presentation_source.dart';
import 'package:licoup/src/projections/monitoring/monitoring_projection_producer.dart';

final class MonitoringFeatureComposition {
  MonitoringFeatureComposition(
    ClientController controller, {
    RendererIntentTraceFactory? beginRendererIntent,
  }) : _projection = MonitoringProjectionProducer(controller),
       _effects = _MonitoringEffects(),
       _intents = _MonitoringIntents(
         controller,
         beginRendererIntent: beginRendererIntent,
       ) {
    _intents.effects = _effects;
    _usageSource = MonitoringPresentationSource(projection: _projection);
    usageEntry = presentationProviderEntry(_usageSource);
    usageActions = MonitoringUsageActions.fromIntents(_intents);
    binding = MonitoringBinding(
      projection: _projection,
      intents: _intents,
      effects: _effects,
    );
  }

  final MonitoringProjectionProducer _projection;
  final _MonitoringEffects _effects;
  final _MonitoringIntents _intents;
  late final MonitoringPresentationSource _usageSource;

  /// F01 Riverpod entry for the usage observation resource.
  late final PresentationProviderEntry<MonitoringProjection> usageEntry;

  /// Narrow renderer actions with the monitoring scope pinned.
  late final MonitoringUsageActions usageActions;
  late final MonitoringBinding binding;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _intents.dispose();
    await _usageSource.dispose();
    await _projection.close();
    await _effects.close();
  }
}

final class _MonitoringEffects implements EffectSource<MonitoringEffect> {
  final StreamController<MonitoringEffect> _controller =
      StreamController<MonitoringEffect>.broadcast(sync: true);

  @override
  Stream<MonitoringEffect> get effects => _controller.stream;

  void add(MonitoringEffect effect) => _controller.add(effect);

  Future<void> close() => _controller.close();
}

final class _MonitoringIntents implements IntentSink<MonitoringIntent> {
  _MonitoringIntents(
    this._controller, {
    RendererIntentTraceFactory? beginRendererIntent,
  }) : _beginRendererIntent = beginRendererIntent;

  final ClientController _controller;
  final RendererIntentTraceFactory? _beginRendererIntent;
  late _MonitoringEffects effects;
  final Object _panelOwner = Object();
  AppLifecycleListener? _lifecycle;

  void _observeLifecycle() {
    if (_lifecycle != null) return;
    // Navigation can still own polling after the panel unmounts. Observe
    // through the composition lifetime so it never misses a later resume.
    void update(AppLifecycleState? state) {
      _controller.agentUsageController.setAppLifecycleActive(
        state == null || state == AppLifecycleState.resumed,
      );
    }

    _lifecycle = AppLifecycleListener(onStateChange: update);
    update(WidgetsBinding.instance.lifecycleState);
  }

  void dispose() {
    _lifecycle?.dispose();
    _controller.agentUsageController.releasePollingOwner(_panelOwner);
    _controller.agentUsageController.setAppLifecycleActive(true);
  }

  @override
  void send(MonitoringIntent intent) {
    final trace = resolveRendererIntentTrace(
      intent.trace,
      _beginRendererIntent,
    );
    final usage = _controller.agentUsageController;
    switch (intent) {
      case RefreshMonitoring():
        if (usage.loadFailed && usage.report == null) {
          _run(() => usage.ensureLoadedAndFresh(limit: 20), trace);
          return;
        }
        _run(() async {
          await Future.wait<void>([
            _controller.agentUsageController.refreshModelDirectoryAndScan(),
            _controller.providerQuotaController.refresh(forceRefresh: true),
          ]);
        }, trace);
      case StartAutomaticMonitoring():
        _observeLifecycle();
        // The restored destination can mount before its foreground hook.
        if (_controller.currentSection != ClientSection.monitoring) {
          usage.acquirePollingOwner(_panelOwner);
          _run(() => usage.ensureLoadedAndFresh(limit: 20), trace);
        }
      case StopAutomaticMonitoring():
        usage.releasePollingOwner(_panelOwner);
      case SetMonitoringHistoryDays(:final days):
        _run(
          () => _controller.agentUsageController.setHistoryDays(days),
          trace,
        );
    }
  }

  void _run(Future<void> Function() action, TraceContext? trace) {
    unawaited(
      action().catchError((Object _) {
        effects.add(
          MonitoringRefreshRejected('monitoring_refresh_failed', trace: trace),
        );
      }),
    );
  }
}
