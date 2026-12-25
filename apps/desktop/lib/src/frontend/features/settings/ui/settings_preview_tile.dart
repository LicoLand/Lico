import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/features/settings/ui/settings_control_metrics.dart';
import 'package:licoup/src/frontend/layout/layout_destination_presentation.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_content_spacing.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/lico_pane_card.dart';
import 'package:licoup/src/frontend/shared/ui/lico_radius.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

/// A titled settings row whose choices are pictures in an even grid.
class SettingsPreviewGrid extends StatelessWidget {
  const SettingsPreviewGrid({
    super.key,
    required this.title,
    required this.minTileWidth,
    required this.children,
    this.maxColumns,
    this.gap = LicoContentSpacing.compact,
    this.details,
  });

  final String title;
  final double minTileWidth;
  final int? maxColumns;
  final double gap;
  final List<Widget> children;

  /// What the current choice offers, on a ground of its own below the grid.
  final Widget? details;

  @override
  Widget build(BuildContext context) => Padding(
    padding: layoutSettingsPresentationOf(context).rowPadding,
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      label: title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Text(title, style: settingsRowTitleStyle(context)),
          ),
          const SizedBox(height: LicoContentSpacing.compact),
          SettingsPreviewWrap(
            minTileWidth: minTileWidth,
            maxColumns: maxColumns,
            gap: gap,
            children: children,
          ),
          AnimatedSize(
            duration: context.motion(LicoMotion.short),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: details == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(
                      top: LicoContentSpacing.item,
                    ),
                    child: DecoratedBox(
                      decoration: continuousHairlineDecoration(
                        color: context.licoColors.background,
                        stroke: context.licoColors.line,
                        borderRadius: BorderRadius.circular(
                          LicoRadius.floating,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(LicoContentSpacing.item),
                        child: details,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    ),
  );
}

/// Lays tiles out in as many equal columns as fit.
class SettingsPreviewWrap extends StatelessWidget {
  const SettingsPreviewWrap({
    super.key,
    required this.minTileWidth,
    required this.children,
    this.maxColumns,
    this.gap = LicoContentSpacing.compact,
  });

  final double minTileWidth;
  final int? maxColumns;
  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = ((constraints.maxWidth + gap) / (minTileWidth + gap))
          .floor()
          .clamp(1, maxColumns ?? 1 << 16);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

/// How a tile frames its preview.
enum SettingsPreviewFrame {
  /// A card holding a small mark and its label.
  card,

  /// The preview is the frame, ringed when selected, with the label below it.
  picture,
}

/// One choice: a preview and its label.
///
/// Opening Settings builds every tile at once, so a tile carries no Material or
/// ink of its own: pointing at one is answered by its preview and rim.
class SettingsPreviewTile extends StatefulWidget {
  const SettingsPreviewTile({
    super.key,
    required this.label,
    required this.onPressed,
    required this.previewBuilder,
    this.frame = SettingsPreviewFrame.card,
    this.selected,
    this.onRemove,
    this.removeLabel = '',
  });

  final String label;

  /// Null while the tile cannot be used.
  final VoidCallback? onPressed;

  /// Builds the picture; `active` is whether the tile is selected, pointed at
  /// or focused, and so may move.
  final Widget Function(BuildContext context, bool active) previewBuilder;
  final SettingsPreviewFrame frame;

  /// Null for a tile that performs an action instead of being a choice.
  final bool? selected;

  /// Offers removal on the active tile.
  final VoidCallback? onRemove;
  final String removeLabel;

  @override
  State<SettingsPreviewTile> createState() => _SettingsPreviewTileState();
}

class _SettingsPreviewTileState extends State<SettingsPreviewTile> {
  bool _hovered = false;
  bool _focused = false;

  bool get _selected => widget.selected ?? false;
  bool get _active => _selected || _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final tile = Semantics(
      button: true,
      enabled: widget.onPressed != null,
      inMutuallyExclusiveGroup: widget.selected == null ? null : true,
      selected: widget.selected,
      onTap: widget.onPressed,
      child: FocusableActionDetector(
        enabled: widget.onPressed != null,
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onPressed,
          child: switch (widget.frame) {
            SettingsPreviewFrame.card => _card(context),
            SettingsPreviewFrame.picture => _picture(context),
          },
        ),
      ),
    );
    final onRemove = widget.onRemove;
    if (onRemove == null) return tile;
    return Stack(
      children: [
        tile,
        Positioned(
          top: LicoContentSpacing.inline,
          right: LicoContentSpacing.inline,
          child: _RemoveControl(
            visible: _active,
            label: widget.removeLabel,
            onPressed: onRemove,
            onHover: (value) => setState(() => _hovered = value),
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context) {
    final colors = context.licoColors;
    final fill = colors.isDark
        ? LicoPaneGlass.contentInnerCardFill
        : colors.surface;
    return DecoratedBox(
      decoration: continuousHairlineDecoration(
        color: _selected
            ? colors.selectedSurface
            : _hovered
            ? Color.alphaBlend(colors.hoverOverlay, fill)
            : fill,
        stroke: _selected || _focused
            ? colors.selectionInk
            : _hovered
            ? colors.lineStrong
            : colors.line,
        borderRadius: BorderRadius.circular(LicoRadius.floating),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          LicoContentSpacing.inline,
          LicoContentSpacing.item,
          LicoContentSpacing.inline,
          LicoContentSpacing.compact,
        ),
        child: Column(
          children: [
            widget.previewBuilder(context, _active),
            const SizedBox(height: LicoContentSpacing.compact),
            _label(context),
          ],
        ),
      ),
    );
  }

  /// How far the selection ring stands outside the picture. It takes no layout
  /// space, so pictures stay aligned with the rows around them.
  static const _ringOutset = 4.0;

  Widget _picture(BuildContext context) {
    final colors = context.licoColors;
    final radius = BorderRadius.circular(LicoRadius.floating);
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: continuousHairlineDecoration(
                stroke: _hovered ? colors.lineStrong : colors.line,
                borderRadius: radius,
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: widget.previewBuilder(context, _active),
              ),
            ),
            if (_selected || _focused)
              Positioned.fill(
                left: -_ringOutset,
                top: -_ringOutset,
                right: -_ringOutset,
                bottom: -_ringOutset,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: continuousHairlineDecoration(
                      stroke: colors.selectionInk,
                      strokeWidth: 2,
                      borderRadius: BorderRadius.circular(
                        LicoRadius.floating + _ringOutset,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: LicoContentSpacing.compact),
        _label(context),
      ],
    );
  }

  Widget _label(BuildContext context) {
    final colors = context.licoColors;
    return Text(
      widget.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: _selected ? colors.selectionInk : colors.textSecondary,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

/// Reachable by keyboard even while it is not drawn.
class _RemoveControl extends StatefulWidget {
  const _RemoveControl({
    required this.visible,
    required this.label,
    required this.onPressed,
    required this.onHover,
  });

  final bool visible;
  final String label;
  final VoidCallback onPressed;
  final ValueChanged<bool> onHover;

  @override
  State<_RemoveControl> createState() => _RemoveControlState();
}

class _RemoveControlState extends State<_RemoveControl> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: widget.visible || _focused ? 1 : 0,
    duration: context.motion(LicoMotion.micro),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (value) => setState(() => _focused = value),
      child: IconButton(
        onPressed: widget.onPressed,
        onHover: widget.onHover,
        tooltip: widget.label,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 22, height: 22),
        // Drawn over an arbitrary picture, so it brings its own ground.
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: const Color(0x99000000),
          hoverColor: const Color(0x33FFFFFF),
          foregroundColor: Colors.white,
        ),
        icon: const Icon(Icons.close_rounded, size: 13),
      ),
    ),
  );
}
