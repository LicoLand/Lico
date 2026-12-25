import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';

/// What the user chose to see behind the interface.
///
/// The theme only says what it would paint itself; whether that is what the
/// ground shows is decided here, for whichever theme is active.
final class LicoWallpaperScope extends InheritedWidget {
  const LicoWallpaperScope({
    super.key,
    this.wallpaperId = WallpaperIds.theme,
    this.imported,
    required super.child,
  });

  final String wallpaperId;

  /// The imported wallpaper [wallpaperId] names, when it is on this device.
  final ImportedWallpaper? imported;

  static LicoWallpaperScope? _maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LicoWallpaperScope>();

  static ImportedWallpaper? importedOf(BuildContext context) =>
      _maybeOf(context)?.imported;

  /// The plain color the user chose, as they chose it.
  static Color? colorOf(BuildContext context) =>
      _colorFor(_maybeOf(context)?.wallpaperId);

  static Color? _colorFor(String? id) =>
      switch (id == null ? null : WallpaperIds.colorOf(id)) {
        final int rgb => Color(0xFF000000 | rgb),
        null => null,
      };

  /// The theme effect the ground should paint, `none` when the user chose
  /// something else.
  static LicoAmbientEffect ambientEffectOf(BuildContext context) {
    final scope = _maybeOf(context);
    final replaced =
        scope != null &&
        (scope.imported != null ||
            scope.wallpaperId == WallpaperIds.none ||
            _colorFor(scope.wallpaperId) != null);
    return replaced
        ? LicoAmbientEffect.none
        : Theme.of(context).extension<LicoThemeColors>()?.ambientEffect ??
              LicoAmbientEffect.none;
  }

  @override
  bool updateShouldNotify(LicoWallpaperScope oldWidget) =>
      oldWidget.wallpaperId != wallpaperId || oldWidget.imported != imported;
}
