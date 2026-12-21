import 'dart:async';

import 'package:flutter/material.dart';

import 'package:licoup/src/backend/features/settings/services/migration_service.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';

/// Non-blocking top banner notifying the user when prior-generation local data
/// is preserved on disk and ready to import via `licoup migrate run`.
final class MigrationAvailableBanner extends StatefulWidget {
  const MigrationAvailableBanner({
    super.key,
    required this.migrationService,
    required this.onRefreshConversations,
    required this.enabled,
    required this.child,
  });

  final MigrationService migrationService;
  final Future<void> Function() onRefreshConversations;
  final bool enabled;
  final Widget child;

  @override
  State<MigrationAvailableBanner> createState() =>
      _MigrationAvailableBannerState();
}

final class _MigrationAvailableBannerState
    extends State<MigrationAvailableBanner> {
  MigrationStatus? _status;
  bool _running = false;
  bool _dismissed = false;
  bool _checked = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _scheduleCheck();
  }

  @override
  void didUpdateWidget(MigrationAvailableBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.migrationService, widget.migrationService)) {
      _status = null;
      _dismissed = false;
      _running = false;
      _failed = false;
      _checked = false;
      _scheduleCheck();
    } else if (!oldWidget.enabled && widget.enabled && !_checked) {
      _scheduleCheck();
    }
  }

  void _scheduleCheck() {
    if (!widget.enabled || _checked) return;
    _checked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_checkStatus());
    });
  }

  Future<void> _checkStatus() async {
    try {
      final status = await widget.migrationService.status();
      if (!mounted || !status.hasPending) return;
      setState(() {
        _status = status;
        _failed = false;
      });
    } on Object {
      // Never block Frame 1 or break the shell when migrate status is absent
      // (for example on synthetic runners in tests or older CLI builds).
    }
  }

  Future<void> _runMigration() async {
    if (_running) return;
    setState(() {
      _running = true;
      _failed = false;
    });
    try {
      final result = await widget.migrationService.run();
      if (!result.ok) {
        if (mounted) {
          setState(() {
            _running = false;
            _failed = true;
          });
        }
        return;
      }
      await widget.onRefreshConversations();
      if (!mounted) return;
      setState(() {
        _running = false;
        _dismissed = true;
        _status = MigrationStatus.empty;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _running = false;
        _failed = true;
      });
    }
  }

  Future<void> _dismiss() async {
    final pending = _status?.pendingMigrations ?? const [];
    setState(() => _dismissed = true);
    for (final item in pending) {
      if (item.fromGeneration.isEmpty) continue;
      try {
        await widget.migrationService.dismiss(
          domain: item.domain,
          fromGeneration: item.fromGeneration,
        );
      } on Object {
        // Dismissal always succeeds visually even if the CLI call fails.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final showBanner =
        widget.enabled && !_dismissed && status != null && status.hasPending;
    if (!showBanner) return widget.child;

    final strings = LicoStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final itemCount = status.totalItemCount > 0
        ? status.totalItemCount
        : status.pendingMigrations.length;
    final message = _failed
        ? (strings.isChinese
              ? '旧版数据导入未完成，原数据已安全保留。'
              : 'Import did not finish; prior-generation data remains preserved.')
        : (strings.isChinese
              ? '检测到 $itemCount 项已安全保留的旧版数据，可随时导入。'
              : '$itemCount prior-generation item(s) are safely preserved and ready to import.');

    return Column(
      children: [
        Material(
          key: const Key('migration-available-banner'),
          color: colorScheme.surfaceContainerHigh,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(message, style: theme.textTheme.bodyMedium),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.tonal(
                      key: const Key('migration-run-action'),
                      onPressed: _running ? null : _runMigration,
                      child: _running
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              strings.isChinese
                                  ? '导入旧版数据'
                                  : 'Import legacy data',
                            ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      key: const Key('migration-dismiss-action'),
                      onPressed: _running ? null : _dismiss,
                      child: Text(strings.dismiss),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
