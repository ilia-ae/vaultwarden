import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Adaptive layout for the iPhone Duo (and iPad): one layout that depends on
/// the AVAILABLE size, never on the device model or the posture.
///
/// [computeLayout] is a pure function of the window size, its safe-area
/// insets and — once the native bridge (plan DUO-29) reports it — the Duo's
/// fold and vertical-bar geometry ([DuoGeometry]). [AdaptiveScope] hands its
/// result down the tree.
///
/// Every screen up to 466 pt wide (all iPhones in portrait, the Duo's outer
/// display) is [LayoutTier.compact], and the width caps below never bite
/// there: those layouts stay pixel-identical.

/// The widest phone screen in portrait (the iPhone Duo's outer display).
/// Width caps that would otherwise change a phone's portrait layout (the
/// top bar's tab group) only start above it.
const double kCompactPhoneMaxWidth = 466;

/// The widest single content column (lists, PIN tools, error and loading
/// screens), gutters included. Setup keeps its own, narrower 480.
const double kContentMaxWidth = 560;

/// The widest dialog.
const double kDialogMaxWidth = 480;

/// The gap between two panes where the bridge has not measured the fold
/// (iPad, or a Duo before DUO-29): a plain gutter.
const double kPaneGap = 24;

/// The Duo's fold (reserved division region) is reported as 40 pt wide [R].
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

/// The Duo's hinge as UIKit reports it (`UIHingeInteraction` status). Only
/// [halfOpen] makes the fold an ACTIVE reserved region; the layout keeps the
/// same seam in every state (HIG: small rearrangements only).
enum HingeStatus { unknown, closed, halfOpen, flat }

/// What the native bridge (plan DUO-29, a MethodChannel) knows about the
/// Duo's current window; null everywhere else (older iOS, iPhone, iPad,
/// Android) and until the bridge lands.
@immutable
class DuoGeometry {
  const DuoGeometry({
    this.fold,
    this.hinge = HingeStatus.unknown,
    this.verticalBarEdge = VerticalBarEdge.unspecified,
    this.systemDirection = TextDirection.ltr,
  });

  /// The fold's reserved division region in window coordinates (pt),
  /// including the inactive one when the phone is flat, or null when the
  /// window does not span the fold.
  final Rect? fold;

  final HingeStatus hinge;

  final VerticalBarEdge verticalBarEdge;

  /// The SYSTEM's layout direction that [verticalBarEdge] is relative to
  /// (the device's language, not the app's locale).
  final TextDirection systemDirection;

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
      other.systemDirection == systemDirection;

  @override
  int get hashCode =>
      Object.hash(fold, hinge, verticalBarEdge, systemDirection);

  @override
  String toString() => 'DuoGeometry(fold: $fold, hinge: $hinge, '
      'verticalBarEdge: $verticalBarEdge, systemDirection: $systemDirection)';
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

  /// The safe content rect: the window minus its safe-area insets.
  Rect get safeRect => padding.deflateRect(Offset.zero & size);

  @override
  bool operator ==(Object other) =>
      other is AdaptiveLayout &&
      other.size == size &&
      other.padding == padding &&
      other.tier == tier &&
      listEquals(other.panes, panes) &&
      other.seam == seam &&
      other.foldMeasured == foldMeasured &&
      other.railEdge == railEdge;

  @override
  int get hashCode => Object.hash(
      size, padding, tier, Object.hashAll(panes), seam, foldMeasured, railEdge);

  @override
  String toString() => 'AdaptiveLayout($tier, size: $size, padding: $padding, '
      'panes: $panes, seam: $seam${foldMeasured ? ' (measured)' : ''}, '
      'rail: $railEdge)';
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
AdaptiveLayout computeLayout(
  Size size,
  EdgeInsets padding, [
  DuoGeometry? geometry,
]) {
  final tier = tierFor(size);
  final safe = padding.deflateRect(Offset.zero & size);
  final railEdge = geometry?.railEdge ?? RailEdge.none;
  if (tier == LayoutTier.compact) {
    return AdaptiveLayout(
      size: size,
      padding: padding,
      tier: tier,
      panes: [safe],
      seam: null,
      foldMeasured: false,
      railEdge: railEdge,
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
/// [geometry] (null until DUO-29 provides a listenable) and installs an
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
