import 'package:licoup/src/contracts/prism_approval.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';

/// How a permission request in a Prism room was settled, in words.
extension LicoPrismApprovalStrings on LicoStrings {
  String prismDecisionHeadline(PrismApprovalDecision decision) =>
      switch ((decision.authority, decision.outcome)) {
        (_, PrismApprovalOutcome.withdrawn) =>
          isChinese ? '这个请求已经失效' : 'This request no longer applies',
        (PrismApprovalAuthority.assistant, PrismApprovalOutcome.allowed) =>
          isChinese ? '助手代你允许了一次' : 'The Assistant allowed this once for you',
        (PrismApprovalAuthority.assistant, PrismApprovalOutcome.denied) =>
          isChinese ? '助手代你拒绝了' : 'The Assistant denied this for you',
        (PrismApprovalAuthority.permissionMode, _) =>
          isChinese ? '按自动权限放行了一次' : 'Automatic permission allowed this once',
        (PrismApprovalAuthority.owner, PrismApprovalOutcome.allowed) =>
          isChinese ? '你允许了一次' : 'You allowed this once',
        (PrismApprovalAuthority.owner, PrismApprovalOutcome.denied) =>
          isChinese ? '你拒绝了' : 'You denied this',
      };

  String get prismDecisionLowRisk => isChinese ? '低风险' : 'Low risk';

  String prismDecisionCount(int count) =>
      isChinese ? '共 $count 次' : '$count in all';

  String get prismDecisionShow => isChinese ? '为什么' : 'Why';

  String get prismDecisionHide => isChinese ? '收起' : 'Hide';

  String get prismDecisionStop => isChinese ? '停止任务' : 'Stop the task';

  String get prismDecisionStopNote => isChinese
      ? '放行过的这一次收不回来，停止会拦住后面的步骤。想换个做法，直接在群里告诉助手。'
      : 'What was allowed cannot be taken back; stopping holds the steps after '
            'it. To change course, tell the Assistant in the room.';

  String get prismDecisionSettledNote => isChinese
      ? '这个任务已经结束，以上是当时的经过。'
      : 'This task has ended. The above is how it went.';

  /// The way from the question to the answer, one line a step.
  List<({String title, String body})> prismDecisionSteps(
    String agent,
    PrismApprovalDecision decision,
  ) {
    final wanted = decision.summary.isEmpty
        ? (isChinese ? '一次权限' : 'one permission')
        : decision.summary;
    final tools = decision.requestedTools.isEmpty
        ? ''
        : isChinese
        ? '（${decision.requestedTools.join('、')}）'
        : ' (${decision.requestedTools.join(', ')})';
    final byAssistant = decision.authority == PrismApprovalAuthority.assistant;
    return [
      (
        title: isChinese ? '请求' : 'Asked',
        body: isChinese ? '$agent：$wanted$tools' : '$agent: $wanted$tools',
      ),
      if (decision.authority == PrismApprovalAuthority.permissionMode)
        (
          title: isChinese ? '依据' : 'Basis',
          body: isChinese
              ? '派出任务时给了自动权限'
                    '${_quoted(decision.permissionMode)}，所以没有逐次询问你'
              : 'The task was sent out with automatic permission'
                    '${_quoted(decision.permissionMode)}, so you were not asked '
                    'each time',
        )
      else if (decision.lowRisk)
        (
          title: isChinese ? '把关' : 'Check',
          body: isChinese
              ? '只查看内容，不改文件也不运行命令，属于助手可以代批的范围'
              : 'It only looks: no file changes and no commands, which the '
                    'Assistant may settle',
        ),
      if (byAssistant || decision.reason.isNotEmpty)
        (
          title: isChinese ? '理由' : 'Reason',
          body: decision.reason.isEmpty
              ? (isChinese ? '没有说明' : 'None given')
              : decision.reason,
        ),
      if (decision.feasibility.isNotEmpty)
        (title: isChinese ? '可行性' : 'Feasibility', body: decision.feasibility),
      (
        title: isChinese ? '结果' : 'Result',
        body: switch (decision.outcome) {
          PrismApprovalOutcome.allowed =>
            isChinese
                ? '${prismDecisionHeadline(decision)}，只对这一次有效'
                : '${prismDecisionHeadline(decision)}, and only this once',
          _ => prismDecisionHeadline(decision),
        },
      ),
    ];
  }

  String _quoted(String mode) => mode.isEmpty
      ? ''
      : isChinese
      ? '（$mode）'
      : ' ($mode)';
}
