import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/backend/features/settings/services/migration_service.dart';
import 'package:licoup/src/composition/migration_available_banner.dart';
import 'package:licoup/src/contracts/agent_command_runner.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: LicoStrings.supportedLocales,
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    home: Scaffold(body: child),
  );

  testWidgets('shows banner for pending migrations and imports data on tap', (
    tester,
  ) async {
    final runner = _FakeRunner((args) async {
      if (args.length >= 2 && args[0] == 'migrate' && args[1] == 'status') {
        return {
          'schemaVersion': 'licoup.migrate.status.v1',
          'pendingMigrations': [
            {'domain': 'conversation', 'fromGeneration': '20', 'itemCount': 7},
          ],
        };
      }
      if (args.length >= 2 && args[0] == 'migrate' && args[1] == 'run') {
        return {
          'schemaVersion': 'licoup.migrate.run.v1',
          'ok': true,
          'patchVersion': '1.0.0',
          'migratedDomains': ['conversation'],
        };
      }
      return {'ok': true};
    });
    var refreshed = 0;

    await tester.pumpWidget(
      wrap(
        MigrationAvailableBanner(
          enabled: true,
          migrationService: MigrationService(runner: runner),
          onRefreshConversations: () async {
            refreshed += 1;
          },
          child: const Text('shell-body'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('migration-available-banner')), findsOneWidget);
    expect(find.textContaining('7'), findsOneWidget);
    expect(find.byKey(const Key('migration-run-action')), findsOneWidget);
    expect(find.byKey(const Key('migration-dismiss-action')), findsOneWidget);

    await tester.tap(find.byKey(const Key('migration-run-action')));
    await tester.pumpAndSettle();

    expect(refreshed, 1);
    expect(runner.calls, anyElement(equals(const ['migrate', 'run'])));
    expect(find.byKey(const Key('migration-available-banner')), findsNothing);
  });

  testWidgets('dismiss hides banner and calls migrate dismiss', (tester) async {
    final runner = _FakeRunner((args) async {
      if (args.length >= 2 && args[0] == 'migrate' && args[1] == 'status') {
        return {
          'schemaVersion': 'licoup.migrate.status.v1',
          'pendingMigrations': [
            {'domain': 'conversation', 'fromGeneration': '19'},
          ],
        };
      }
      return {'ok': true};
    });

    await tester.pumpWidget(
      wrap(
        MigrationAvailableBanner(
          enabled: true,
          migrationService: MigrationService(runner: runner),
          onRefreshConversations: () async {},
          child: const Text('shell-body'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('migration-available-banner')), findsOneWidget);
    await tester.tap(find.byKey(const Key('migration-dismiss-action')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('migration-available-banner')), findsNothing);
    expect(
      runner.calls,
      anyElement(
        equals(const [
          'migrate',
          'dismiss',
          '--domain',
          'conversation',
          '--from',
          '19',
        ]),
      ),
    );
  });

  testWidgets('degrades silently when migrate status fails', (tester) async {
    final runner = _FakeRunner((_) async => throw Exception('unavailable'));

    await tester.pumpWidget(
      wrap(
        MigrationAvailableBanner(
          enabled: true,
          migrationService: MigrationService(runner: runner),
          onRefreshConversations: () async {},
          child: const Text('shell-body'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('shell-body'), findsOneWidget);
    expect(find.byKey(const Key('migration-available-banner')), findsNothing);
  });
}

final class _FakeRunner implements AgentCommandRunner {
  _FakeRunner(this._handler);

  final Future<Map<String, dynamic>> Function(List<String> args) _handler;
  final calls = <List<String>>[];

  @override
  Future<Map<String, dynamic>> runCli(List<String> args) {
    calls.add(List<String>.from(args));
    return _handler(args);
  }

  @override
  Future<Map<String, dynamic>> runCliWithStdin(
    List<String> args,
    String stdinText,
  ) => runCli(args);

  @override
  Stream<Map<String, dynamic>> streamCliJsonLines(List<String> args) =>
      const Stream.empty();

  @override
  Stream<Map<String, dynamic>> streamCliJsonLinesWithStdin(
    List<String> args,
    String stdinText,
  ) => const Stream.empty();
}
