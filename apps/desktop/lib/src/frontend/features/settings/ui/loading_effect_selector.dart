import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/presentation/loading_effect_preference.dart';
import 'package:licoup/src/frontend/appearance/appearance_visuals.dart';
import 'package:licoup/src/frontend/appearance/loading_effect_catalog.dart';
import 'package:licoup/src/frontend/features/settings/ui/settings_preview_tile.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_motion/agent_waiting_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_effect.dart';

const _previewSize = Size(52, 28);

/// Picks the loading style from live previews.
///
/// Only the selected tile and the one under the pointer or keyboard focus
/// move, so the page does not turn into a wall of spinners.
class LoadingEffectSelector extends StatelessWidget {
  const LoadingEffectSelector({
    super.key,
    required this.selectedId,
    required this.onSelected,
  });

  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    return SettingsPreviewGrid(
      key: const Key('settings-loading-effect-selector'),
      title: strings.loadingAnimation,
      minTileWidth: 92,
      children: [
        _tile(
          id: LoadingEffectIds.theme,
          label: strings.loadingAnimationFollowsTheme,
          effect: loadingEffectForId(
            LoadingEffectIds.theme,
            themeEffectId: context.appearanceVisuals.loadingEffectId,
          ),
          selected: !LoadingEffectIds.styles.contains(selectedId),
        ),
        for (final effect in builtInLoadingEffects)
          _tile(
            id: effect.id,
            label: strings.isChinese
                ? effect.chineseLabel
                : effect.englishLabel,
            effect: effect,
            selected: effect.id == selectedId,
          ),
      ],
    );
  }

  Widget _tile({
    required String id,
    required String label,
    required LicoLoadingEffect effect,
    required bool selected,
  }) => SettingsPreviewTile(
    key: Key('settings-loading-effect-$id'),
    label: label,
    selected: selected,
    onPressed: () => onSelected(id),
    previewBuilder: (context, active) => SizedBox.fromSize(
      size: _previewSize,
      child: Center(
        child: AgentWaitingIndicator(
          size: _previewSize,
          effect: effect,
          animate: active,
        ),
      ),
    ),
  );
}
