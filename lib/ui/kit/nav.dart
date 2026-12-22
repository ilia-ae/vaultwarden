// Navigation controls of "Cover & Signal" (DESIGN.md §5.20 strip items and
// tab capsule, §5.21 iPhone tab bar, §5.22 Stand top-bar tabs, §5.24 Touch
// ID cue). Glass lives only here and on sheets/menus (R7). Labels inside
// fixed-size glass do not grow with Dynamic Type (iOS tab bars behave the
// same); the count and state are in each item's semantics label.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';

import '../../layout/adaptive.dart' show RailEdge;
import '../../theme/ds.dart';
import '../../theme/ds_nav.dart';
import '../frame.dart';
import 'surface.dart';

/// One tab of the three (Requests · PIN · Settings).
@immutable
class DsTab {
  const DsTab({
    required this.glyph,
    required this.label,
    required this.semanticLabel,
    this.badge = 0,
    this.identifier,
  });

  final AppGlyph glyph;

  /// "Requests".
  final String label;

  /// "Requests, 3 waiting" (§13 A4: the count is in the label).
  final String semanticLabel;

  /// Badge count; 0 hides it.
  final int badge;

  /// e.g. `tab_requests`.
  final String? identifier;
}

/// The system badge (§5.20, §13 A4): min 18×18 `badge` capsule, white
/// `caption2` 700 numeral. Hidden from screen readers (the tab says it).
class DsBadge extends StatelessWidget {
  const DsBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final ds = Ds.of(context);
    return ExcludeSemantics(
      child: Container(
        height: DsNavSize.badge,
        constraints: const BoxConstraints(minWidth: DsNavSize.badge),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: ds.colors.badge,
          borderRadius: DsRadius.capsule(DsNavSize.badge),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            count > 99 ? '99+' : '$count',
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            textDirection: TextDirection.ltr,
            style: ds.text.badgeNumeral.copyWith(color: ds.colors.onBadge),
          ),
        ),
      ),
    );
  }
}

/// A glyph with the badge at its top-trailing corner (10 in, 4 up).
class _BadgedGlyph extends StatelessWidget {
  const _BadgedGlyph({
    required this.glyph,
    required this.size,
    required this.color,
    this.filled = false,
    this.badge = 0,
  });

  final AppGlyph glyph;
  final double size;
  final Color color;
  final bool filled;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final g = Glyph(glyph, size: size, color: color, filled: filled);
    if (badge <= 0) return g;
    return Stack(clipBehavior: Clip.none, children: [
      g,
      PositionedDirectional(
        start: size - DsNavSize.badgeInset,
        top: -DsNavSize.badgeRaise,
        child: DsBadge(badge),
      ),
    ]);
  }
}

/// One tappable item: a semantics node with [selected] and [identifier],
/// the selection haptic, and the press scale.
class _Item extends StatelessWidget {
  const _Item({
    required this.child,
    required this.onTap,
    required this.semanticLabel,
    this.identifier,
    this.selected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String semanticLabel;
  final String? identifier;
  final bool? selected;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        identifier: identifier,
        selected: selected,
        child: Pressable(
          onTap: onTap,
          semanticLabel: semanticLabel,
          excludeChildSemantics: true,
          child: child,
        ),
      );
}

VoidCallback _select(int i, int selected, ValueChanged<int> onSelect) => () {
      if (i != selected) HapticFeedback.selectionClick();
      onSelect(i);
    };

/// A label that may run a little past a narrow item (the strip's 44 pt
/// items), centred, scaled down only if it still does not fit.
class _ItemLabel extends StatelessWidget {
  const _ItemLabel(this.text, {required this.style, required this.room});

  final String text;
  final TextStyle style;

  /// The width the label may use (wider than the item).
  final double room;

  @override
  Widget build(BuildContext context) => OverflowBox(
        maxWidth: room,
        fit: OverflowBoxFit.deferToChild,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text, maxLines: 1, softWrap: false, style: style),
        ),
      );
}

// ─────────────────────────── §5.21 iPhone tab bar ────────────────────────────

/// The iPhone tab bar (§5.21): a glass capsule 360×62 (r 31) with three
/// items 116×54 — symbol 24 over `caption2`; the selected one has the
/// lozenge (r 27), the filled-look symbol and a `tint` label. Centre it
/// yourself (x 21–381, y 778–840 on a 402×874 phone).
class PhoneTabBar extends StatelessWidget {
  const PhoneTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<DsTab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: DsSize.tabBarW,
        height: DsSize.tabBarH,
        child: Glass(
          borderRadius: DsRadius.capsule(DsSize.tabBarH),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(children: [
              for (final (i, tab) in tabs.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Flexible(
                  child: SizedBox(
                    width: DsNavSize.tabItemW,
                    height: DsNavSize.tabItemH,
                    child: _Item(
                      onTap: _select(i, selected, onSelect),
                      semanticLabel: tab.semanticLabel,
                      identifier: tab.identifier,
                      selected: i == selected,
                      child: _lozenge(
                        ds,
                        on: i == selected,
                        radius: DsRadius.capsule(DsNavSize.tabItemH),
                        child: Column(children: [
                          const SizedBox(height: 6),
                          _BadgedGlyph(
                            glyph: tab.glyph,
                            size: 24,
                            color: i == selected ? c.tint : c.label,
                            filled: i == selected,
                            badge: tab.badge,
                          ),
                          const SizedBox(height: 4),
                          _ItemLabel(tab.label,
                              room: DsNavSize.tabItemW,
                              style: ds.text.caption2.copyWith(
                                  color: i == selected ? c.tint : c.label)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

Widget _lozenge(Ds ds,
        {required bool on,
        required BorderRadius radius,
        required Widget child}) =>
    DecoratedBox(
      decoration: BoxDecoration(
        color: on ? ds.glass.lozenge : Colors.transparent,
        borderRadius: radius,
      ),
      child: child,
    );

// ────────────────────────── §5.22 Stand top-bar tabs ─────────────────────────

/// The Stand top-bar tabs (§5.22): glass capsule 340×44 (r 22), items
/// 108×36 (pad 4, gap 2) — symbol 17 + 6 + `footnote` 600 — with a 44 pt
/// tall hit area each (§13 A3). Selected: lozenge r 18, `tint` label.
class StandTopTabs extends StatelessWidget {
  const StandTopTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<DsTab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: DsSize.standTabsW,
        height: DsSize.standTabsH,
        child: Glass(
          borderRadius: DsRadius.capsule(DsSize.standTabsH),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
            child: Row(children: [
              for (final (i, tab) in tabs.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Flexible(
                  child: SizedBox(
                    width: DsNavSize.standItemW,
                    height: DsSize.standTabsH,
                    child: _Item(
                      onTap: _select(i, selected, onSelect),
                      semanticLabel: tab.semanticLabel,
                      identifier: tab.identifier,
                      selected: i == selected,
                      child: Center(
                        child: SizedBox(
                          height: DsNavSize.standItemH,
                          width: double.infinity,
                          child: _lozenge(
                            ds,
                            on: i == selected,
                            radius: DsRadius.capsule(DsNavSize.standItemH),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _BadgedGlyph(
                                  glyph: tab.glyph,
                                  size: 17,
                                  color: i == selected ? c.tint : c.label,
                                  filled: i == selected,
                                  badge: tab.badge,
                                ),
                                // A badged symbol makes room for the badge.
                                SizedBox(width: tab.badge > 0 ? 16 : 6),
                                Flexible(
                                  child: Text(tab.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ds.text.footnoteStrong.copyWith(
                                          color: i == selected
                                              ? c.tint
                                              : c.label)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────────── §5.20 strip items ─────────────────────────────

/// A top-lane strip item (§5.20, §4.2): glass capsule 52×60 (r 26), symbol
/// 22 over a `caption2` label, `label` colour ("Back", "More", "Wipe",
/// "Close", "Language").
class StripItem extends StatelessWidget {
  const StripItem({
    super.key,
    required this.glyph,
    required this.label,
    this.onTap,
    this.semanticLabel,
    this.identifier,
    this.badge = 0,
  });

  final AppGlyph glyph;
  final String label;
  final VoidCallback? onTap;

  /// Defaults to [label].
  final String? semanticLabel;
  final String? identifier;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return MediaQuery.withNoTextScaling(
      child: _Item(
        onTap: onTap,
        semanticLabel: semanticLabel ?? label,
        identifier: identifier,
        child: SizedBox(
          width: DsSize.stripItemW,
          height: DsSize.stripItemH,
          // The label sits over the capsule, not inside its clip: a long
          // one ("Language") may reach past the rounded corners.
          // Symbol and label centred on the capsule in either direction.
          child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
                Positioned.fill(
                  child: Glass(
                    borderRadius: DsRadius.capsule(DsSize.stripItemW),
                    child: const SizedBox.expand(),
                  ),
                ),
                Column(children: [
                  const SizedBox(height: 10),
                  _BadgedGlyph(
                      glyph: glyph, size: 22, color: c.label, badge: badge),
                  const SizedBox(height: 6),
                  // Up to 12 past each side of the capsule, inside the strip.
                  _ItemLabel(label,
                      room: DsSize.stripItemW + 24,
                      style: ds.text.caption2.copyWith(color: c.label)),
                ]),
              ]),
        ),
      ),
    );
  }
}

/// The strip's tab capsule (§5.20, §4.2): glass 52×184 (r 26) with three
/// 44×56 items (tray · key · gear). Selected: lozenge r 16, filled-look
/// symbol, `tint` label.
class StripTabs extends StatelessWidget {
  const StripTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<DsTab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: DsSize.stripItemW,
        height: DsSize.stripTabsH,
        child: Glass(
          borderRadius: DsRadius.capsule(DsSize.stripItemW),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(children: [
              for (final (i, tab) in tabs.indexed) ...[
                if (i > 0) const SizedBox(height: 4),
                Flexible(
                  child: SizedBox(
                    width: DsSize.stripTabItemW,
                    height: DsSize.stripTabItemH,
                    child: _Item(
                      onTap: _select(i, selected, onSelect),
                      semanticLabel: tab.semanticLabel,
                      identifier: tab.identifier,
                      selected: i == selected,
                      child: _lozenge(
                        ds,
                        on: i == selected,
                        radius:
                            const BorderRadius.all(DsNavRadius.stripTabLozenge),
                        child: Column(children: [
                          const SizedBox(height: 8),
                          _BadgedGlyph(
                            glyph: tab.glyph,
                            size: 22,
                            color: i == selected ? c.tint : c.label,
                            filled: i == selected,
                            badge: tab.badge,
                          ),
                          const SizedBox(height: 4),
                          _ItemLabel(tab.label,
                              room: DsSize.stripTabItemW + 10,
                              style: ds.text.caption2.copyWith(
                                  color: i == selected ? c.tint : c.label)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────── §5.24 Touch ID cue ─────────────────────────────

/// The Touch ID cue capsule (§5.24): 6×64 (r 3) `tint` beside the side
/// button, pulsing opacity 1 ↔ 0.4 over 1.2 s; static under Reduce Motion.
/// [axis] horizontal gives the Stand / Desk 64×6 bar on the top edge.
/// Decorative: [TouchIdCueLabel] says it.
class TouchIdCue extends StatefulWidget {
  const TouchIdCue({super.key, this.axis = Axis.vertical});

  final Axis axis;

  @override
  State<TouchIdCue> createState() => _TouchIdCueState();
}

class _TouchIdCueState extends State<TouchIdCue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: DsMotion.cuePulse);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  /// 1 at the start of each loop, [DsNavMotion.cueLow] half-way.
  static double opacityAt(double t) {
    const lo = DsNavMotion.cueLow;
    return lo + (1 - lo) * (0.5 + 0.5 * math.cos(2 * math.pi * t));
  }

  @override
  Widget build(BuildContext context) {
    final tint = Ds.of(context).colors.tint;
    final vertical = widget.axis == Axis.vertical;
    return ExcludeSemantics(
      child: SizedBox(
        width: vertical ? DsNavSize.cueThickness : DsNavSize.cueLength,
        height: vertical ? DsNavSize.cueLength : DsNavSize.cueThickness,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) =>
              Opacity(opacity: opacityAt(_pulse.value), child: child),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tint,
              borderRadius: DsRadius.capsule(DsNavSize.cueThickness),
            ),
          ),
        ),
      ),
    );
  }
}

/// The words of the cue (§5.24): `touchid` 22 `tint` over `caption2`
/// "Touch ID" `tint` in the strip's app column; on the Stand only the label.
/// A status for screen readers ("Touch ID is waiting on the side button").
class TouchIdCueLabel extends StatelessWidget {
  const TouchIdCueLabel({
    super.key,
    required this.label,
    this.semanticLabel,
    this.showGlyph = true,
  });

  /// "Touch ID".
  final String label;

  /// Defaults to [label].
  final String? semanticLabel;
  final bool showGlyph;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final tint = ds.colors.tint;
    return Semantics(
      container: true,
      liveRegion: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (showGlyph) ...[
            Glyph(AppGlyph.touchid, size: 22, color: tint),
            const SizedBox(height: 6),
          ],
          Text(label,
              maxLines: 1,
              softWrap: false,
              style: ds.text.caption2.copyWith(color: tint)),
        ]),
      ),
    );
  }
}

/// The Touch ID cue (§5.24) placed for [g]'s frame, in window coordinates
/// (children of a full-window [Stack]): beside the side button on the
/// hardware edge of the strip (cover y 300–364, spread y 140–204) with the
/// glyph and [label] centred on the strip's app column; on Stand / Desk the
/// 64×6 bar on the top edge at x 40 with [label] under it. Nothing on the
/// phone frame (R12). The caller decides when (Duo only, while pending).
List<Widget> touchIdCuePlaced(FrameGeometry g, {required String label}) {
  switch (g.frame) {
    case UiFrame.phone:
      return const [];
    case UiFrame.cover:
    case UiFrame.spread:
      final strip = g.strip;
      if (strip == null) return const [];
      final top = g.frame == UiFrame.cover
          ? DsNavSize.cueTopCover
          : DsNavSize.cueTopSpread;
      final onLeft = g.layout.rail?.edge == RailEdge.left;
      return [
        Positioned(
          left: onLeft ? strip.left : null,
          right: onLeft ? null : g.size.width - strip.right,
          top: top,
          child: const TouchIdCue(),
        ),
        Positioned(
          left: strip.left,
          width: strip.width,
          top: top + DsNavSize.cueLabelDrop,
          child: Center(child: TouchIdCueLabel(label: label)),
        ),
      ];
    case UiFrame.stand:
    case UiFrame.desk:
      return [
        const Positioned(
          left: DsNavSize.cueStandX,
          top: 0,
          child: TouchIdCue(axis: Axis.horizontal),
        ),
        Positioned(
          left: DsNavSize.cueStandX,
          top: DsNavSize.cueStandLabelY,
          child: TouchIdCueLabel(label: label, showGlyph: false),
        ),
      ];
  }
}
