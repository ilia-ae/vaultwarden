import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'adaptive.dart';

/// Half the width of the band around the fold's centre line that no
/// control may enter: half the fold (40 pt [R]) plus a 4 pt margin. With
/// the estimated 24 pt seam (no bridge yet) the panes still keep clear of
/// where the real fold is (x/y ≈ 455…495 on the Duo's inner display).
const double kSeamClearance = kFoldWidth / 2 + 4;

/// The band along the seam's axis (x side by side, y stacked) that no
/// control may enter, in window coordinates.
///
/// A fold the bridge measured ([AdaptiveLayout.foldMeasured], DUO-32) is
/// used exactly: UIKit's reserved-region frame already includes the
/// margins it wants around the fold for interactive content, and it is the
/// same rect flat and half-open (the panes do not move with the hinge).
/// Only the estimate (iPad, a Duo below iOS 27.1, before the first report)
/// keeps [kSeamClearance] around the centre line.
(double, double) seamBand(AdaptiveLayout layout) {
  final seam = layout.seam;
  assert(seam != null, 'seamBand needs a split layout');
  if (seam == null) return (0, 0);
  final sideBySide = layout.tier == LayoutTier.splitVertical;
  if (layout.foldMeasured) {
    return sideBySide ? (seam.left, seam.right) : (seam.top, seam.bottom);
  }
  final centre = sideBySide ? seam.center.dx : seam.center.dy;
  final half =
      math.max((sideBySide ? seam.width : seam.height) / 2, kSeamClearance);
  return (centre - half, centre + half);
}

/// The two pane REGIONS of a split [layout] inside a box of [box] whose
/// origin is the window's origin (a scaffold body that extends behind its
/// bar, or a screen without one): `first` = the left / top one, `second` =
/// the right / bottom one, in PHYSICAL order (see [AdaptiveLayout.panes]).
///
/// Each region reaches the box's outer edges (its own safe-area insets
/// apply there) and stops at the [seamBand]: [kSeamClearance] short of the
/// estimated seam's centre line, or exactly at the measured fold's frame
/// (DUO-32). A box shorter than the window (the keyboard is up) cuts the
/// bottom region, never the seam.
(Rect, Rect) paneRegions(AdaptiveLayout layout, Size box) {
  final seam = layout.seam;
  assert(seam != null, 'paneRegions needs a split layout');
  if (seam == null) return (Offset.zero & box, Rect.zero);
  final (bandStart, bandEnd) = seamBand(layout);
  if (layout.tier == LayoutTier.splitVertical) {
    final end = bandStart.clamp(0.0, box.width);
    final start = bandEnd.clamp(end, box.width);
    return (
      Rect.fromLTRB(0, 0, end, box.height),
      Rect.fromLTRB(start, 0, box.width, box.height),
    );
  }
  final end = bandStart.clamp(0.0, box.height);
  final start = bandEnd.clamp(end, box.height);
  return (
    Rect.fromLTRB(0, 0, box.width, end),
    Rect.fromLTRB(0, start, box.width, box.height),
  );
}

/// The two panes of a split [layout], laid out in [paneRegions] of this
/// widget's own box: [first] on the left / top, [second] on the right /
/// bottom. The box must start at the window's origin (see [paneRegions]).
///
/// Each pane sees only the safe-area insets of the window edges it touches:
/// the side that faces the seam is removed ([MediaQuery.removePadding]), so
/// a list in the left pane keeps the left inset and its top bar clearance,
/// and a list in the bottom pane does not clear the top bar again.
///
/// The order is physical, not directional: a screen that mirrors in RTL
/// swaps [first] and [second] itself (side-by-side panes only; stacked
/// panes keep "read on top, decide below" in every language).
class SplitPanes extends StatelessWidget {
  const SplitPanes({
    super.key,
    required this.layout,
    required this.first,
    required this.second,
  });

  final AdaptiveLayout layout;
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    final sideBySide = layout.tier == LayoutTier.splitVertical;
    return LayoutBuilder(
      builder: (context, constraints) {
        final (a, b) = paneRegions(layout, constraints.biggest);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: a,
              child: SplitPane(
                index: 0,
                child: MediaQuery.removePadding(
                  context: context,
                  removeRight: sideBySide,
                  removeBottom: !sideBySide,
                  child: first,
                ),
              ),
            ),
            Positioned.fromRect(
              rect: b,
              child: SplitPane(
                index: 1,
                child: MediaQuery.removePadding(
                  context: context,
                  removeLeft: sideBySide,
                  removeTop: !sideBySide,
                  child: second,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One pane of a [SplitPanes] (tests find the panes by this type).
class SplitPane extends StatelessWidget {
  const SplitPane({super.key, required this.index, required this.child});

  /// 0 = left / top, 1 = right / bottom.
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A fill behind one pane of a split [layout] ([pane]: 0 = left / top,
/// 1 = right / bottom, physical) and a line along the seam (plan STY-04:
/// the Verify half of the unfolded iPhone Duo is a pane of its own, not a
/// card). The fill reaches from the seam's centre line — over the band no
/// control may enter, which only ever holds paint — to the window's edge
/// less that edge's safe-area inset (the side rail's column stays clear).
/// Paint only: it takes no taps and has no semantics.
class PaneTint extends StatelessWidget {
  const PaneTint({
    super.key,
    required this.layout,
    required this.pane,
    this.fill,
    this.line,
  });

  final AdaptiveLayout layout;
  final int pane;
  final Color? fill;
  final Color? line;

  /// The tinted rect in a box of [box] (the window's origin) with the
  /// safe-area [padding]; null without a seam.
  static Rect? regionOf(
    AdaptiveLayout layout,
    int pane,
    Size box,
    EdgeInsets padding,
  ) {
    final seam = layout.seam;
    if (seam == null) return null;
    if (layout.tier == LayoutTier.splitVertical) {
      final x = seam.center.dx.clamp(0.0, box.width);
      return pane == 0
          ? Rect.fromLTRB(padding.left, 0, x, box.height)
          : Rect.fromLTRB(x, 0, box.width - padding.right, box.height);
    }
    final y = seam.center.dy.clamp(0.0, box.height);
    return pane == 0
        ? Rect.fromLTRB(0, 0, box.width, y)
        : Rect.fromLTRB(0, y, box.width, box.height);
  }

  @override
  Widget build(BuildContext context) {
    if (fill == null && line == null) return const SizedBox.shrink();
    final padding = MediaQuery.paddingOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final rect = regionOf(layout, pane, constraints.biggest, padding);
            if (rect == null || rect.isEmpty) return const SizedBox.shrink();
            return CustomPaint(
              key: const ValueKey('pane_tint'),
              size: constraints.biggest,
              painter: _PaneTintPainter(
                rect: rect,
                fill: fill,
                line: line,
                sideBySide: layout.tier == LayoutTier.splitVertical,
                seamAtStart: pane == 1,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PaneTintPainter extends CustomPainter {
  _PaneTintPainter({
    required this.rect,
    required this.fill,
    required this.line,
    required this.sideBySide,
    required this.seamAtStart,
  });

  final Rect rect;
  final Color? fill;
  final Color? line;
  final bool sideBySide;

  /// The seam is on the rect's left (top) edge, else on its right (bottom).
  final bool seamAtStart;

  @override
  void paint(Canvas canvas, Size size) {
    final f = fill;
    if (f != null) canvas.drawRect(rect, Paint()..color = f);
    final l = line;
    if (l == null) return;
    final paint = Paint()
      ..color = l
      ..strokeWidth = 1;
    if (sideBySide) {
      final x = seamAtStart ? rect.left + 0.5 : rect.right - 0.5;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), paint);
    } else {
      final y = seamAtStart ? rect.top + 0.5 : rect.bottom - 0.5;
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), paint);
    }
  }

  @override
  bool shouldRepaint(_PaneTintPainter old) =>
      old.rect != rect ||
      old.fill != fill ||
      old.line != line ||
      old.sideBySide != sideBySide ||
      old.seamAtStart != seamAtStart;
}
