import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation_failure_notice.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

Widget _wrapNotice({
  required Locale locale,
  required AgentConversationMessage message,
}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: LicoStrings.supportedLocales,
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    theme: buildLicoTheme(),
    home: Scaffold(
      body: ConversationFailureNotice(
        message: message,
        target: TargetCandidate(
          target: 'antigravity',
          label: 'Antigravity',
          kind: 'cli',
          status: TargetCandidateStatus.detected,
          configured: true,
          confidence: 1.0,
          adapterStatus: 'implemented',
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'renders localized Desktop-only message instead of raw JSON in Chinese and English',
    (tester) async {
      final diagnosticJson = jsonEncode({
        'code': 'antigravity_cli_turn_failed',
        'stage': 'turn/execute',
        'recovery': 'review_terminal_result',
        'message':
            'This conversation cannot be resumed by Antigravity CLI (Desktop-only or missing CLI trajectory). Start a new Antigravity conversation instead.',
      });
      final message = AgentConversationMessage(
        id: 'diag-1',
        role: 'error',
        text: diagnosticJson,
        createdAt: '',
        layer: AgentConversationSemanticLayer.execution,
        cardType: 'diagnostic',
        cardTitle: 'dispatch.turn.failed',
      );

      await tester.pumpWidget(
        _wrapNotice(locale: const Locale('zh'), message: message),
      );
      expect(find.textContaining('桌面端'), findsOneWidget);
      expect(find.textContaining('{'), findsNothing);
      expect(find.textContaining('"stage"'), findsNothing);

      await tester.pumpWidget(
        _wrapNotice(locale: const Locale('en'), message: message),
      );
      expect(find.textContaining('Antigravity Desktop'), findsOneWidget);
      expect(find.textContaining('{'), findsNothing);
    },
  );

  testWidgets('redacts local paths and avoids raw JSON for generic errors', (
    tester,
  ) async {
    final message = AgentConversationMessage(
      id: 'diag-2',
      role: 'error',
      text: jsonEncode({
        'code': 'codex_turn_failed',
        'stage': 'turn/execute',
        'message': 'Failed reading /Users/fixture/private/file.txt',
      }),
      createdAt: '',
      layer: AgentConversationSemanticLayer.execution,
      cardType: 'diagnostic',
      cardTitle: 'dispatch.turn.failed',
    );

    await tester.pumpWidget(
      _wrapNotice(locale: const Locale('en'), message: message),
    );
    expect(find.text('Failed reading [path]'), findsOneWidget);
    expect(find.textContaining('/Users/fixture'), findsNothing);
    expect(find.textContaining('{'), findsNothing);
  });
}
