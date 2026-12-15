import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart' show HapticFeedback;

import '../glass.dart';
import '../l10n/app_localizations.dart';
import '../layout/adaptive.dart';
import '../theme/app_tokens.dart';
import 'control_id.dart';
import 'glass_top_bar.dart' show mutedLabelAlpha;

/// One entry of a [GlassSideRail]: an icon over a one-line label (HIG:
/// every item of a vertical bar has both).
@immutable
class SideRailItem {
  const SideRailItem({
    required this.icon,
    required this.label,
    this.onPressed,
    this.identifier,
  });

  final IconData icon;
  final String label;

  /// Null: shown disabled (an action that does not apply here). Ignored for
  /// tabs, which select their page.
  final VoidCallback? onPressed;

  /// Semantics identifier (Maestro / XCUITest ids such as `tab_vault`,
  /// `btn_open_settings`): kept on the item wherever it goes, the overflow
  /// menu included.
  final String? identifier;
}

/// The app's side rail on the iPhone Duo's vertical bar (plan DUO-31): the
/// screen's tabs and actions as a column of glass along the device edge the
/// system reports ([SideRail], from the native bridge), instead of the top
/// bar's tab row and action buttons.
///
/// * Anchored to the DEVICE edge ([SideRail.edge]), never mirrored by the
///   app's [Directionality]: the system's vertical bar stays on the
///   hardware's side in every language.
/// * Below the camera and the vertical status ([SideRail.top]) and below
///   [clearTop] (the top bar), above the home indicator and a raised
///   keyboard; never under the Dynamic Island or the clock.
/// * HIG order, top to bottom: Back/Close ([leading]), then the primary
///   action(s) ([primary]), the tabs ([tabs]) and the rest ([secondary]).
///   What does not fit moves into a "More" menu at the end, secondary
///   items first, then primary ones, each group from its last item; Back
///   and the tabs always stay.
/// * Glass like the top bar ([AppChrome.barGlass]), opaque under Reduce
///   Transparency or Increase Contrast ([ChromeSurface], DUO-33). The
///   active tab's indicator is the only accent here, as on the top bar.
///
/// Fills its parent (a [Stack] over the whole window, so the
/// [MediaQuery] is the window's) and places its panel itself.
class GlassSideRail extends StatelessWidget {
  const GlassSideRail({
    super.key,
    required this.rail,
    required this.controller,
    required this.tabs,
    this.leading,
    this.primary = const [],
    this.secondary = const [],
    this.clearTop = 0,
  });

  final SideRail rail;

  /// The active-tab mark behind tab [index] in a style without the
  /// underline ([RailIndicator.cell], [RailIndicator.pill]).
  static Key activeMarkKey(int index) => ValueKey('rail_active_$index');

  /// The screen's tab controller: [tabs] select its pages, in order.
  final TabController controller;
  final List<SideRailItem> tabs;
  final SideRailItem? leading;
  final List<SideRailItem> primary;
  final List<SideRailItem> secondary;

  /// The panel starts no higher than this (window y): under the top bar.
  final double clearTop;

  /// The glass panel (tests find it by this key).
  static const Key panelKey = ValueKey<String>('GlassSideRail.panel');

  /// The "More" button's Semantics identifier.
  static const String moreId = 'btn_rail_more';

  /// The panel's distance from its column's sides.
  static const double margin = 6;

  /// The panel's padding above the first and below the last item.
  static const double _vPad = 6;

  static const double _iconSize = 24;
  static const double _labelHeight = 1.2;
  static const double _itemPad = 7;
  static const double _iconGap = 3;

  /// The active tab's indicator under its label.
  static const double _indicatorWidth = 20;
  static const double _indicatorHeight = 3;

  /// The height of one item at the window's text scale (never under a
  /// 48 pt target).
  static double itemHeight(BuildContext context) {
    final label = MediaQuery.textScalerOf(context)
            .scale(AppTokens.of(context).text.caption2) *
        _labelHeight;
    return math.max(
        48, (2 * _itemPad + _iconSize + _iconGap + label).ceilToDouble());
  }

  /// The panel's rect in the window: [rail]'s column less [margin] on each
  /// side, from under the camera, the status and [clearTop] down to the
  /// home indicator, no taller than [items] items need.
  static Rect panelRect({
    required SideRail rail,
    required Size window,
    required EdgeInsets padding,
    required double itemHeight,
    required int items,
    double clearTop = 0,
  }) {
    final top = math.max(rail.top, clearTop);
    final bottom =
        math.max(top, window.height - math.max(padding.bottom, kSideRailGap));
    final height = math.min(bottom - top, items * itemHeight + 2 * _vPad);
    return Rect.fromLTWH(
      rail.column.left + margin,
      top,
      math.max(0, rail.column.width - 2 * margin),
      math.max(0, height),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // The rail sits over the scaffold, which the keyboard does not resize
    // for it: it ends above a raised keyboard (the PIN tab's number fields)
    // by itself, so what no longer fits moves into "More" and the tabs stay
    // reachable.
    final window = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final padding = keyboard > 0
        ? window.copyWith(
            bottom: math.max(window.bottom, keyboard + kSideRailGap))
        : window;
    final item = itemHeight(context);
    final full = panelRect(
      rail: rail,
      window: size,
      padding: padding,
      itemHeight: item,
      items: 1 << 20,
      clearTop: clearTop,
    );
    final room = full.height - 2 * _vPad;
    final fit = _fit(room, item);
    final count = fit.visible.length + (fit.overflow.isEmpty ? 0 : 1);
    final rect = panelRect(
      rail: rail,
      window: size,
      padding: padding,
      itemHeight: item,
      items: count,
      clearTop: clearTop,
    );
    final l = AppLocalizations.of(context)!;
    final tokens = AppTokens.of(context);

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      // Every cell as wide as the panel: the whole width is its target.
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in fit.visible)
          SizedBox(
            height: item,
            child: entry.tab == null
                ? _ActionCell(item: entry.item)
                : _TabCell(
                    item: entry.item,
                    index: entry.tab!,
                    controller: controller,
                  ),
          ),
        if (fit.overflow.isNotEmpty)
          SizedBox(
            height: item,
            child: _MoreCell(
              label: l.railMore,
              items: fit.overflow,
            ),
          ),
      ],
    );

    return Stack(
      children: [
        Positioned.fromRect(
          rect: rect,
          // Like the top bar: the glass takes its own pointers, so a tap
          // between two items never reaches the content under it.
          child: Listener(
            key: panelKey,
            behavior: HitTestBehavior.opaque,
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              label: l.railNavigation,
              child: ChromeSurface(
                shape: tokens.shapes.glass(tokens.shapes.rail),
                useOwnLayer: true,
                quality: tokens.chrome.barQuality,
                settings: tokens.chrome.railGlass,
                clipBehavior: Clip.antiAlias,
                // The rail sits over the scaffold, not in it: its own
                // Material gives the labels the app's text style.
                child: Material(
                  type: MaterialType.transparency,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: _vPad),
                    // Only when even the "More" menu leaves too little room
                    // (a tiny window at a huge text size): then it scrolls.
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      child: column,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Which items stay on the rail in [room] (pt, inside the panel's
  /// padding) with items [item] tall, and which go into the "More" menu.
  _RailFit _fit(double room, double item) {
    final all = <_Entry>[
      if (leading != null) _Entry(leading!, null, _Group.leading),
      for (final p in primary) _Entry(p, null, _Group.primary),
      for (var i = 0; i < tabs.length; i++) _Entry(tabs[i], i, _Group.tab),
      for (final s in secondary) _Entry(s, null, _Group.secondary),
    ];
    final capacity = item <= 0 ? all.length : (room / item).floor();
    if (all.length <= capacity) return _RailFit(all, const []);
    // Candidates in the order they leave: secondary from the last, then
    // primary from the last.
    final candidates = [
      ...all.where((e) => e.group == _Group.secondary).toList().reversed,
      ...all.where((e) => e.group == _Group.primary).toList().reversed,
    ];
    final out = <_Entry>{};
    for (final c in candidates) {
      out.add(c);
      // The visible ones plus the "More" button.
      if (all.length - out.length + 1 <= capacity) break;
    }
    return _RailFit(
      [
        for (final e in all)
          if (!out.contains(e)) e
      ],
      // In the rail's own order.
      [
        for (final e in all)
          if (out.contains(e)) e.item
      ],
    );
  }
}

enum _Group { leading, primary, tab, secondary }

class _Entry {
  _Entry(this.item, this.tab, this.group);

  final SideRailItem item;
  final int? tab;
  final _Group group;
}

class _RailFit {
  const _RailFit(this.visible, this.overflow);

  final List<_Entry> visible;
  final List<SideRailItem> overflow;
}

/// The icon over the label, both [color]; the label shrinks to the width
/// rather than wrap or clip.
class _ItemFace extends StatelessWidget {
  const _ItemFace({
    required this.icon,
    required this.label,
    required this.color,
    this.indicator,
  });

  final IconData icon;
  final String label;
  final Color color;

  /// The active tab's indicator under the label, or null.
  final Widget? indicator;

  @override
  Widget build(BuildContext context) {
    final type = AppTokens.of(context).text;
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: 4, vertical: GlassSideRail._itemPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: GlassSideRail._iconSize, color: color),
          const SizedBox(height: GlassSideRail._iconGap),
          Flexible(
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    type.labelText(label),
                    semanticsLabel:
                        AppTypography.spoken(label, type.labelText(label)),
                    maxLines: 1,
                    softWrap: false,
                    style: type.label(TextStyle(
                      fontSize: type.caption2,
                      fontWeight: type.semibold,
                      height: GlassSideRail._labelHeight,
                      color: color,
                    )),
                  ),
                ),
                if (indicator != null)
                  Positioned(
                    bottom: -GlassSideRail._indicatorHeight - 1,
                    child: indicator!,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A tab: selects its page with the top bar's motion (appSpring, instant
/// under Reduce Motion); bright when active, muted otherwise, with the
/// accent indicator under the active label.
class _TabCell extends StatelessWidget {
  const _TabCell({
    required this.item,
    required this.index,
    required this.controller,
  });

  final SideRailItem item;
  final int index;
  final TabController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final animation = controller.animation!;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Semantics(
        container: true,
        identifier: item.identifier,
        role: SemanticsRole.tab,
        button: true,
        selected: controller.index == index,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            controller.animateTo(
              index,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 450),
              curve: appSpring,
            );
          },
          child: Pressable(
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                final active =
                    (1 - (animation.value - index).abs()).clamp(0.0, 1.0);
                final t = AppTokens.of(context);
                final mark = t.components.railIndicator;
                if (mark != RailIndicator.underline) {
                  // A filled cell (Console) or a tinted pill (Daylight)
                  // behind the active item, fading with the distance.
                  final fill = mark == RailIndicator.cell
                      ? t.palette.surfaceRaised
                      : t.palette.pillSelected;
                  return DecoratedBox(
                    key: GlassSideRail.activeMarkKey(index),
                    decoration: ShapeDecoration(
                      color: fill.withValues(alpha: fill.a * active),
                      shape: mark == RailIndicator.cell
                          ? t.shapes.rounded(t.shapes.cell)
                          : t.shapes.rounded(t.shapes.control),
                    ),
                    child: _ItemFace(
                      icon: item.icon,
                      label: item.label,
                      color: Color.lerp(
                        cs.onSurface
                            .withValues(alpha: mutedLabelAlpha(context)),
                        cs.onSurface,
                        active,
                      )!,
                    ),
                  );
                }
                return _ItemFace(
                  icon: item.icon,
                  label: item.label,
                  color: Color.lerp(
                    cs.onSurface.withValues(alpha: mutedLabelAlpha(context)),
                    cs.onSurface,
                    active,
                  )!,
                  indicator: Opacity(
                    opacity: active,
                    child: SizedBox(
                      width: GlassSideRail._indicatorWidth,
                      height: GlassSideRail._indicatorHeight,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: cs.primary,
                          shape: const StadiumBorder(),
                        ),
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
}

/// An action (Back/Close, Refresh, Settings): neutral, dimmed when it has
/// no [SideRailItem.onPressed].
class _ActionCell extends StatelessWidget {
  const _ActionCell({required this.item});

  final SideRailItem item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final onPressed = item.onPressed;
    return Semantics(
      container: true,
      identifier: item.identifier,
      button: true,
      enabled: onPressed != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Pressable(
          child: _ItemFace(
            icon: item.icon,
            label: item.label,
            color: onPressed == null
                ? cs.onSurface.withValues(
                    alpha: AppTokens.of(context).palette.disabledAlpha)
                : cs.onSurface,
          ),
        ),
      ),
    );
  }
}

/// "More": a menu with the items that did not fit, each keeping its icon,
/// label and identifier.
class _MoreCell extends StatelessWidget {
  const _MoreCell({required this.label, required this.items});

  final String label;
  final List<SideRailItem> items;

  Future<void> _open(BuildContext context) async {
    HapticFeedback.selectionClick();
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final rect = Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    );
    final cs = Theme.of(context).colorScheme;
    final chosen = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      items: [
        for (var i = 0; i < items.length; i++)
          PopupMenuItem<int>(
            value: i,
            enabled: items[i].onPressed != null,
            child: _menuRow(items[i], cs),
          ),
      ],
    );
    if (chosen != null) items[chosen].onPressed?.call();
  }

  static Widget _menuRow(SideRailItem item, ColorScheme cs) {
    final row = Row(
      children: [
        Icon(item.icon, size: 22, color: cs.onSurface),
        const SizedBox(width: 12),
        Flexible(child: Text(item.label)),
      ],
    );
    final id = item.identifier;
    return id == null ? row : ControlId(id, child: row);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      identifier: GlassSideRail.moreId,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: Pressable(
          child: _ItemFace(
            icon: Icons.more_horiz,
            label: label,
            color: cs.onSurface,
          ),
        ),
      ),
    );
  }
}
