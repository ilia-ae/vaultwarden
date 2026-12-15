import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey, SemanticsRole;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../debug/duo_probe.dart' show DuoProbe, duoProbeEnabled;
import '../glass.dart';
import '../layout/adaptive.dart';
import '../layout/panes.dart' show paneRegions;
import '../theme/app_tokens.dart';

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
/// screen's far edges. Phones in portrait keep the full-width row.
///
/// With two panes side by side ([LayoutTier.splitVertical]) the title AND
/// the tab group are centred over the reading-start pane — the list's:
/// left, right in RTL ([titlePane]) — and the actions stay at the trailing
/// edge, over the Verify pane. One axis for the title, the tabs and the
/// list column under them (its segmented control and cards), so the list
/// pane reads as the navigation column and Verify as the detail, as in an
/// iOS split view. Not the window's centre: that is the fold, and a 28 pt
/// title there would be split by the crease (and tab cells there would put
/// tap targets on it).
///
/// [navigationOnRail]: the screen shows its tabs and actions on a
/// `GlassSideRail` (the iPhone Duo's vertical bar, plan DUO-31), so the bar
/// keeps only its title row, the title [railTitleInset] from either side.
///
/// A screen without tabs (Setup) passes none: the bar is its title row
/// only, and an empty [title] leaves just the actions on the glass.
///
/// Under Reduce Transparency or Increase Contrast the glass is opaque
/// ([ChromeSurface], DUO-33).
/// The sort-key name that orders a screen's navigation (top bar 0, side
/// rail 0) before its content (1) for screen readers.
const String kScreenOrder = 'screen';

class GlassTopBar extends StatelessWidget implements PreferredSizeWidget {
  const GlassTopBar({
    super.key,
    required this.title,
    this.controller,
    this.tabs = const [],
    this.tabIdentifiers,
    this.actions,
    this.navigationOnRail = false,
  }) : assert(tabs.length == 0 || controller != null, 'tabs need a controller');

  final String title;

  /// Drives [tabs]; required when there are any.
  final TabController? controller;
  final List<String> tabs;

  /// Optional Semantics identifiers per tab (screenshot flows rely on them).
  final List<String>? tabIdentifiers;
  final List<Widget>? actions;

  /// Tabs and actions are on the side rail: a title-only bar.
  final bool navigationOnRail;

  /// Whether the bar has its tab row.
  bool get _hasTabs => !navigationOnRail && tabs.isNotEmpty;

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
  Size get preferredSize =>
      Size.fromHeight(_hasTabs ? toolbarHeight + tabsHeight : toolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The list scrolls UNDER the bar, and glass does not take hits: without
    // this a tap or drag on an empty part of the bar (status-bar strip,
    // beside the title, the tab row's margins) reached whatever card was
    // scrolled beneath it — e.g. its Approve button. Like a UIKit bar, the
    // whole bar now takes its own pointers.
    //
    // Screen readers meet the bar (title, tabs, actions) before the
    // content, although the content starts under it ([kScreenOrder]).
    return Semantics(
      container: true,
      explicitChildNodes: true,
      sortKey: const OrdinalSortKey(0, name: kScreenOrder),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        child: _bar(context, theme),
      ),
    );
  }

  Widget _bar(BuildContext context, ThemeData theme) {
    final tokens = AppTokens.of(context);
    return ChromeSurface(
      // Square shape: the bar bleeds edge-to-edge, no corner rounding.
      shape: const LiquidRoundedRectangle(borderRadius: 0),
      // Static surface -> premium is affordable per the design spec.
      // premium REQUIRES its own LiquidGlassLayer (package asserts otherwise).
      useOwnLayer: true,
      quality: tokens.chrome.barQuality,
      // The bar glass has no refraction rim, so the bar has no frame.
      settings: tokens.chrome.barGlass,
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
                            tokens.text.barTitleText(title),
                            semanticsLabel: AppTypography.spoken(
                                title, tokens.text.barTitleText(title)),
                            maxLines: 1,
                            // A mono title in capitals (Console) is wide:
                            // under large text it grows only so far and
                            // drops its tracking, so the bar's FittedBox
                            // never shrinks it below the tabs.
                            textScaler: tokens.text.barTitleMono
                                ? MediaQuery.textScalerOf(context)
                                    .clamp(maxScaleFactor: 1.6)
                                : null,
                            style: tokens.text.barTitleStyle(
                              theme.textTheme.titleLarge,
                              tight: MediaQuery.textScalerOf(context)
                                      .scale(tokens.text.barTitle) >
                                  tokens.text.barTitle * 1.3,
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
            if (_hasTabs)
              SizedBox(
                height: tabsHeight,
                child: _TextTabs(
                  controller: controller!,
                  labels: tabs,
                  identifiers: tabIdentifiers,
                  pane: titlePane(context),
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
}

/// While the diagnostics probe is on ([duoProbeEnabled]: the DUO_PROBE
/// build or a TestFlight install, decided before `runApp`) a long press of
/// the title shows or hides its overlay (besides the three-finger touch
/// that works on every screen, see `DuoProbeHost`); otherwise [title] is
/// returned as it is.
Widget _probeToggle(Widget title) => duoProbeEnabled.value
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
    this.pane,
  });

  final TabController controller;
  final List<String> labels;
  final List<String>? identifiers;

  /// The list pane's extent (row coordinates, [GlassTopBar.titlePane]) when
  /// two panes sit side by side: the group is centred over it, at most
  /// [GlassTopBar.maxTabsWidth] wide and [_margin] inside its edges.
  final (double, double)? pane;

  static const double _margin = 16;
  static const double _hPad = 12;
  static const double _underlineHeight = 3;

  /// Gap between the underline and the bottom edge of the bar.
  static const double _underlineBottom = 7;

  /// The label is centred in the row above this strip, so the underline
  /// sits close under its baseline.
  static const double _labelBottom = 6;
  static const double _minUnderline = 24;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final type = AppTokens.of(context).text;
    final animation = controller.animation!;
    // One weight for every state: selecting a tab never reflows its label,
    // so the underline measured below always matches it.
    final plain = DefaultTextStyle.of(context).style.merge(TextStyle(
          fontSize: type.subhead,
          fontWeight: type.semibold,
          // A tight line box: the label sits close above its underline.
          height: 1.2,
        ));
    // A style with monospaced-capital labels sets its tabs that way, a
    // size down.
    final caps = type.labelStyle == LabelStyle.monoCaps;
    final style =
        caps ? type.label(plain.copyWith(fontSize: type.footnote))! : plain;
    final labels = caps
        ? [for (final label in this.labels) type.labelText(label)]
        : this.labels;
    return LayoutBuilder(builder: (context, outer) {
      final span = pane;
      if (span != null && outer.hasBoundedWidth) {
        final (start, end) = span;
        final group = math.min(
            GlassTopBar.maxTabsWidth, math.max(0.0, end - start - 2 * _margin));
        final left = (start + end - group) / 2;
        return Padding(
          padding: EdgeInsets.only(
            left: left,
            right: math.max(0.0, outer.maxWidth - left - group),
          ),
          child: _row(context, labels, animation, style, cs),
        );
      }
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: _sideMargin(outer.maxWidth)),
        child: _row(context, labels, animation, style, cs),
      );
    });
  }

  /// Side margin of the tab row: [_margin] on a phone in portrait; on a
  /// wider bar the group is at most [GlassTopBar.maxTabsWidth], centred.
  static double _sideMargin(double width) {
    if (!width.isFinite || width <= kCompactPhoneMaxWidth) return _margin;
    return math.max(_margin, (width - GlassTopBar.maxTabsWidth) / 2);
  }

  Widget _row(BuildContext context, List<String> labels,
      Animation<double> animation, TextStyle style, ColorScheme cs) {
    final n = labels.length;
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
                      Expanded(
                          child: _tab(context, i, labels[i], style, cs,
                              spoken: AppTypography.spoken(
                                  this.labels[i], labels[i]))),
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

  Widget _tab(BuildContext context, int i, String label, TextStyle style,
      ColorScheme cs,
      {String? spoken}) {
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
                    label,
                    // The tab's name as written, not spelled out in capitals.
                    semanticsLabel: spoken,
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
/// rail's): [AppPalette.mutedLabelAlpha] of the active colour (Night Glass:
/// 0.64, still ≥ 4.5:1 on the bar's glass in both themes), and
/// [AppPalette.mutedLabelAlphaHighContrast] under Increase Contrast
/// (DUO-33).
double mutedLabelAlpha(BuildContext context) {
  final palette = AppTokens.of(context).palette;
  return MediaQuery.highContrastOf(context)
      ? palette.mutedLabelAlphaHighContrast
      : palette.mutedLabelAlpha;
}
