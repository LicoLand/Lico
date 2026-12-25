import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:licoup/src/contracts/prism_live_run.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_display_names.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/l10n/lico_strings_prism_approvals.dart';
import 'package:licoup/src/frontend/shared/ui/assistant_sparkles_icon.dart';
import 'package:licoup/src/frontend/shared/ui/lico_approval_card.dart';
import 'package:licoup/src/frontend/shared/ui/lico_content_spacing.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/lico_radius.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/prism_room_runs_providers.dart';

/// Every request a Prism room is waiting on, above the composer: the task that
/// asks may be far up the transcript. Nothing while there are none.
final class PrismRoomApprovals extends StatelessWidget {
  const PrismRoomApprovals({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final room = prismRoomRunsProvider(conversationId);
      final state = ref.watch(room);
      final waiting = [
        for (final run in state.runsById.values)
          if (run.isActive && !run.cancelRequested) ...run.pendingApprovals,
      ];
      if (waiting.isEmpty) return const SizedBox.shrink();
      final strings = LicoStrings.of(context);
      return Semantics(
        container: true,
        liveRegion: true,
        label: strings.nativeApprovalWaiting,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: LicoApprovalCard.maxWidth + LicoContentSpacing.item * 2,
            maxHeight: MediaQuery.sizeOf(context).height * 0.4,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              LicoContentSpacing.item,
              LicoContentSpacing.inline,
              LicoContentSpacing.item,
              10,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, request) in waiting.indexed)
                  Padding(
                    padding: EdgeInsets.only(
                      top: index == 0 ? 0 : LicoContentSpacing.compact,
                    ),
                    child: _card(
                      context,
                      request,
                      busy: state.resolvingApprovals.contains(request.id),
                      failure: state.approvalFailures[request.id],
                      decide: (allow) => unawaited(
                        ref
                            .read(room.notifier)
                            .resolveApproval(request, allow: allow),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _card(
    BuildContext context,
    PrismApprovalRequest request, {
    required bool busy,
    required String? failure,
    required void Function(bool allow) decide,
  }) {
    final strings = LicoStrings.of(context);
    final tools = request.requestedTools.isEmpty
        ? ''
        : strings.nativeApprovalTools(request.requestedTools);
    return LicoApprovalCard(
      key: Key('prism-approval-${request.id}'),
      message: strings.nativeApprovalRequest(
        agentProductDisplayName(request.agentId) ?? request.agentId,
        request.summary,
      ),
      detail: failure == null
          ? tools
          : strings.nativeApprovalNotDelivered(failure),
      busy: busy,
      actions: [
        LicoApprovalAction(
          key: Key('prism-approval-deny-${request.id}'),
          label: strings.conversationPermissionDenyAction,
          kind: LicoApprovalActionKind.deny,
          onPressed: busy ? null : () => decide(false),
        ),
        LicoApprovalAction(
          key: Key('prism-approval-allow-${request.id}'),
          label: strings.nativeApprovalAllowOnceAction,
          kind: LicoApprovalActionKind.primary,
          onPressed: busy ? null : () => decide(true),
        ),
      ],
    );
  }
}

/// The same decision on the task that asks, one line a request.
final class PrismRunApprovals extends ConsumerWidget {
  const PrismRunApprovals({
    super.key,
    required this.conversationId,
    required this.run,
  });

  final String conversationId;
  final PrismLiveRun run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = prismRoomRunsProvider(conversationId);
    final resolving = ref.watch(
      room.select((state) => state.resolvingApprovals),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final request in run.pendingApprovals)
          _line(
            context,
            request,
            busy: resolving.contains(request.id),
            decide: (allow) => unawaited(
              ref.read(room.notifier).resolveApproval(request, allow: allow),
            ),
          ),
      ],
    );
  }

  Widget _line(
    BuildContext context,
    PrismApprovalRequest request, {
    required bool busy,
    required void Function(bool allow) decide,
  }) {
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    final compact = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 28)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      textStyle: WidgetStatePropertyAll(
        Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 12),
      ),
    );
    return Row(
      children: [
        Expanded(
          child: Text(
            request.summary.isEmpty
                ? strings.nativeApprovalWaiting
                : request.summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(width: 12),
        TextButton(
          key: Key('prism-run-approval-deny-${request.id}'),
          style: TextButton.styleFrom(
            foregroundColor: colors.error,
          ).merge(compact),
          onPressed: busy ? null : () => decide(false),
          child: Text(strings.conversationPermissionDenyAction),
        ),
        const SizedBox(width: 4),
        FilledButton(
          key: Key('prism-run-approval-allow-${request.id}'),
          style: compact,
          onPressed: busy ? null : () => decide(true),
          child: Text(strings.nativeApprovalAllowOnceAction),
        ),
      ],
    );
  }
}

/// What was settled in a run without asking the user: a line that says so, and
/// on request the whole path from the question to the answer, with a way to
/// stop the run.
final class PrismDecisionTrail extends StatefulWidget {
  const PrismDecisionTrail({super.key, required this.run, this.onStop});

  final PrismLiveRun run;

  /// Null once the run cannot be stopped.
  final VoidCallback? onStop;

  @override
  State<PrismDecisionTrail> createState() => _PrismDecisionTrailState();
}

final class _PrismDecisionTrailState extends State<PrismDecisionTrail> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    final decisions = widget.run.approvalDecisions;
    final delegated = [
      for (final decision in decisions)
        if (decision.delegated) decision,
    ];
    final latest = delegated.last;
    final ink = _assistantInk(colors);
    final label = strings.prismDecisionHeadline(latest);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.isDark
            ? colors.text.withValues(alpha: 0.05)
            : colors.accentSurface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(LicoRadius.floating),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            liveRegion: true,
            label: '$label${strings.prismDecisionCount(delegated.length)}',
            excludeSemantics: true,
            onTap: () => setState(() => _open = !_open),
            child: InkWell(
              key: Key('prism-decisions-${widget.run.runId}'),
              borderRadius: BorderRadius.circular(LicoRadius.floating),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: LicoContentSpacing.compact,
                ),
                child: Row(
                  children: [
                    // A new decision draws a new mark.
                    _DecisionMark(
                      key: ValueKey(latest),
                      decision: latest,
                      ink: ink,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.4,
                                ),
                              ),
                              if (latest.lowRisk)
                                _chip(strings.prismDecisionLowRisk, colors),
                              if (delegated.length > 1)
                                Text(
                                  strings.prismDecisionCount(delegated.length),
                                  style: TextStyle(
                                    color: colors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                          if (_gist(latest).isNotEmpty)
                            Text(
                              _gist(latest),
                              maxLines: _open ? null : 1,
                              overflow: _open ? null : TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _open
                          ? strings.prismDecisionHide
                          : strings.prismDecisionShow,
                      style: TextStyle(
                        color: colors.selectionInk,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: context.motion(LicoMotion.medium),
            curve: LicoMotion.decelerate,
            alignment: Alignment.topCenter,
            child: _open
                ? _path(context, decisions)
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  /// The reason when there is one; what was asked for otherwise.
  static String _gist(PrismApprovalDecision decision) =>
      decision.reason.isNotEmpty ? decision.reason : decision.summary;

  Widget _path(BuildContext context, List<PrismApprovalDecision> decisions) {
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    final agent =
        agentProductDisplayName(widget.run.agentId) ?? widget.run.agentId;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final decision in decisions.reversed) ...[
            Divider(height: 17, color: colors.line),
            _DecisionSteps(agent: agent, decision: decision),
          ],
          Divider(height: 17, color: colors.line),
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.onStop == null
                      ? strings.prismDecisionSettledNote
                      : strings.prismDecisionStopNote,
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
              ),
              if (widget.onStop != null) ...[
                const SizedBox(width: 12),
                OutlinedButton(
                  key: Key('prism-decisions-stop-${widget.run.runId}'),
                  onPressed: widget.onStop,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.error,
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(strings.prismDecisionStop),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  static Widget _chip(String label, LicoThemeColors colors) => DecoratedBox(
    decoration: BoxDecoration(
      color: colors.success.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(LicoRadius.well),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Text(
        label,
        style: TextStyle(
          color: colors.success,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

Color _assistantInk(LicoThemeColors colors) =>
    colors.isDark ? colors.primaryStrong : colors.accent;

/// One decision as the steps it went through.
final class _DecisionSteps extends StatelessWidget {
  const _DecisionSteps({required this.agent, required this.decision});

  final String agent;
  final PrismApprovalDecision decision;

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    final steps = strings.prismDecisionSteps(agent, decision);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, step) in steps.indexed)
          _Step(
            title: step.title,
            body: step.body,
            time: switch (index) {
              0 when decision.requestedAtUnixMs > 0 => _clock(
                context,
                decision.requestedAtUnixMs,
              ),
              _
                  when index == steps.length - 1 &&
                      decision.decidedAtUnixMs > 0 =>
                _clock(context, decision.decidedAtUnixMs),
              _ => '',
            },
            last: index == steps.length - 1,
          ),
      ],
    );
  }

  static String _clock(BuildContext context, int millis) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(millis)),
        alwaysUse24HourFormat: true,
      );
}

final class _Step extends StatelessWidget {
  const _Step({
    required this.title,
    required this.body,
    required this.time,
    required this.last,
  });

  final String title;
  final String body;
  final String time;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    return CustomPaint(
      painter: _StepRailPainter(
        dot: _assistantInk(colors),
        rail: last ? null : colors.lineStrong.withValues(alpha: 0.5),
      ),
      child: Padding(
        padding: EdgeInsets.only(left: 18, bottom: last ? 0 : 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$title  ',
                      style: TextStyle(
                        color: colors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(
                      text: body,
                      style: TextStyle(color: colors.text),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 12, height: 1.5),
              ),
            ),
            if (time.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  time,
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 11,
                    height: 1.6,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

final class _StepRailPainter extends CustomPainter {
  const _StepRailPainter({required this.dot, required this.rail});

  final Color dot;
  final Color? rail;

  @override
  void paint(Canvas canvas, Size size) {
    const center = Offset(4, 9);
    if (rail case final rail?) {
      canvas.drawLine(
        center.translate(0, 6),
        Offset(center.dx, size.height + 3),
        Paint()
          ..color = rail
          ..strokeWidth = 1,
      );
    }
    canvas.drawCircle(center, 3, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_StepRailPainter old) =>
      old.dot != dot || old.rail != rail;
}

/// The Assistant's mark being stamped: a ring closes around it, a check is
/// drawn, and one ripple leaves. It plays once, when the decision arrives.
final class _DecisionMark extends StatefulWidget {
  const _DecisionMark({super.key, required this.decision, required this.ink});

  final PrismApprovalDecision decision;
  final Color ink;

  @override
  State<_DecisionMark> createState() => _DecisionMarkState();
}

final class _DecisionMarkState extends State<_DecisionMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _stamp = AnimationController(vsync: this);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final duration = context.motion(LicoMotion.loopShort);
    final arrived = DateTime.now().millisecondsSinceEpoch;
    // One that was already there when the card appeared has been seen.
    final fresh = arrived - widget.decision.decidedAtUnixMs < 5000;
    if (duration == Duration.zero || !fresh) {
      _stamp.value = 1;
    } else {
      unawaited(_stamp.animateTo(1, duration: duration));
    }
  }

  @override
  void dispose() {
    _stamp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 26,
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _DecisionMarkPainter(
          progress: _stamp,
          ink: widget.ink,
          ground: context.licoColors.surface,
          allowed: widget.decision.outcome == PrismApprovalOutcome.allowed,
        ),
        child: Center(
          child: switch (widget.decision.authority) {
            PrismApprovalAuthority.permissionMode => Icon(
              Icons.lock_open_rounded,
              size: 13,
              color: widget.ink,
            ),
            _ => AssistantSparklesIcon(color: widget.ink, size: 14),
          },
        ),
      ),
    ),
  );
}

final class _DecisionMarkPainter extends CustomPainter {
  _DecisionMarkPainter({
    required this.progress,
    required this.ink,
    required this.ground,
    required this.allowed,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color ink;
  final Color ground;
  final bool allowed;

  static double _part(double value, double from, double to) =>
      Curves.easeOutCubic.transform(((value - from) / (to - from)).clamp(0, 1));

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    final ripple = _part(t, 0.45, 1);
    if (t < 1 && ripple > 0) {
      canvas.drawCircle(
        center,
        radius + 7 * ripple,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = ink.withValues(alpha: 0.45 * (1 - ripple)),
      );
    }
    canvas
      ..drawCircle(center, radius, Paint()..color = ground)
      ..drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -1.5707963,
        6.2831853 * _part(t, 0, 0.55),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.4
          ..color = ink,
      );
    final badge = _part(t, 0.5, 0.75);
    if (badge == 0) return;
    final at = Offset(size.width - 4, size.height - 4);
    canvas
      ..drawCircle(at, 6.2 * badge, Paint()..color = ground)
      ..drawCircle(at, 5 * badge, Paint()..color = ink);
    final drawn = _part(t, 0.7, 0.95);
    if (drawn == 0) return;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.4
      ..color = ground;
    final line = Path();
    if (allowed) {
      line
        ..moveTo(at.dx - 2.2, at.dy + 0.1)
        ..lineTo(at.dx - 0.6, at.dy + 1.7)
        ..lineTo(at.dx + 2.3, at.dy - 1.6);
    } else {
      line
        ..moveTo(at.dx - 1.7, at.dy - 1.7)
        ..lineTo(at.dx + 1.7, at.dy + 1.7)
        ..moveTo(at.dx + 1.7, at.dy - 1.7)
        ..lineTo(at.dx - 1.7, at.dy + 1.7);
    }
    for (final metric in line.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * drawn), stroke);
    }
  }

  @override
  bool shouldRepaint(_DecisionMarkPainter old) =>
      old.ink != ink || old.ground != ground || old.allowed != allowed;
}
