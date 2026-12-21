import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/app.dart';
import 'package:licoup/src/composition/built_in_layout_composition.dart';
import 'package:licoup/src/composition/client_app_composition.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_participant_flow.dart';
import 'package:licoup/src/frontend/shell/client_shell.dart';

import 'support/macos_startup_sandbox.dart';

void main() {
  group('macOS production shell', () {
    late MacosStartupSandbox sandbox;
    setUp(() async {
      sandbox = await MacosStartupSandbox.create();
      await sandbox.blocked.create(recursive: true);
    });

    testWidgets(
      'cold shell retries the store and restores a Local message after restart',
      (tester) async {
        tester.view.physicalSize = const Size(980, 660);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final shell = find.byType(ClientShell);
        final retry = find.byKey(const Key('hydration-retry'));
        final refreshing = find.byKey(
          const Key('messaging-list-refresh-indicator'),
        );
        const localId = ClientConversation.defaultLocalAgentGroupId;
        final local = find.byKey(
          const Key('messaging-group-conversation-$localId'),
        );
        final detail = find.byKey(
          const Key('canonical-group-conversation-pane'),
        );
        const note = 'Test the local conversation history';
        final message = find.descendant(
          of: find.byType(MessagingParticipantFlow),
          matching: find.text(note, findRichText: true),
        );

        // Real subprocess I/O advances outside the widget binding's fake clock.
        Future<String> openLocal({required bool restart}) async {
          final controller = ClientAppComposition.createProductionController(
            layout: BuiltInLayoutComposition(),
            portableData: sandbox.root,
            processContext: sandbox.context,
          );
          final composition = ClientAppComposition(
            controller: controller,
            // The Flutter test host has no NSWorkspace event channel.
            systemReduceMotionChanges: const Stream<bool>.empty(),
          );
          final panel = controller.clientConversationController;
          Future<void> until(String stage, bool Function() ready) async {
            final elapsed = Stopwatch()..start();
            while (!ready()) {
              if (elapsed.elapsed > const Duration(seconds: 75)) {
                fail(
                  'Timed out during $stage (restart=$restart, '
                  'initialized=${composition.initialized}, '
                  'scanning=${controller.isScanningTargets}, '
                  'loading=${panel.loading}, sending=${panel.sending}, '
                  'events=${panel.events.length}, failure=${panel.failureCode}, '
                  'starts=${sandbox.starts.length})',
                );
              }
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 10)),
              );
              await tester.pump(const Duration(milliseconds: 10));
              expect(tester.takeException(), isNull);
            }
          }

          try {
            await tester.pumpWidget(
              LicoApp(compositionFactory: () => composition),
            );
            expect(shell, findsOneWidget);
            final firstShell = tester.element(shell);
            if (!restart) {
              await until(
                'retry button',
                () => retry.hitTestable().evaluate().isNotEmpty,
              );
              expect(panel.failureStage, 'list');
              expect(find.text('No available agents found'), findsNothing);
              expect(local, findsNothing);
              await tester.runAsync(() => sandbox.blocked.delete());
              await tester.tap(retry);
            }
            await until(
              'local row',
              () => local.hitTestable().evaluate().isNotEmpty,
            );
            expect(retry, findsNothing);
            if (!restart) expect(detail, findsNothing);
            if (detail.evaluate().isEmpty) await tester.tap(local);
            await until(
              'local detail and discovery',
              () =>
                  detail.evaluate().isNotEmpty &&
                  composition.initialized &&
                  !controller.isScanningTargets &&
                  refreshing.evaluate().isEmpty,
            );
            expect(tester.element(shell), same(firstShell));
            final group = panel.selectedConversation!;
            expect(group.id, localId);
            expect(group.memberships.single, same(group.localOwnerMembership));
            expect(group.assistantMembershipId, isEmpty);
            expect(group.strategyRevision, isEmpty);
            expect(group.activeAgentMemberships, isEmpty);
            final input = find.byKey(
              const Key('agent-conversation-composer-input'),
            );
            final editor = find.descendant(
              of: input,
              matching: find.byType(EditableText),
            );
            String draft() =>
                tester.widget<EditableText>(editor).controller.text;
            if (!restart) {
              expect(panel.events, isEmpty);
              expect(draft(), isEmpty);
              await tester.enterText(input, note);
              await tester.pump();
              expect(draft(), note);
              await tester.tap(
                find.byKey(const Key('agent-conversation-composer-send')),
              );
            }
            await until(
              'posted message',
              () =>
                  !panel.sending &&
                  (panel.events.isNotEmpty || panel.failureCode.isNotEmpty),
            );
            expect(panel.failureCode, isEmpty);
            expect(panel.liveTurns, isEmpty);
            final event = panel.events.single;
            expect(event.finalized, isTrue);
            expect(event.authorMembershipId, group.localOwnerMembership!.id);
            expect(event.parts.single.content, note);
            expect(message, findsOneWidget);
            expect(
              draft(),
              isEmpty,
              reason: restart
                  ? 'Restart restored a sent draft without any new input'
                  : 'Accepted local message remained in the composer',
            );
            expect(refreshing, findsNothing);
            // Contact discovery also opens independent history readers.
            expect(
              sandbox.starts.where(
                (args) =>
                    args.length >= 2 &&
                    args[0] == 'conversation' &&
                    args[1] == 'serve',
              ),
              [
                ['conversation', 'serve', '--stdio'],
              ],
            );
            return event.id;
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            var disposed = false;
            final closing = composition.dispose().whenComplete(
              () => disposed = true,
            );
            await until('composition disposal', () => disposed);
            await closing;
          }
        }

        final original = await openLocal(restart: false);
        expect(original, isNotEmpty);
        await tester.runAsync(sandbox.stopHost);
        sandbox = sandbox.reopen();
        expect(await openLocal(restart: true), original);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }, skip: MacosStartupSandbox.skip);
}
