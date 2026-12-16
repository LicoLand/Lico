import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';

/// Destinations can remain mounted offstage or alongside another destination.
/// Keep their recovery controls inside the corresponding content bounds.
final class PanelRecovery extends InheritedWidget {
  const PanelRecovery({
    super.key,
    required this.section,
    required this.footer,
    required this.conversationPlaceholder,
    required this.scanFailed,
    required this.bootstrapping,
    required this.retryConversations,
    required super.child,
  });

  final ClientSection section;
  final ({String message, List<Widget> actions})? footer;
  final String? conversationPlaceholder;
  final bool scanFailed;
  final bool bootstrapping;
  final VoidCallback? retryConversations;

  String? emptyPlaceholder(BuildContext context, {bool groupsOnly = false}) =>
      conversationPlaceholder ??
      (scanFailed && !groupsOnly ? LicoStrings.of(context).unavailable : null);

  static PanelRecovery? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PanelRecovery>();

  @override
  bool updateShouldNotify(PanelRecovery oldWidget) =>
      section != oldWidget.section ||
      footer != oldWidget.footer ||
      scanFailed != oldWidget.scanFailed ||
      bootstrapping != oldWidget.bootstrapping ||
      retryConversations != oldWidget.retryConversations ||
      conversationPlaceholder != oldWidget.conversationPlaceholder;
}

final class DestinationBody extends StatelessWidget {
  const DestinationBody({
    super.key,
    required this.section,
    this.centerRecovery = false,
    required this.child,
  });

  final ClientSection section;
  final bool centerRecovery;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final recovery = PanelRecovery.maybeOf(context);
    if (recovery == null) return child;
    final footer = recovery.section == section ? recovery.footer : null;
    if (centerRecovery && footer != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, size: 28),
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(footer.message, textAlign: TextAlign.center),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: footer.actions,
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: child),
        if (footer != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height / 3,
            ),
            child: Material(
              color: Theme.of(context).colorScheme.errorContainer,
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Semantics(liveRegion: true, child: Text(footer.message)),
                      ...footer.actions,
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
