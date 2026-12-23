import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Adaptive layout for the iPhone Duo (and iPad): one layout that depends on
/// the AVAILABLE size, never on the device model or the posture.
///
/// [computeLayout] is a pure function of the window size, its safe-area
/// insets and — where the native bridge (plan DUO-29) reports it — the Duo's
/// fold and vertical-bar geometry ([DuoGeometry]). [AdaptiveScope] hands its
/// result down the tree.
///
/// Every screen up to 466 pt wide (all iPhones in portrait, the Duo's outer
/// display) is [LayoutTier.compact], and the width caps below never bite
/// there: those layouts stay pixel-identical.

/// The widest single content column (lists, PIN tools, error and loading
/// screens), gutters included. Setup keeps its own, narrower 480.
const double kContentMaxWidth = 560;

/// The gap between two panes where the bridge has not measured the fold
/// (iPad, or a Duo below iOS 27.1): a plain gutter.
const double kPaneGap = 24;

/// The Duo's fold (reserved division region) is reported as 40 pt wide [R]
/// while the phone is partly open. Flat, UIKit reports it as an inactive,
/// zero-width line (Apple's kit); the bridge widens such a line to this
/// width (`DuoState.geometry`), so the band stays the same in every pose.
const double kFoldWidth = 40;

/// Tier thresholds (pt). The height rule keeps short, wide windows (the
/// Duo's outer display in landscape, 678 × 466; every iPhone in landscape)
/// in [LayoutTier.compact], as Apple's compact/compact size classes do.
const double kSplitMinWidth = 600;
const double kSplitVerticalMinWidth = 840;
const double kSplitMinHeight = 560;

/// How the window is arranged.
enum LayoutTier {
  /// One column: `w < 600` or `h < 560`. Every iPhone, the Duo's outer
  /// display in both orientations, ~half of a Split View.
  compact,

  /// Two panes stacked, divided by a HORIZONTAL seam: `600 ≤ w < 840` and
  /// `h ≥ 560`. The Duo's inner display in portrait (669 × 951) — "read on
  /// top, decide below" — and wider iPad Split View panes.
  splitHorizontal,

  /// Two panes side by side, divided by a VERTICAL seam: `w ≥ 840` and
  /// `h ≥ 560`. The Duo's inner display in landscape (951 × 669) — the book
  /// pose — and a full-screen iPad in both orientations.
  splitVertical,
}

/// The tier for a window of [size] (see [LayoutTier] for the rules).
LayoutTier tierFor(Size size) {
  if (size.width < kSplitMinWidth || size.height < kSplitMinHeight) {
    return LayoutTier.compact;
  }
  return size.width >= kSplitVerticalMinWidth
      ? LayoutTier.splitVertical
      : LayoutTier.splitHorizontal;
}

/// Where the system's vertical bar (status bar + Dynamic Island turned
/// sideways, plan DUO-31) sits, as UIKit reports it (`UIVerticalBarEdge`).
enum VerticalBarEdge { unspecified, leading, trailing }

/// The physical screen edge of a side rail. Never mirrored by the app's
/// locale: the rail follows the device, not [Directionality].
enum RailEdge { none, left, right }

/// The narrowest column a [SideRail] takes (icon over a one-line label,
/// 6 pt glass margins). A vertical bar inset at least this wide holds the
/// rail itself; a narrower one (or none) gets a column of this width at
/// the device edge, taken from the content.
const double kSideRailMinWidth = 80;

/// Where the vertical status column ends when the bridge reports no camera
/// region in the rail's column (plan DUO-31, [I] from the Duo simulator's
/// outer display: the camera and Dynamic Island take the strip's top
/// ~84 pt, the clock starts at ~85 pt).
const double kVerticalIslandEstimate = 84;

/// The clock, signal and battery the system stacks in the vertical bar
/// under the camera ([I], simulator: 85…148 pt).
const double kVerticalStatusExtent = 72;

/// The gap between a [SideRail] and what it must clear (status, camera,
/// top bar, home indicator).
const double kSideRailGap = 8;

/// Where the app's side strip (plan DUO-31) goes: on the
/// device edge of the system's vertical bar, below the camera and the
/// vertical status, never under them.
///
/// Pure data from [computeLayout]; null there when the bridge reports no
/// vertical bar (every device but the iPhone Duo, iOS < 27.1, Android).
@immutable
class SideRail {
  const SideRail({
    required this.edge,
    required this.column,
    required this.top,
    required this.bottom,
    required this.inSystemBar,
  });

  /// The physical edge ([RailEdge.left] or [RailEdge.right]).
  final RailEdge edge;

  /// The column the rail owns, the window's full height (window pt): the
  /// vertical bar's safe-area strip when that is at least
  /// [kSideRailMinWidth] wide ([inSystemBar]), otherwise a
  /// [kSideRailMinWidth] column at the edge.
  final Rect column;

  /// The highest y the rail may start at: under the camera (the bridge's
  /// occlusion regions in [column]) and, inside the system's strip, under
  /// the vertical status too. Grows with the Dynamic Island (DUO-68).
  final double top;

  /// The lowest y the rail may end at: the window's bottom safe edge, or
  /// above a camera at the bottom of its column (the cover turned so that
  /// the bar, which follows the camera, has it below; Apple's pose table).
  final double bottom;

  /// The rail sits in the system's own vertical-bar inset: the content
  /// keeps its width.
  final bool inSystemBar;

  double get width => column.width;

  /// [padding] with the rail's edge widened to clear the rail (unchanged
  /// when the rail sits in the system's inset).
  EdgeInsets contentPadding(EdgeInsets padding) => switch (edge) {
        RailEdge.left =>
          padding.copyWith(left: math.max(padding.left, column.width)),
        RailEdge.right =>
          padding.copyWith(right: math.max(padding.right, column.width)),
        RailEdge.none => padding,
      };

  @override
  bool operator ==(Object other) =>
      other is SideRail &&
      other.edge == edge &&
      other.column == column &&
      other.top == top &&
      other.bottom == bottom &&
      other.inSystemBar == inSystemBar;

  @override
  int get hashCode => Object.hash(edge, column, top, bottom, inSystemBar);

  @override
  String toString() => 'SideRail(${edge.name}, $column, top: $top, '
      'bottom: $bottom${inSystemBar ? ', in the system bar' : ''})';
}

/// The Duo's hinge as UIKit reports it (`UIHinge.Status`: `.unknown`,
/// `.closed`, `.partiallyOpen` = [halfOpen], `.fullyOpen` = [flat]). Only
/// [halfOpen] makes the fold an ACTIVE reserved region; the layout keeps the
/// same seam in every state (HIG: small rearrangements only).
enum HingeStatus { unknown, closed, halfOpen, flat }

/// What the native bridge (plan DUO-29, `lib/services/duo_geometry.dart`)
/// knows about the Duo's current window; null everywhere else (iOS < 27.1,
/// Android) and before its first report.
@immutable
class DuoGeometry {
  const DuoGeometry({
    this.fold,
    this.hinge = HingeStatus.unknown,
    this.verticalBarEdge = VerticalBarEdge.unspecified,
    this.systemDirection = TextDirection.ltr,
    this.occlusion = const [],
    this.reduceTransparency = false,
  });

  /// The fold's reserved division region in window coordinates (pt),
  /// including the inactive one when the phone is flat (reported as a line,
  /// widened to [kFoldWidth]), or null when the window does not span the
  /// fold.
  final Rect? fold;

  final HingeStatus hinge;

  final VerticalBarEdge verticalBarEdge;

  /// The SYSTEM's layout direction that [verticalBarEdge] is relative to
  /// (the device's language, not the app's locale).
  final TextDirection systemDirection;

  /// The cameras' reserved regions (occlusion, margins included) in window
  /// coordinates: the side rail stays below them.
  final List<Rect> occlusion;

  /// `UIAccessibility.isReduceTransparencyEnabled`: glass bars turn opaque
  /// (DUO-33).
  final bool reduceTransparency;

  /// The physical edge of the vertical bar.
  RailEdge get railEdge => switch (verticalBarEdge) {
        VerticalBarEdge.unspecified => RailEdge.none,
        VerticalBarEdge.leading =>
          systemDirection == TextDirection.ltr ? RailEdge.left : RailEdge.right,
        VerticalBarEdge.trailing =>
          systemDirection == TextDirection.ltr ? RailEdge.right : RailEdge.left,
      };

  @override
  bool operator ==(Object other) =>
      other is DuoGeometry &&
      other.fold == fold &&
      other.hinge == hinge &&
      other.verticalBarEdge == verticalBarEdge &&
      other.systemDirection == systemDirection &&
      listEquals(other.occlusion, occlusion) &&
      other.reduceTransparency == reduceTransparency;

  @override
  int get hashCode => Object.hash(fold, hinge, verticalBarEdge, systemDirection,
      Object.hashAll(occlusion), reduceTransparency);

  @override
  String toString() => 'DuoGeometry(fold: $fold, hinge: $hinge, '
      'verticalBarEdge: $verticalBarEdge, systemDirection: $systemDirection, '
      'occlusion: $occlusion, reduceTransparency: $reduceTransparency)';
}

/// The result of [computeLayout].
@immutable
class AdaptiveLayout {
  const AdaptiveLayout({
    required this.size,
    required this.padding,
    required this.tier,
    required this.panes,
    required this.seam,
    required this.foldMeasured,
    required this.railEdge,
    this.rail,
    this.reduceTransparency = false,
    this.hinge = HingeStatus.unknown,
  });

  /// The window (logical pt) and its safe-area insets.
  final Size size;
  final EdgeInsets padding;

  final LayoutTier tier;

  /// The content panes in PHYSICAL order (window coordinates, inside the
  /// safe area): one for [LayoutTier.compact]; for the split tiers the
  /// left / top pane first, then the right / bottom one. The order does not
  /// follow the text direction: in RTL the primary pane (the list, "read")
  /// is the right one, so a consumer that assigns roles must mirror
  /// [LayoutTier.splitVertical] itself (stacked panes are not mirrored).
  final List<Rect> panes;

  /// The strip between the two panes, centred on the fold: the measured
  /// fold when the bridge reported one ([foldMeasured]), otherwise an
  /// estimate (the window's centre line, [kPaneGap] wide). Null in
  /// [LayoutTier.compact]. No control may sit on it.
  final Rect? seam;

  /// [seam] is the fold the bridge measured, not the estimate.
  final bool foldMeasured;

  /// The physical edge of the side rail, [RailEdge.none] without one.
  final RailEdge railEdge;

  /// The side rail's place, when the bridge reports a vertical bar; null
  /// otherwise (then everything lays out exactly as without the bridge).
  final SideRail? rail;

  /// The bridge reports Reduce Transparency (DUO-33).
  final bool reduceTransparency;

  /// The Duo's hinge as last reported (Stand vs Desk, DESIGN.md §4.4);
  /// [HingeStatus.unknown] without the bridge.
  final HingeStatus hinge;

  /// The insets the content keeps: [padding], with the rail's edge widened
  /// when the rail takes a column of its own.
  EdgeInsets get contentPadding => rail?.contentPadding(padding) ?? padding;

  bool get isCompact => tier == LayoutTier.compact;
  bool get isSplit => !isCompact;

  /// The axis the panes follow: vertical (stacked) for
  /// [LayoutTier.splitHorizontal], horizontal (side by side) for
  /// [LayoutTier.splitVertical], null when there is one pane.
  Axis? get paneAxis => switch (tier) {
        LayoutTier.compact => null,
        LayoutTier.splitHorizontal => Axis.vertical,
        LayoutTier.splitVertical => Axis.horizontal,
      };

  /// The safe content rect: the window minus its safe-area insets (and the
  /// rail's column, see [contentPadding]).
  Rect get safeRect => contentPadding.deflateRect(Offset.zero & size);

  @override
  bool operator ==(Object other) =>
      other is AdaptiveLayout &&
      other.size == size &&
      other.padding == padding &&
      other.tier == tier &&
      listEquals(other.panes, panes) &&
      other.seam == seam &&
      other.foldMeasured == foldMeasured &&
      other.railEdge == railEdge &&
      other.rail == rail &&
      other.reduceTransparency == reduceTransparency &&
      other.hinge == hinge;

  @override
  int get hashCode => Object.hash(size, padding, tier, Object.hashAll(panes),
      seam, foldMeasured, railEdge, rail, reduceTransparency, hinge);

  @override
  String toString() => 'AdaptiveLayout($tier, size: $size, padding: $padding, '
      'panes: $panes, seam: $seam${foldMeasured ? ' (measured)' : ''}, '
      'rail: ${rail ?? railEdge}'
      '${reduceTransparency ? ', reduce transparency' : ''})';
}

/// The layout for a window of [size] with safe-area [padding] and, on an
/// iPhone Duo with the native bridge, its [geometry]. Pure: same input, same
/// output.
///
/// The seam sits on the fold: the window's centre line along its long axis
/// (x ≈ 475.5 in the Duo's inner landscape, y ≈ 475.5 in its portrait [I]),
/// or the fold the bridge measured when it crosses the window along the
/// seam's axis. It does not move between flat and half-open. The panes are
/// what is left of the safe area on each side of it.
///
/// With a vertical bar reported ([DuoGeometry.verticalBarEdge]) the layout
/// gets a [SideRail]; the panes then also clear the rail's column where it
/// is not the system's own inset ([AdaptiveLayout.contentPadding]).
AdaptiveLayout computeLayout(
  Size size,
  EdgeInsets padding, [
  DuoGeometry? geometry,
]) {
  final tier = tierFor(size);
  final railEdge = geometry?.railEdge ?? RailEdge.none;
  final rail = sideRailFor(size, padding, geometry);
  final reduceTransparency = geometry?.reduceTransparency ?? false;
  final safe = (rail?.contentPadding(padding) ?? padding)
      .deflateRect(Offset.zero & size);
  if (tier == LayoutTier.compact) {
    return AdaptiveLayout(
      size: size,
      padding: padding,
      tier: tier,
      panes: [safe],
      seam: null,
      foldMeasured: false,
      railEdge: railEdge,
      rail: rail,
      reduceTransparency: reduceTransparency,
      hinge: geometry?.hinge ?? HingeStatus.unknown,
    );
  }

  final sideBySide = tier == LayoutTier.splitVertical;
  final measured = _measuredSeam(size, geometry?.fold, sideBySide: sideBySide);
  final Rect seam;
  if (measured != null) {
    seam = measured;
  } else if (sideBySide) {
    final x = size.width / 2;
    seam = Rect.fromLTRB(x - kPaneGap / 2, 0, x + kPaneGap / 2, size.height);
  } else {
    final y = size.height / 2;
    seam = Rect.fromLTRB(0, y - kPaneGap / 2, size.width, y + kPaneGap / 2);
  }

  final List<Rect> panes = sideBySide
      ? [
          Rect.fromLTRB(
              safe.left, safe.top, math.max(safe.left, seam.left), safe.bottom),
          Rect.fromLTRB(math.min(safe.right, seam.right), safe.top, safe.right,
              safe.bottom),
        ]
      : [
          Rect.fromLTRB(
              safe.left, safe.top, safe.right, math.max(safe.top, seam.top)),
          Rect.fromLTRB(safe.left, math.min(safe.bottom, seam.bottom),
              safe.right, safe.bottom),
        ];
  return AdaptiveLayout(
    size: size,
    padding: padding,
    tier: tier,
    panes: panes,
    seam: seam,
    foldMeasured: measured != null,
    railEdge: railEdge,
    rail: rail,
    reduceTransparency: reduceTransparency,
    hinge: geometry?.hinge ?? HingeStatus.unknown,
  );
}

/// The [SideRail] for a window of [size] with safe-area [padding] when the
/// bridge's [geometry] reports a vertical bar; null otherwise.
///
/// The rail takes the bar's own inset when it is at least
/// [kSideRailMinWidth] wide (the Duo's outer display: ~91 pt, so the
/// content keeps its 375 pt), else a [kSideRailMinWidth] column at the
/// edge. It starts under the lowest camera region in the upper half of its
/// column; wherever the column overlaps the system's strip (any inset on
/// its edge, even one narrower than the rail) also under the vertical
/// status the system draws there ([kVerticalIslandEstimate] stands in for
/// an unreported camera). A camera in the lower half ends it instead
/// ([SideRail.bottom]).
/// Every input is re-read on each report, so a growing Dynamic Island (a Live
/// Activity widens the bar and lengthens the island, DUO-68) moves it.
SideRail? sideRailFor(Size size, EdgeInsets padding, DuoGeometry? geometry) {
  final edge = geometry?.railEdge ?? RailEdge.none;
  if (edge == RailEdge.none) return null;
  final inset = edge == RailEdge.left ? padding.left : padding.right;
  final inSystemBar = inset >= kSideRailMinWidth;
  final width = math.min(inSystemBar ? inset : kSideRailMinWidth, size.width);
  final column = edge == RailEdge.left
      ? Rect.fromLTWH(0, 0, width, size.height)
      : Rect.fromLTWH(size.width - width, 0, width, size.height);
  // A camera in the column's upper half is above the rail; one in its
  // lower half (the cover in landscape with the camera edge down: the bar
  // follows the camera) is below it and ends the rail there.
  double? camera;
  double? low;
  for (final region in geometry!.occlusion) {
    if (region.isEmpty || !region.overlaps(column)) continue;
    if (region.center.dy < size.height / 2) {
      camera = math.max(camera ?? 0, region.bottom);
    } else {
      low = math.min(low ?? size.height, region.top);
    }
  }
  // Wherever the rail's column overlaps the system's strip (any inset at
  // all, not only one wide enough to hold the rail), the camera and the
  // vertical status are above it: `verticalBarEdge` names the preferred
  // edge even for a narrower bar, so a 1..79 pt inset is possible. With the
  // camera below, only the status is above ([U]: where the system draws it
  // in that pose is unmeasured; the estimate assumes the top of the bar).
  final inStrip = inset > 0;
  final top = inStrip
      ? math.max(padding.top,
              camera ?? (low == null ? kVerticalIslandEstimate : 0)) +
          kVerticalStatusExtent +
          kSideRailGap
      : (camera == null
          ? padding.top
          : math.max(padding.top, camera + kSideRailGap));
  final end = size.height - padding.bottom;
  return SideRail(
    edge: edge,
    column: column,
    top: top,
    bottom: low == null ? end : math.min(end, low - kSideRailGap),
    inSystemBar: inSystemBar,
  );
}

/// The bridge's [fold] as a seam across the whole window, when it fits this
/// window and runs along the seam's axis; null otherwise (a stale report
/// from before a rotation or resize falls back to the estimate).
Rect? _measuredSeam(Size size, Rect? fold, {required bool sideBySide}) {
  if (fold == null || fold.isEmpty) return null;
  final window = Offset.zero & size;
  if (!window.overlaps(fold)) return null;
  if (sideBySide) {
    // A vertical strip strictly inside the window's width.
    if (fold.height < fold.width) return null;
    if (fold.left <= 0 || fold.right >= size.width) return null;
    return Rect.fromLTRB(fold.left, 0, fold.right, size.height);
  }
  if (fold.width < fold.height) return null;
  if (fold.top <= 0 || fold.bottom >= size.height) return null;
  return Rect.fromLTRB(0, fold.top, size.width, fold.bottom);
}

/// Horizontal padding that centres a column of at most [maxWidth] in a
/// box [width] wide whose own safe-area insets are [insets] (left/right).
/// Below the cap it is exactly the insets, so narrow layouts are untouched.
EdgeInsets centeredColumnInsets(
  double width,
  EdgeInsets insets, {
  double maxWidth = kContentMaxWidth,
}) {
  final extra = math.max(0.0, (width - insets.horizontal - maxWidth) / 2);
  return EdgeInsets.only(
      left: insets.left + extra, right: insets.right + extra);
}

/// Hands the [AdaptiveLayout] of the app's window down the tree (installed
/// once, in the app's `MaterialApp.builder`).
class AdaptiveScope extends InheritedWidget {
  const AdaptiveScope({super.key, required this.layout, required super.child});

  final AdaptiveLayout layout;

  /// The nearest scope's layout; without one (isolated widget tests),
  /// computed from the [MediaQuery] without Duo geometry.
  static AdaptiveLayout of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AdaptiveScope>();
    return scope?.layout ??
        computeLayout(
            MediaQuery.sizeOf(context), MediaQuery.paddingOf(context));
  }

  static AdaptiveLayout? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdaptiveScope>()?.layout;

  @override
  bool updateShouldNotify(AdaptiveScope oldWidget) =>
      layout != oldWidget.layout;
}

/// Computes the layout from the window's [MediaQuery] and the bridge's
/// [geometry] (`DuoGeometryService.geometry`; null = no bridge) and installs an
/// [AdaptiveScope] above [child].
class AdaptiveRoot extends StatelessWidget {
  const AdaptiveRoot({super.key, this.geometry, required this.child});

  /// The Duo bridge's reports; null = no bridge.
  final ValueListenable<DuoGeometry?>? geometry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final source = geometry;
    if (source == null) {
      return AdaptiveScope(layout: computeLayout(size, padding), child: child);
    }
    return ValueListenableBuilder<DuoGeometry?>(
      valueListenable: source,
      child: child,
      builder: (context, duo, child) => AdaptiveScope(
        layout: computeLayout(size, padding, duo),
        child: child!,
      ),
    );
  }
}

/// Centres [child] in a column at most [maxWidth] wide. Where the incoming
/// width is within the cap this is a zero padding: the child gets exactly
/// the constraints it had, so narrow layouts do not change.
class CenteredColumn extends StatelessWidget {
  const CenteredColumn({
    super.key,
    this.maxWidth = kContentMaxWidth,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => Padding(
          padding: constraints.hasBoundedWidth
              ? centeredColumnInsets(constraints.maxWidth, EdgeInsets.zero,
                  maxWidth: maxWidth)
              : EdgeInsets.zero,
          child: child,
        ),
      );
}
