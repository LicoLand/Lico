import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/appearance/appearance_preset_config.dart';
import 'package:licoup/src/frontend/shared/ui/lico_list_typography.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

void main() {
  test('on paper only the selected index row is bold', () {
    final ramp = LicoListTypeRamp.baseline(
      licoColorsFor(
        AppearancePresetIds.taroWaffle,
        platformBrightness: Brightness.light,
      ),
    );
    expect(ramp.indexLabel.fontWeight, FontWeight.w400);
    expect(ramp.denseIndexLabel.fontWeight, FontWeight.w400);
    expect(ramp.indexLabelSelected.fontWeight, FontWeight.w600);
    expect(ramp.denseIndexLabelSelected.fontWeight, FontWeight.w700);
  });

  test('the ungraded dark ramp keeps its index weights', () {
    final ramp = LicoListTypeRamp.baseline(
      licoColorsFor(
        AppearancePresetIds.starlitGold,
        platformBrightness: Brightness.dark,
      ),
    );
    expect(ramp.indexLabel.fontWeight, FontWeight.w600);
    expect(ramp.denseIndexLabel.fontWeight, FontWeight.w500);
  });
}
