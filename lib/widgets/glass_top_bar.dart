import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../debug/duo_probe.dart' show DuoProbe, kDuoProbe;
import '../glass.dart';
import '../layout/adaptive.dart';
import '../layout/panes.dart' show paneRegions, seamBand;

/// Glass navigation bar: screen-centered title, right-side actions and the
/// screen's primary tabs (text labels with an accent underline, see
/// [_TextTabs]).
///
/// Title centering: the title gets the full width minus a SYMMETRIC inset,
/// so its center is the screen's center — never the leftover space between
/// neighbours (the Row/Expanded drift bug). The inset is the actions' own
/// width (never under [minTitleInset]), so more or larger actions can never
/// collide with it; actions sit at the trailing edge. On narrow screens the
/// [FittedBox] shrinks the title before it can collide.
///
/// The tabs form a group at most [maxTabsWidth] wide, centred, on any bar
/// wider than [kCompactPhoneMaxWidth] (the iPhone Duo's displays, iPad,
/// landscape): the labels stay close together instead of drifting to the
/// screen's far edges. Phones in portrait keep the full-width row. With two
/// panes side by side ([LayoutTier.splitVertical]) the two tabs sit on
/// either side of the fold, never on it, and the title is centred over the
/// reading-start pane (the list's: left, right in RTL) instead of across
/// the fold.
///
/// [navigationOnRail]: the screen shows its tabs and actions on a
/// `GlassSideRail` (the iPhone Duo's vertical bar, plan DUO-31), so the bar
/// keeps only its title row, the title [railTitleInset] from either side.
///
/// Under Reduce Transparency or Increase Contrast the glass is opaque
/// ([ChromeSurface], DUO-33).
class GlassTopBar extends StatelessWidget implements PreferredSizeWidget {
  const GlassTopBar({
    super.key,
    required this.title,
    required this.controller,
    required this.tabs,
    this.tabIdentifiers,
    this.actions,
    this.navigationOnRail = false,
  });

  final String title;
  final TabController controller;
  final List<String> tabs;

  /// Optional Semantics identifiers per tab (screenshot flows rely on them).
  final List<String>? tabIdentifiers;
  final List<Widget>? actions;

  /// Tabs and actions are on the side rail: a title-only bar.
  final bool navigationOnRail;

  static const double toolbarHeight = 52;

  /// The title's side inset in a title-only bar ([navigationOnRail]).
  static const double railTitleInset = 16;

  /// The tab row. Each tab takes the whole height of it (≥ 48 pt targets).
  static const double tabsHeight = 48;

  /// The title's minimal side inset: the room two 48 pt actions and the
  /// 4 pt edge gap take.
  static const double minTitleInset = 104;

  /// The tab group's widest extent on a wide bar (cells ≤ 160 pt for two).
  static const double maxTabsWidth = 320;

  /// The active tab's underline (tests find it by this key).
  static const Key underlineKey = ValueKey<String>('GlassTopBar.underline');

  @override
  Size get preferredSize => Size.fromHeight(
      navigationOnRail ? toolbarHeight : toolbarHeight + tabsHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The list scrolls UNDER the bar, and glass does not take hits: without
    // this a tap or drag on an empty part of the bar (status-bar strip,
    // beside the title, the tab row's margins) reached whatever card was
    // scrolled beneath it — e.g. its Approve button. Like a UIKit bar, the
    // whole bar now takes its own pointers.
    return Listener(
      behavior: HitTestBehavior.opaque,
      child: _bar(context, theme),
    );
  }

  Widget _bar(BuildContext context, ThemeData theme) {
    return ChromeSurface(
      // Square shape: the bar bleeds edge-to-edge, no corner rounding.
      shape: const LiquidRoundedRectangle(borderRadius: 0),
      // Static surface -> premium is affordable per the design spec.
      // premium REQUIRES its own LiquidGlassLayer (package asserts otherwise).
      useOwnLayer: true,
      quality: GlassQuality.premium,
      // barGlassFor kills the refraction rim so the bar has no frame.
      settings: barGlassFor(theme.brightness),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SizedBox(
              height: toolbarHeight,
              child: CustomMultiChildLayout(
                delegate: _ToolbarLayout(
                  textDirection: Directionality.of(context),
                  titlePane: titlePane(context),
                  minInset: navigationOnRail
                      ? railTitleInset
                      : GlassTopBar.minTitleInset,
                ),
                children: [
                  LayoutId(
                    id: _ToolbarSlot.title,
                    child: _probeToggle(
                      Align(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            title,
                            maxLines: 1,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (actions != null && !navigationOnRail)
                    // Directional: trailing edge — flips to the left in RTL.
                    LayoutId(
                      id: _ToolbarSlot.actions,
                      child: Row(
                          mainAxisSize: MainAxisSize.min, children: actions!),
                    ),
                ],
              ),
            ),
            if (!navigationOnRail)
              SizedBox(
                height: tabsHeight,
                child: _TextTabs(
                  controller: controller,
                  labels: tabs,
                  identifiers: tabIdentifiers,
                  seamBand: _seamBand(context),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The reading-start pane's horizontal extent (left, right) in the
  /// toolbar row's coordinates (inside the bar's safe area) when two panes
  /// sit side by side; null otherwise. The lock skeleton puts its title
  /// there too.
  static (double, double)? titlePane(BuildContext context) {
    final layout = AdaptiveScope.of(context);
    if (layout.tier != LayoutTier.splitVertical || layout.seam == null) {
      return null;
    }
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final (left, right) = paneRegions(layout, size);
    final pane = Directionality.of(context) == TextDirection.rtl ? right : left;
    final width = size.width - padding.horizontal;
    return (
      (pane.left - padding.left).clamp(0.0, width),
      (pane.right - padding.left).clamp(0.0, width),
    );
  }

  /// The fold's no-control band ([seamBand]: the measured fold exactly,
  /// DUO-32, or the estimate's clearance) in the tab row's coordinates
  /// (inside the bar's safe area) when two panes sit side by side; null
  /// otherwise.
  static (double, double)? _seamBand(BuildContext context) {
    final layout = AdaptiveScope.of(context);
    if (layout.tier != LayoutTier.splitVertical || layout.seam == null) {
      return null;
    }
    final left = MediaQuery.paddingOf(context).left;
    final (start, end) = seamBand(layout);
    return (start - left, end - left);
  }
}

/// The DUO_PROBE diagnostics build ([kDuoProbe]) shows or hides its
/// overlay on a long press of the title (besides the three-finger touch
/// that works on every screen, see `DuoProbeHost`); every other build gets
/// [title] as it is.
Widget _probeToggle(Widget title) => kDuoProbe
    ? GestureDetector(onLongPress: DuoProbe.toggle, child: title)
    : title;

enum _ToolbarSlot { title, actions }

/// The toolbar row: actions at the trailing edge (4 pt from it), the title
/// in the full width minus the same inset on both sides — the actions'
/// width plus that gap, at least [GlassTopBar.minTitleInset]. With
/// [titlePane] (two panes side by side) the title is centred in that span
/// instead, [_paneMargin] inside it and clear of the actions.
class _ToolbarLayout extends MultiChildLayoutDelegate {
  _ToolbarLayout({
    required this.textDirection,
    this.titlePane,
    this.minInset = GlassTopBar.minTitleInset,
  });

  final TextDirection textDirection;
  final (double, double)? titlePane;

  /// The title's smallest side inset.
  final double minInset;

  static const double _endGap = 4;
  static const double _paneMargin = 16;

  @override
  void performLayout(Size size) {
    var inset = minInset;
    var actionsStart = size.width; // their extent, in physical order
    var actionsEnd = 0.0;
    if (hasChild(_ToolbarSlot.actions)) {
      final actions = layoutChild(
        _ToolbarSlot.actions,
        BoxConstraints(maxWidth: size.width, minHeight: size.height)
            .tighten(height: size.height),
      );
      final x = textDirection == TextDirection.rtl
          ? _endGap
          : size.width - _endGap - actions.width;
      positionChild(_ToolbarSlot.actions, Offset(x, 0));
      inset = math.max(inset, actions.width + _endGap);
      actionsStart = x;
      actionsEnd = x + actions.width;
    }
    final pane = titlePane;
    if (pane != null) {
      var (start, end) = pane;
      // The actions sit at the trailing edge, on the other pane's side.
      if (actionsEnd > actionsStart) {
        if (textDirection == TextDirection.rtl) {
          start = math.max(start, actionsEnd);
        } else {
          end = math.min(end, actionsStart);
        }
      }
      final width = math.max(0.0, end - start - 2 * _paneMargin);
      layoutChild(
        _ToolbarSlot.title,
        BoxConstraints.tightFor(width: width, height: size.height),
      );
      positionChild(_ToolbarSlot.title, Offset((start + end - width) / 2, 0));
      return;
    }
    final titleWidth = math.max(0.0, size.width - 2 * inset);
    layoutChild(
      _ToolbarSlot.title,
      BoxConstraints.tightFor(width: titleWidth, height: size.height),
    );
    positionChild(_ToolbarSlot.title, Offset((size.width - titleWidth) / 2, 0));
  }

  @override
  bool shouldRelayout(_ToolbarLayout oldDelegate) =>
      oldDelegate.textDirection != textDirection ||
      oldDelegate.titlePane != titlePane ||
      oldDelegate.minInset != minInset;
}

/// The screen's primary tabs: plain text labels on the bar's glass, the
/// active one bright and the others muted, and a short accent underline
/// under the active label. No droplet, no frame: this level reads as
/// screen navigation, while the neutral [SegmentedTabs]-style control below
/// it switches content inside a tab.
///
/// The underline follows [TabController.animation]: a tap glides it with
/// [appSpring] (instantly under Reduce Motion), a swipe of the pages drags
/// it along. It is as wide as the label it sits under (never under
/// [_minUnderline]) and changes width on the way to the next one.
///
/// Every tab is a full cell of the row ([GlassTopBar.tabsHeight] tall, half
/// the width for two tabs), so the tap target is well over 48 × 48 pt.
class _TextTabs extends StatelessWidget {
  const _TextTabs({
    required this.controller,
    required this.labels,
    this.identifiers,
    this.seamBand,
  });

  final TabController controller;
  final List<String> labels;
  final List<String>? identifiers;

  /// The fold's no-control band (row coordinates, [GlassTopBar._seamBand]):
  /// two tabs flank it, one on each side, instead of forming one centred
  /// group.
  final (double, double)? seamBand;

  static const double _labelSize = 15;
  static const double _margin = 16;
  static const double _hPad = 12;
  static const double _underlineHeight = 3;

  /// Gap between the underline and the bottom edge of the bar.
  static const double _underlineBottom = 7;

  /// The label is centred in the row above this strip, so the underline
  /// sits close under its baseline.
  static const double _labelBottom = 6;
  static const double _minUnderline = 24;

  /// Muted (inactive) label: the active colour at this opacity — still
  /// ≥ 4.5:1 on the bar's glass in both themes.
  static const double _mutedAlpha = 0.64;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final n = labels.length;
    final animation = controller.animation!;
    // One weight for every state: selecting a tab never reflows its label,
    // so the underline measured below always matches it.
    final style = DefaultTextStyle.of(context).style.merge(const TextStyle(
          fontSize: _labelSize,
          fontWeight: FontWeight.w600,
          // A tight line box: the label sits close above its underline.
          height: 1.2,
        ));
    return LayoutBuilder(builder: (context, outer) {
      final band = seamBand;
      if (band != null && n == 2 && outer.hasBoundedWidth) {
        final cell = math.min(
          GlassTopBar.maxTabsWidth / 2,
          math.min(band.$1 - _margin, outer.maxWidth - band.$2 - _margin),
        );
        // Room for real tabs on both sides of the fold.
        if (cell >= 48) {
          return _flankingRow(context, outer, band, cell, animation, style, cs);
        }
      }
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: _sideMargin(outer.maxWidth)),
        child: _row(context, n, animation, style, cs),
      );
    });
  }

  /// Two tabs flanking the fold's [band]: cells [cell] wide, ending (and
  /// starting) at its edges. The first tab is on the reading side's start:
  /// the left, or the right in RTL.
  Widget _flankingRow(
    BuildContext context,
    BoxConstraints outer,
    (double, double) band,
    double cell,
    Animation<double> animation,
    TextStyle style,
    ColorScheme cs,
  ) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final height = outer.maxHeight;
    final leftCell = Rect.fromLTRB(band.$1 - cell, 0, band.$1, height);
    final rightCell = Rect.fromLTRB(band.$2, 0, band.$2 + cell, height);
    final cells = rtl ? [rightCell, leftCell] : [leftCell, rightCell];
    final box = Size(
      math.max(cell - 2 * _hPad, 1),
      math.max(height - _labelBottom, 1),
    );
    final widths = [
      for (final label in labels) _labelWidth(context, label, style, box),
    ];
    return Stack(
      children: [
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Semantics(
            container: true,
            role: SemanticsRole.tabBar,
            explicitChildNodes: true,
            child: Stack(
              children: [
                for (var i = 0; i < 2; i++)
                  Positioned.fromRect(
                    rect: cells[i],
                    child: _tab(context, i, style, cs),
                  ),
              ],
            ),
          ),
        ),
        AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final value = animation.value.clamp(0.0, 1.0);
            final width = lerpDouble(
              math.max(widths[0], _minUnderline),
              math.max(widths[1], _minUnderline),
              value,
            )!;
            final centre =
                lerpDouble(cells[0].center.dx, cells[1].center.dx, value)!;
            return Positioned(
              key: GlassTopBar.underlineKey,
              left: centre - width / 2,
              bottom: _underlineBottom,
              width: width,
              height: _underlineHeight,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: cs.primary,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  /// Side margin of the tab row: [_margin] on a phone in portrait; on a
  /// wider bar the group is at most [GlassTopBar.maxTabsWidth], centred.
  static double _sideMargin(double width) {
    if (!width.isFinite || width <= kCompactPhoneMaxWidth) return _margin;
    return math.max(_margin, (width - GlassTopBar.maxTabsWidth) / 2);
  }

  Widget _row(BuildContext context, int n, Animation<double> animation,
      TextStyle style, ColorScheme cs) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = constraints.maxWidth / n;
        final box = Size(
          math.max(cell - 2 * _hPad, 1),
          math.max(constraints.maxHeight - _labelBottom, 1),
        );
        final widths = [
          for (final label in labels) _labelWidth(context, label, style, box),
        ];
        return Stack(
          children: [
            ListenableBuilder(
              // The selected state follows the index.
              listenable: controller,
              builder: (context, _) => Semantics(
                container: true,
                role: SemanticsRole.tabBar,
                explicitChildNodes: true,
                child: Row(
                  children: [
                    for (var i = 0; i < n; i++)
                      Expanded(child: _tab(context, i, style, cs)),
                  ],
                ),
              ),
            ),
            AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                final value = animation.value.clamp(0.0, n - 1.0);
                final from = value.floor();
                final to = math.min(from + 1, n - 1);
                final width = lerpDouble(
                  math.max(widths[from], _minUnderline),
                  math.max(widths[to], _minUnderline),
                  value - from,
                )!;
                // Directional: in RTL the first tab sits on the right, and
                // the underline must follow it there.
                return PositionedDirectional(
                  key: GlassTopBar.underlineKey,
                  start: (value + 0.5) * cell - width / 2,
                  bottom: _underlineBottom,
                  width: width,
                  height: _underlineHeight,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: cs.primary,
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _tab(BuildContext context, int i, TextStyle style, ColorScheme cs) {
    final ids = identifiers;
    final animation = controller.animation!;
    return Semantics(
      container: true,
      identifier: ids != null && i < ids.length ? ids[i] : null,
      role: SemanticsRole.tab,
      button: true,
      selected: controller.index == i,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          controller.animateTo(
            i,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 450),
            curve: appSpring,
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(_hPad, 0, _hPad, _labelBottom),
          child: Center(
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                // 1 at the active tab, fading with distance.
                final active =
                    (1 - (animation.value - i).abs()).clamp(0.0, 1.0);
                return FittedBox(
                  // A huge text scale shrinks the label to the fixed-height
                  // bar instead of clipping it.
                  fit: BoxFit.scaleDown,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    softWrap: false,
                    style: style.copyWith(
                      color: Color.lerp(
                        cs.onSurface
                            .withValues(alpha: mutedLabelAlpha(context)),
                        cs.onSurface,
                        active,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The label's painted width in [box], after the [FittedBox] scale-down.
  static double _labelWidth(
    BuildContext context,
    String label,
    TextStyle style,
    Size box,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: withSystemBold(context, style)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
      locale: Localizations.maybeLocaleOf(context),
      textHeightBehavior: DefaultTextHeightBehavior.maybeOf(context),
    )..layout();
    final size = painter.size;
    painter.dispose();
    final scale = math.min(
      1.0,
      math.min(box.width / size.width, box.height / size.height),
    );
    return size.width * scale;
  }
}

/// The opacity of an inactive tab label (the top bar's and the side
/// rail's): 0.64 of the active colour, 0.85 under Increase Contrast
/// (DUO-33).
double mutedLabelAlpha(BuildContext context) =>
    MediaQuery.highContrastOf(context) ? 0.85 : _TextTabs._mutedAlpha;
