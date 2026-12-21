import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/generated/client_state.g.dart';
import 'package:licoup/src/platform/native_client/stream_observation_journal.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

import 'support/macos_startup_sandbox.dart';

void main() {
  for (final unavailable in [false, true]) {
    test(
      unavailable
          ? 'macOS startup keeps settings available and retries a blocked conversation store'
          : 'macOS startup hydrates Local alongside cold state reads',
      () async {
        final sandbox = await MacosStartupSandbox.create();
        final root = sandbox.root;
        final controller = ClientController(
          portableData: root,
          processContext: sandbox.context,
          streamObservationBackend: StreamObservationJournal(
            portableData: root,
          ),
        );
        addTearDown(controller.close);
        expect(
          (await root.dataHomeSelection()).source,
          DataHomeSelectionSource.defaultHome,
        );
        await root.dataDirectory();
        final panel = controller.clientConversationController;
        final blocked = sandbox.blocked;
        if (unavailable) await blocked.create(recursive: true);
        final startup = controller.hydrateConversationPanel();
        final loaded = unavailable
            ? expectLater(startup, throwsStateError)
            : startup;
        final settings = await controller.agentService.getClientState(
          const ClientStateGetRequest(
            collection: ClientStateCollection.settings,
          ),
        );
        expect(settings.document.content['items'], isEmpty);
        await loaded;
        if (unavailable) {
          expect(panel.catalogLoadFailed, isTrue);
          expect(panel.catalogAvailable, isFalse);
          expect(panel.failureStage, 'list');
          await blocked.delete();
          await controller.hydrateConversationPanel();
        }
        expect(panel.catalogAvailable, isTrue);
        expect(panel.failureCode, isEmpty);
        expect(
          panel.groupConversations.map((item) => item.id),
          contains(ClientConversation.defaultLocalAgentGroupId),
        );
        expect(panel.selectedConversationId, isEmpty);
        expect(sandbox.starts, [
          ['conversation', 'serve', '--stdio'],
        ]);
      },
      skip: MacosStartupSandbox.skip,
    );
  }
}
