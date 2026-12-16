import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/contracts/agent_usage_models.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_usage_formatters.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_usage_panel_widgets.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_usage_timeline/agent_usage_token_breakdown.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_usage_timeline_data.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

const _swe = 'cognition/swe-2.1';
const _astra63 = 'openai/gpt-6.3-astra';
const _astra6 = 'openai/gpt-6-astra';
const _kimi = 'moonshotai/kimi-k3';
const _agents = {'devin', 'codex', 'factory', 'kimi-code'};

/// One synthetic day of native `modelTokenUsage` for one model.
typedef _Day = ({
  int offset,
  String model,
  String name,
  int total,
  Map<String, int> variants,
  int? unattributed,
});

final List<(String, List<_Day>)> _history = [
  (
    'devin',
    [
      (
        offset: 0,
        model: _swe,
        name: 'SWE-2.1',
        total: 600,
        variants: {'high': 300, 'medium': 200, 'max': 100},
        unattributed: null,
      ),
      (
        offset: 20,
        model: _swe,
        name: 'SWE-2.1',
        total: 400,
        variants: {'high': 400},
        unattributed: null,
      ),
      (
        offset: 0,
        model: _astra63,
        name: 'GPT-6.3 Astra',
        total: 100,
        variants: {'high+fusion:swe-2-flash-high': 100},
        unattributed: null,
      ),
    ],
  ),
  (
    'codex',
    [
      (
        offset: 0,
        model: _astra63,
        name: 'GPT-6.3 Astra',
        total: 1000,
        variants: {'xhigh': 600, 'medium': 300},
        unattributed: 100,
      ),
      (
        offset: 50,
        model: _astra63,
        name: 'GPT-6.3 Astra',
        total: 500,
        variants: {'high': 500},
        unattributed: null,
      ),
    ],
  ),
  (
    'factory',
    [
      (
        offset: 5,
        model: _astra63,
        name: 'GPT-6.3 Astra',
        total: 400,
        variants: {'off': 150},
        unattributed: 250,
      ),
      (
        offset: 0,
        model: _astra6,
        name: 'GPT-6 Astra',
        total: 300,
        variants: {'high+fast': 200, 'high': 100},
        unattributed: null,
      ),
    ],
  ),
  (
    'kimi-code',
    [
      (
        offset: 0,
        model: _kimi,
        name: 'Kimi K3',
        total: 500,
        variants: {'256k': 300},
        unattributed: 200,
      ),
      // A retained day written before the native variant block existed.
      (
        offset: 80,
        model: _kimi,
        name: 'Kimi K3',
        total: 1000,
        variants: const {},
        unattributed: null,
      ),
    ],
  ),
];

String _dateKey(DateTime anchor, int offset) {
  final day = DateTime(anchor.year, anchor.month, anchor.day - offset);
  return '${day.year}-${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

AgentUsageReport _report(
  DateTime anchor, {
  List<String> warnings = const [],
  List<(String, List<_Day>)>? history,
}) {
  return AgentUsageReport.fromAgents(
    generatedAt: anchor.toUtc().toIso8601String(),
    warnings: warnings,
    agents: [
      for (final (agentId, days) in history ?? _history)
        AgentUsageAgentSummary(
          agentId: agentId,
          label: agentId,
          status: 'detected',
          confidence: 'high',
          history: {
            'totalTokens': days.fold<int>(0, (sum, day) => sum + day.total),
            'dailyUsage': [
              for (final offset in days.map((day) => day.offset).toSet())
                {
                  'date': _dateKey(anchor, offset),
                  'totalTokens': days
                      .where((day) => day.offset == offset)
                      .fold<int>(0, (sum, day) => sum + day.total),
                  'modelTokenUsage': {
                    for (final day in days.where((d) => d.offset == offset))
                      day.model: {
                        'displayName': day.name,
                        'totalTokens': day.total,
                        if (day.variants.isNotEmpty)
                          'variants': {
                            for (final entry in day.variants.entries)
                              entry.key: {'totalTokens': entry.value},
                          },
                        if (day.unattributed != null)
                          'unattributedVariantUsage': {
                            'totalTokens': day.unattributed,
                          },
                      },
                  },
                },
            ],
          },
        ),
    ],
  );
}

AgentUsageTimelineData _timeline(DateTime anchor, int days) =>
    buildAgentUsageTimelineData(
      _report(anchor),
      AgentUsageChartGrouping.model,
      _agents,
      anchor: anchor,
      displayDayCount: days,
    );

Map<String, double> _variantTotals(AgentUsageTimelineData data, String key) => {
  for (final share in agentUsageModelVariantShares(data.modelSources[key]!))
    share.key: share.totalTokens,
};

Widget _app(Widget body, {bool chinese = false, bool light = false}) =>
    MaterialApp(
      locale: Locale(chinese ? 'zh' : 'en'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildLicoTheme(
        presetId: light ? 'lico-taro-waffle' : 'lico-starlit-gold',
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: body,
        ),
      ),
    );

Widget _charts(
  AgentUsageReport report, {
  int windowDays = 90,
  ValueChanged<int>? onWindowChanged,
}) => AgentUsageCharts(
  report: report,
  detectedAgentIds: _agents,
  windowDays: windowDays,
  windowBusy: false,
  onWindowChanged: onWindowChanged ?? (_) {},
);

Future<void> _showModels(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('agent-usage-grouping-model')));
  await tester.pumpAndSettle();
}

Future<void> _expand(WidgetTester tester, String model) async {
  final toggle = find.byKey(ValueKey('usage-model-expand-$model'));
  await tester.ensureVisible(toggle);
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

Finder _inVariants(String model, String text) => find.descendant(
  of: find.byKey(ValueKey('usage-model-variants-$model')),
  matching: find.text(text),
);

void main() {
  test('variant keys format into readable effort and sub-variant labels', () {
    const expected = {
      'minimal': 'Minimal',
      'low': 'Low',
      'medium': 'Medium',
      'high': 'High',
      'xhigh': 'Extra High',
      'extra_high': 'Extra High',
      'extra-high': 'Extra High',
      'max': 'Max',
      'ultra': 'Ultra',
      'fast': 'Fast',
      'high+fast': 'High · Fast',
      '256k': '256K',
      'high+256k': 'High · 256K',
      '1m': '1M',
      'high+1m': 'High · 1M',
      'highspeed': 'Highspeed',
      'lightning': 'Lightning',
      'fusion:swe-2-flash-high': 'Fusion (SWE-2 Flash High)',
      'high+fusion:swe-2-flash-high': 'High · Fusion (SWE-2 Flash High)',
      'persistent': 'Persistent',
      'off': 'Off',
      'research-high': 'Research High',
      'Extra High Fast': 'Extra High Fast',
    };
    for (final entry in expected.entries) {
      expect(
        formatAgentUsageVariantLabel(entry.key),
        entry.value,
        reason: entry.key,
      );
    }
  });

  test('7, 30 and 90 day windows keep native keys and exact variant sums', () {
    final anchor = DateTime(2026, 12, 17);
    const expectedTotals = {
      7: {_swe: 600.0, _astra63: 1500.0, _astra6: 300.0, _kimi: 500.0},
      30: {_swe: 1000.0, _astra63: 1500.0, _astra6: 300.0, _kimi: 500.0},
      90: {_swe: 1000.0, _astra63: 2000.0, _astra6: 300.0, _kimi: 1500.0},
    };
    for (final MapEntry(key: days, value: totals) in expectedTotals.entries) {
      final data = _timeline(anchor, days);
      expect(data.shareSeriesLabels.toSet(), totals.keys.toSet());
      expect(data.seriesTotals, totals, reason: '$days days');
      for (final model in totals.keys) {
        final variants = _variantTotals(data, model);
        expect(
          variants.values.fold<double>(0, (sum, value) => sum + value),
          data.totalFor(model),
          reason: '$model over $days days',
        );
      }
    }

    final full = _timeline(anchor, 90);
    final astra = agentUsageModelVariantShares(full.modelSources[_astra63]!);
    expect(astra.map((share) => share.key), [
      'xhigh',
      'high',
      'medium',
      'off',
      'high+fusion:swe-2-flash-high',
      agentUsageUnspecifiedVariantKey,
    ]);
    expect(astra.last.totalTokens, 350);
    expect(_variantTotals(full, _kimi), {
      '256k': 300,
      agentUsageUnspecifiedVariantKey: 1200,
    });
    expect(_variantTotals(full, _swe), {
      'high': 700,
      'medium': 200,
      'max': 100,
    });
    expect(full.modelSources[_swe]!.map((source) => source.agentId), ['devin']);
  });

  test(
    '65 billion tokens survive parsing, copying, addition and variant shares',
    () {
      const total = 65_000_000_000;
      final totals = AgentUsageTokenTotals.fromJson({
        'promptTokens': 50_000_000_000,
        'cachedInputTokens': 30_000_000_000,
        'completionTokens': 15_000_000_000,
        'totalTokens': total,
      });
      expect(totals.totalTokens, total);
      expect(totals.promptTokens, 50_000_000_000);
      expect(totals.cachedInputTokens, 30_000_000_000);
      expect(totals.completionTokens, 15_000_000_000);
      expect(totals.copyWith(totalTokens: total).totalTokens, total);
      expect((totals + totals).totalTokens, 130_000_000_000);
      final totalOnly = AgentUsageTokenTotals.fromJson({'totalTokens': total});
      expect(totalOnly.totalTokens, total);
      expect((totalOnly + totals).totalTokens, 130_000_000_000);
      final anchor = DateTime(2026, 12, 17);
      final report = _report(
        anchor,
        history: [
          (
            'codex',
            [
              (
                offset: 0,
                model: _astra63,
                name: 'GPT-6.3 Astra',
                total: total,
                variants: {'high': 40_000_000_000, 'medium': 15_000_000_000},
                unattributed: 10_000_000_000,
              ),
            ],
          ),
        ],
      );
      final data = buildAgentUsageTimelineData(
        report,
        AgentUsageChartGrouping.model,
        _agents,
        anchor: anchor,
        displayDayCount: 90,
      );
      expect(data.totalFor(_astra63), total);
      final variants = _variantTotals(data, _astra63);
      expect(variants, {
        'high': 40_000_000_000,
        'medium': 15_000_000_000,
        agentUsageUnspecifiedVariantKey: 10_000_000_000,
      });
      expect(variants.values.reduce((a, b) => a + b), total);
    },
  );

  test('sources without any variant produce no variant breakdown', () {
    final shares = agentUsageModelVariantShares(const [
      AgentUsageModelSource(
        agentId: 'opencode',
        label: 'OpenCode',
        usage: AgentUsageModelTokens(
          totalTokens: 40,
          breakdown: AgentUsageTokenBreakdown.unavailable(totalTokens: 40),
        ),
      ),
    ]);
    expect(shares, isEmpty);
  });

  test('request-only variants keep request counts without tokens', () {
    final shares = agentUsageModelVariantShares(const [
      AgentUsageModelSource(
        agentId: 'copilot',
        label: 'GitHub Copilot',
        usage: AgentUsageModelTokens(
          totalTokens: 0,
          requestCount: 5,
          breakdown: AgentUsageTokenBreakdown.unavailable(totalTokens: 0),
          variants: {
            'high': AgentUsageModelVariant(
              label: 'high',
              totalTokens: 0,
              requestCount: 3,
            ),
          },
        ),
      ),
    ]);
    expect(shares.map((share) => (share.key, share.totalTokens)), [
      ('high', 0),
      (agentUsageUnspecifiedVariantKey, 0),
    ]);
    expect(shares.map((share) => share.requestCount), [3, 2]);
  });

  for (final light in [false, true]) {
    testWidgets(
      'single-agent multi-effort model expands into source and effort rows '
      '(${light ? 'light' : 'dark'})',
      (tester) async {
        final anchor = DateTime.now();
        await tester.pumpWidget(_app(_charts(_report(anchor)), light: light));
        await _showModels(tester);

        expect(
          find.byKey(const ValueKey('usage-model-breakdown-$_swe')),
          findsNothing,
        );
        await _expand(tester, _swe);

        expect(
          find.byKey(const ValueKey('usage-source-segment-$_swe-devin')),
          findsOneWidget,
        );
        expect(find.text('Sources'), findsOneWidget);
        expect(find.text('Effort & variants'), findsOneWidget);
        expect(_inVariants(_swe, 'High'), findsOneWidget);
        expect(_inVariants(_swe, '700 · 70%'), findsOneWidget);
        expect(_inVariants(_swe, 'Medium'), findsOneWidget);
        expect(_inVariants(_swe, '200 · 20%'), findsOneWidget);
        expect(_inVariants(_swe, 'Max'), findsOneWidget);
        expect(_inVariants(_swe, '100 · 10%'), findsOneWidget);
        expect(_inVariants(_swe, 'Unspecified'), findsNothing);
        expect(tester.takeException(), isNull);

        await _expand(tester, _swe);
        expect(
          find.byKey(const ValueKey('usage-model-breakdown-$_swe')),
          findsNothing,
        );
      },
    );
  }

  testWidgets('reduced motion expands, collapses and reopens GPT-6.3 Astra', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: _charts(_report(DateTime.now())),
        ),
      ),
    );
    await _showModels(tester);
    final breakdown = find.byKey(
      const ValueKey('usage-model-breakdown-$_astra63'),
    );
    expect(breakdown, findsNothing);
    for (final expanded in [true, false, true]) {
      await _expand(tester, _astra63);
      expect(tester.takeException(), isNull);
      expect(breakdown, expanded ? findsOneWidget : findsNothing);
      if (!expanded) continue;
      for (final agent in ['codex', 'factory', 'devin']) {
        expect(
          find.byKey(ValueKey('usage-source-segment-$_astra63-$agent')),
          findsOneWidget,
        );
      }
      expect(_inVariants(_astra63, 'Extra High'), findsOneWidget);
      expect(_inVariants(_astra63, '600 · 30%'), findsOneWidget);
      expect(_inVariants(_astra63, 'Unspecified'), findsOneWidget);
      expect(_inVariants(_astra63, '350 · 18%'), findsOneWidget);
    }
  });

  testWidgets(
    'multi-agent models show compound variants and the Unspecified bucket',
    (tester) async {
      await tester.pumpWidget(_app(_charts(_report(DateTime.now()))));
      await _showModels(tester);

      await _expand(tester, _astra63);
      for (final agent in ['codex', 'factory', 'devin']) {
        expect(
          find.byKey(ValueKey('usage-source-segment-$_astra63-$agent')),
          findsOneWidget,
        );
      }
      expect(_inVariants(_astra63, 'Extra High'), findsOneWidget);
      expect(_inVariants(_astra63, 'Off'), findsOneWidget);
      expect(
        _inVariants(_astra63, 'High · Fusion (SWE-2 Flash High)'),
        findsOneWidget,
      );
      expect(_inVariants(_astra63, 'Unspecified'), findsOneWidget);
      expect(_inVariants(_astra63, '350 · 18%'), findsOneWidget);

      await _expand(tester, _kimi);
      expect(_inVariants(_kimi, '256K'), findsOneWidget);
      expect(_inVariants(_kimi, '300 · 20%'), findsOneWidget);
      expect(_inVariants(_kimi, 'Unspecified'), findsOneWidget);
      expect(_inVariants(_kimi, '1.2K · 80%'), findsOneWidget);

      await _expand(tester, _astra6);
      expect(_inVariants(_astra6, 'High · Fast'), findsOneWidget);
      expect(_inVariants(_astra6, 'High'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('window switching keeps the expanded model keyed and summed', (
    tester,
  ) async {
    final report = _report(DateTime.now());
    await tester.pumpWidget(_app(_charts(report)));
    await _showModels(tester);
    await _expand(tester, _kimi);
    expect(_inVariants(_kimi, 'Unspecified'), findsOneWidget);
    expect(_inVariants(_kimi, '1.2K · 80%'), findsOneWidget);

    await tester.pumpWidget(_app(_charts(report, windowDays: 7)));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('usage-model-breakdown-$_kimi')),
      findsOneWidget,
    );
    expect(_inVariants(_kimi, '300 · 60%'), findsOneWidget);
    expect(_inVariants(_kimi, '200 · 40%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Chinese captions and the Unspecified bucket are localized', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_charts(_report(DateTime.now())), chinese: true),
    );
    await _showModels(tester);
    await _expand(tester, _kimi);
    expect(find.text('Agent 来源'), findsOneWidget);
    expect(find.text('思考强度与变体'), findsOneWidget);
    expect(_inVariants(_kimi, '未标注'), findsOneWidget);
  });

  for (final chinese in [false, true]) {
    testWidgets(
      'internal scan noise is hidden and history read failures are labeled '
      '(${chinese ? 'zh' : 'en'})',
      (tester) async {
        final label = chinese
            ? '部分 Agent 历史记录读取失败'
            : 'Failed to read some Agent history records';
        final unrecognized = chinese
            ? '用量统计存在未识别警告'
            : 'Unrecognized usage warning';
        await tester.pumpWidget(
          _app(
            _charts(
              _report(
                DateTime.now(),
                warnings: const [
                  'excluded_generated_task_logs',
                  'openclaw_gateway_usage_query_failed',
                  'symlink_not_followed',
                  'agent_history_read_failed',
                ],
              ),
            ),
            chinese: chinese,
          ),
        );
        expect(find.text(label), findsOneWidget);
        expect(find.textContaining(unrecognized), findsNothing);

        await tester.pumpWidget(
          _app(
            _charts(
              _report(
                DateTime.now(),
                warnings: const [
                  'excluded_generated_task_logs',
                  'openclaw_gateway_usage_query_failed',
                ],
              ),
            ),
            chinese: chinese,
          ),
        );
        expect(find.textContaining(unrecognized), findsNothing);
        expect(find.textContaining(label), findsNothing);
      },
    );
  }

  test('noise filter keeps real labeled read failures visible', () {
    expect(
      agentUsageWarningIsInternalNoise('excluded_generated_task_logs'),
      isTrue,
    );
    expect(
      agentUsageWarningIsInternalNoise('openclaw_gateway_usage_query_failed'),
      isTrue,
    );
    expect(
      agentUsageWarningIsInternalNoise('agent_history_read_failed'),
      isFalse,
    );
    expect(
      agentUsageWarningIsInternalNoise('native_usage_source_read_failed'),
      isFalse,
    );
  });
}
