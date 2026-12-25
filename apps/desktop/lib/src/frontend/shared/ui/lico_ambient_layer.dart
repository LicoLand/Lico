import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/lico_galaxy.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/lico_waffle_ground.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_ground.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_scope.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_wash.dart';
import 'package:licoup/src/frontend/shared/ui/lico_window_ground_scope.dart';
import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';

/// The single dispatch point for what the window ground shows.
///
/// Mounts the wallpaper the user imported, the plain color they chose, or the
/// layer matching the theme's `ambient-effect` — [LicoGalaxy] for `starfield`, [LicoWaffleGround] for
/// `waffle` — or nothing, so every ground site reaches it through one widget
/// and a changed choice or hot-loaded preset retargets all of them at once.
final class LicoAmbientLayer extends StatelessWidget {
  const LicoAmbientLayer({super.key, this.site});

  /// The owning ground's ambient site: shared pointer input, registered
  /// glass regions and the ground's render box. Null renders the effect
  /// without interaction — for tests and ungrounded mounts.
  final LicoWindowGroundSite? site;

  @override
  Widget build(BuildContext context) {
    if (LicoWallpaperScope.importedOf(context) case final wallpaper?) {
      return LicoWallpaperGround(wallpaper: wallpaper);
    }
    if (LicoWallpaperScope.colorOf(context) case final color?) {
      return AnimatedContainer(
        duration: context.motion(LicoMotion.micro),
        color: readableGround(context.licoColors, color),
      );
    }
    return switch (LicoWallpaperScope.ambientEffectOf(context)) {
      LicoAmbientEffect.starfield => LicoGalaxy(site: site),
      LicoAmbientEffect.waffle => const LicoWaffleGround(),
      LicoAmbientEffect.none => const SizedBox.shrink(),
    };
  }
}
