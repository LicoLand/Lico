import 'package:flutter/widgets.dart';

import 'package:licoup/src/contracts/presentation/work_control_models.dart';

/// Exposes manual stop / force-stop state and explicit confirmation across
/// shell destinations without coupling frontend widgets to composition owners.
class WorkControlScope extends InheritedWidget {
  const WorkControlScope({
    super.key,
    required this.listenable,
    required this.stageFor,
    required this.diagnosticReferenceFor,
    required this.onForceStop,
    required super.child,
  });

  final Listenable listenable;
  final WorkStopStage Function({required bool observedActive}) stageFor;
  final String Function() diagnosticReferenceFor;
  final Future<void> Function(BuildContext context) onForceStop;

  static WorkControlScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkControlScope>();

  @override
  bool updateShouldNotify(WorkControlScope oldWidget) =>
      !identical(listenable, oldWidget.listenable) ||
      !identical(stageFor, oldWidget.stageFor) ||
      !identical(diagnosticReferenceFor, oldWidget.diagnosticReferenceFor) ||
      !identical(onForceStop, oldWidget.onForceStop);
}
