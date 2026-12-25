import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/lico_typography.dart';

enum ComposerActivityEffect { breathing, pulse }

/// Runtime visual values. Geometry and functionality never enter this type.
class AppearanceVisuals extends ThemeExtension<AppearanceVisuals> {
  const AppearanceVisuals({
    this.useSystemFont = false,
    this.roundedIcons = false,
    this.motionScale = 1,
    this.surfaceOpacity = 1,
    this.glassFinish = false,
    this.siliconeFinish = false,
    this.raisedControls = false,
    this.composerActivityEffect = ComposerActivityEffect.breathing,
    this.loadingEffectId,
  });

  factory AppearanceVisuals.fromTokens(Map<String, String> tokens) =>
      AppearanceVisuals(
        useSystemFont: tokens['font-family'] == 'system',
        roundedIcons: tokens['icon-style'] == 'rounded',
        motionScale: double.tryParse(tokens['motion-scale'] ?? '') ?? 1,
        surfaceOpacity: double.tryParse(tokens['surface-opacity'] ?? '') ?? 1,
        glassFinish: tokens['component-finish'] == 'glass',
        siliconeFinish: tokens['component-finish'] == 'silicone',
        composerActivityEffect: tokens['composer-activity-effect'] == 'pulse'
            ? ComposerActivityEffect.pulse
            : ComposerActivityEffect.breathing,
        loadingEffectId: tokens['loading-effect'],
      );

  final bool useSystemFont;
  final bool roundedIcons;
  final double motionScale;
  final double surfaceOpacity;
  final bool glassFinish;

  /// Whether the theme's raised controls are silicone. The theme only names
  /// the material; [raisedControls] says whether it is in use.
  final bool siliconeFinish;

  /// Whether the active layout style gives primary controls thickness. Never
  /// a theme token: a layout style sets it for its own subtree.
  final bool raisedControls;
  final ComposerActivityEffect composerActivityEffect;

  /// The loading style a client that follows the theme draws.
  final String? loadingEffectId;

  /// The family this preset declares, or `null` when it declares none.
  ///
  /// A preset is one of two authorities on the interface family; the other is
  /// the user's font preference, which wins when it names a family. Neither of
  /// them is required for the interface to render: the platform's own face is
  /// the baseline.
  String? get presetFontFamily =>
      useSystemFont ? null : LicoTypography.bundledSansFamily;

  IconData iconFor(IconData icon) {
    if (!roundedIcons) {
      return switch (icon) {
        Icons.settings_rounded => Icons.settings_outlined,
        Icons.search_rounded => Icons.search_outlined,
        Icons.refresh_rounded => Icons.refresh_outlined,
        Icons.notifications_rounded => Icons.notifications_outlined,
        Icons.folder_rounded => Icons.folder_outlined,
        Icons.extension_rounded => Icons.extension_outlined,
        Icons.tune_rounded => Icons.tune_outlined,
        _ => icon,
      };
    }
    return switch (icon) {
      Icons.settings_outlined || Icons.settings => Icons.settings_rounded,
      Icons.search_outlined || Icons.search => Icons.search_rounded,
      Icons.refresh_outlined || Icons.refresh => Icons.refresh_rounded,
      Icons.notifications_outlined => Icons.notifications_rounded,
      Icons.folder_outlined => Icons.folder_rounded,
      Icons.extension_outlined => Icons.extension_rounded,
      Icons.tune_outlined || Icons.tune => Icons.tune_rounded,
      _ => icon,
    };
  }

  @override
  AppearanceVisuals copyWith({
    bool? useSystemFont,
    bool? roundedIcons,
    double? motionScale,
    double? surfaceOpacity,
    bool? glassFinish,
    bool? siliconeFinish,
    bool? raisedControls,
    ComposerActivityEffect? composerActivityEffect,
    String? loadingEffectId,
  }) => AppearanceVisuals(
    useSystemFont: useSystemFont ?? this.useSystemFont,
    roundedIcons: roundedIcons ?? this.roundedIcons,
    motionScale: motionScale ?? this.motionScale,
    surfaceOpacity: surfaceOpacity ?? this.surfaceOpacity,
    glassFinish: glassFinish ?? this.glassFinish,
    siliconeFinish: siliconeFinish ?? this.siliconeFinish,
    raisedControls: raisedControls ?? this.raisedControls,
    composerActivityEffect:
        composerActivityEffect ?? this.composerActivityEffect,
    loadingEffectId: loadingEffectId ?? this.loadingEffectId,
  );

  @override
  AppearanceVisuals lerp(covariant AppearanceVisuals? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

extension AppearanceVisualContext on BuildContext {
  AppearanceVisuals get appearanceVisuals =>
      Theme.of(this).extension<AppearanceVisuals>() ??
      const AppearanceVisuals();
}
