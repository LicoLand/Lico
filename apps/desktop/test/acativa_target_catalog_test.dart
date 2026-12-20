import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/features/agents/acativa/acativa_target_catalog.dart';
import 'package:licoup/src/application/features/agents/conversation/conversation_runtime_options.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/acativa_renderer_models.dart'
    show AgentOrchestrationModelCatalog;

TargetCandidate _target({
  required String id,
  required List<Map<String, dynamic>> models,
}) {
  return TargetCandidate(
    target: id,
    label: id,
    kind: 'cli',
    status: 'detected',
    configured: true,
    confidence: 1,
    binaryPath: '/synthetic/bin/$id',
    adapterStatus: 'implemented',
    adapterCapabilities: const {'conversationDriver': 'implemented'},
    modelCatalog: {'models': models},
  );
}

void main() {
  for (final hint in [
    '',
    'defaultReasoningEffort',
    'default_reasoning_effort',
  ]) {
    test('effort hints require an explicit native default: $hint', () {
      final target = _target(
        id: 'codex',
        models: [
          {
            'name': 'model-a',
            'reasoningEfforts': ['low', 'medium', 'high'],
            if (hint.isNotEmpty) hint: 'high',
          },
          {
            'name': 'model-b',
            'reasoningEfforts': ['off', 'high'],
          },
        ],
      );
      final renderer = AgentOrchestrationModelCatalog(target);
      for (final model in ['model-a', 'model-b', '']) {
        final expected = hint.isNotEmpty && model == 'model-a' ? 'high' : '';
        expect(
          agentOrchestrationDefaultReasoningEffortForModel(target, model),
          expected,
        );
        expect(
          conversationDefaultReasoningEffortForModel(target, model),
          expected,
        );
        expect(renderer.defaultReasoningEffort(model), expected);
      }
    });
  }
  test(
    'adapter capability defaults and builtin-only snapshots are not scanned options',
    () {
      final target = TargetCandidate(
        target: 'codex',
        label: 'Codex',
        kind: 'cli',
        status: 'detected',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
        adapterCapabilities: const {
          'models': ['synthetic-fallback'],
        },
        modelCatalog: const {
          'sources': ['builtin-fallback'],
          'models': [
            {'name': 'stale'},
          ],
        },
      );
      expect(agentOrchestrationCommanderModels(target), isEmpty);
      expect(
        agentOrchestrationCommanderModels(
          target.withModelCatalog({
            'models': [
              {'id': 'stale', 'source': 'builtin-fallback'},
              {'id': 'scanned'},
            ],
          }),
        ),
        ['scanned'],
      );
    },
  );
  test('Assistant catalog includes detected Codex and DeepSeek Harness', () {
    final targets = agentOrchestrationCommanderTargets([
      _target(id: 'codex', models: const []),
      _target(id: 'deepseek-harness', models: const []),
    ]);

    expect(targets.map((target) => target.target), [
      'codex',
      'deepseek-harness',
    ]);
  });

  test('Claude Code exposes the configured current model unchanged', () {
    final target = _target(
      id: 'claude-code',
      models: const [
        {
          'name': 'deepseek-v4-flash',
          'displayName': 'DeepSeek V4 Flash',
          'providerId': 'deepseek',
          'provider': 'DeepSeek',
        },
      ],
    );
    expect(agentOrchestrationCommanderModels(target), ['deepseek-v4-flash']);
    expect(
      agentOrchestrationModelDisplayName(target, 'deepseek-v4-flash'),
      'DeepSeek V4 Flash',
    );
  });

  test('Pi keeps provider-qualified selectors behind concise labels', () {
    final target = _target(
      id: 'pi',
      models: const [
        {
          'name': 'provider/model-a',
          'displayName': 'Model A',
          'providerId': 'provider',
          'provider': 'Provider',
        },
      ],
    );

    expect(agentOrchestrationCommanderModels(target), ['provider/model-a']);
    expect(
      agentOrchestrationModelDisplayName(target, 'provider/model-a'),
      'Model A',
    );
  });

  test('empty effort catalogs omit the independent reasoning dimension', () {
    final copilot = _target(
      id: 'copilot',
      models: const [
        {
          'name': 'fable-5-1m-medium',
          'displayName': 'Fable 5 1M Medium',
          'reasoningEfforts': <String>[],
        },
      ],
    );
    expect(
      agentOrchestrationReasoningEffortsForModel(copilot, 'fable-5-1m-medium'),
      isEmpty,
    );
    expect(agentOrchestrationReasoningEffortsFor(copilot), isEmpty);
    expect(
      agentOrchestrationDefaultReasoningEffortForModel(
        copilot,
        'fable-5-1m-medium',
      ),
      isEmpty,
    );
  });

  test('models are grouped by catalog provider metadata', () {
    final target = _target(
      id: 'opencode',
      models: const [
        {
          'name': 'opaque-one/model-a',
          'displayName': 'Model A',
          'providerId': 'opaque-one',
          'provider': 'Provider One',
        },
        {
          'name': 'opaque-two/model-b',
          'displayName': 'Model B',
          'providerId': 'opaque-two',
          'provider': 'Provider Two',
        },
        {
          'name': 'opaque-one/model-c',
          'displayName': 'Model C',
          'providerId': 'opaque-one',
          'provider': 'Provider One',
        },
      ],
    );

    final groups = agentOrchestrationCommanderModelGroups(target);
    expect(groups, hasLength(2));
    expect(groups[0].providerId, 'opaque-one');
    expect(groups[0].providerLabel, 'Provider One');
    expect(groups[0].models, ['opaque-one/model-a', 'opaque-one/model-c']);
    expect(groups[1].providerId, 'opaque-two');
    expect(groups[1].providerLabel, 'Provider Two');
    expect(groups[1].models, ['opaque-two/model-b']);
  });
}
