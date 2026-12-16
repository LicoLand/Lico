import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_group_mosaic_avatar.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/mascot/mascot_catalog.dart';
import 'package:licoup/src/frontend/shared/ui/agent_brand_icon.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

void main() {
  test('group count uses singular only for one member in English', () {
    final english = LicoStrings.forPreference('en');
    final chinese = LicoStrings.forPreference('zh');
    expect(english.groupConversationMemberCount(0), '0 members');
    expect(english.groupConversationMemberCount(1), '1 member');
    expect(english.groupConversationMemberCount(2), '2 members');
    expect(chinese.groupConversationMemberCount(1), '1 位成员');
    expect(chinese.groupConversationMemberCount(2), '2 位成员');
  });

  testWidgets('one member fills the avatar until another member joins', (
    tester,
  ) async {
    final agent = TargetCandidate(
      target: 'hermes',
      label: 'Hermes Agent',
      kind: 'cli',
      status: TargetCandidateStatus.detected,
      configured: true,
      confidence: 1,
      adapterStatus: 'implemented',
    );
    Future<void> show({required bool owner, required bool withAgent}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: buildLicoTheme(),
            home: Center(
              child: MessagingGroupMosaicAvatar(
                extent: 46,
                hasLocalOwner: owner,
                selfMascotId: 'berry',
                rosterTargets: [if (withAgent) agent],
              ),
            ),
          ),
        );

    final avatar = find.byType(MessagingGroupMosaicAvatar);
    final mascot = find.byType(MascotImage);
    final brand = find.byType(AgentBrandIcon);
    await show(owner: true, withAgent: false);
    final frame = tester.getRect(avatar);
    expect(tester.getRect(mascot), frame);

    await show(owner: true, withAgent: true);
    expect(tester.getTopLeft(mascot), frame.topLeft);
    expect(tester.getSize(mascot), const Size.square(22.5));
    expect(tester.getTopRight(brand), frame.topRight);

    await show(owner: false, withAgent: true);
    expect(tester.getCenter(brand), frame.center);

    await show(owner: false, withAgent: false);
    expect(find.byIcon(Icons.groups_2_rounded), findsOneWidget);
  });
}
