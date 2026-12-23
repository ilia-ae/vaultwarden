// The five frames of DESIGN.md §4, derived from measurements (window size,
// the bridge's vertical bar, fold and hinge) — never from the device name.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/adaptive.dart';
import '../theme/ds.dart';

/// Where the app is drawn.
enum UiFrame {
  /// iPhone (and Android phones, iPhone landscape, narrow windows): status
  /// bar on top, glass tab bar at the bottom.
  phone,

  /// iPhone Duo cover (466×678): ~375 pt of content and the system's
  /// vertical bar on the right that holds the app's strip.
  cover,

  /// Inner display in landscape (951×669) — and iPad / wide windows: list on
  /// the left page, decision on the right page, strip on the right edge.
  spread,

  /// Inner display in portrait (669×951): page on top, ground below.
  stand,

  /// Stand, half-open on a table: wider fold margins, bigger phrase.
  desk,
}

extension UiFrameX on UiFrame {
  bool get isCompact => this == UiFrame.phone || this == UiFrame.cover;
  bool get isStacked => this == UiFrame.stand || this == UiFrame.desk;

  /// The phrase size of the frame (§5.5).
  double get phraseSize => switch (this) {
        UiFrame.phone => 24,
        UiFrame.cover || UiFrame.spread => 22,
        UiFrame.stand => 28,
        UiFrame.desk => 30,
      };

  /// Content margin from the frame's edges (§3.5).
  double get margin => switch (this) {
        UiFrame.phone || UiFrame.cover => DsSize.marginCompact,
        UiFrame.spread => DsSize.marginSpreadLeft,
        UiFrame.stand || UiFrame.desk => DsSize.marginStand,
      };
}

/// The frame for [layout].
UiFrame frameFor(AdaptiveLayout layout) {
  switch (layout.tier) {
    case LayoutTier.compact:
      final rail = layout.rail;
      return rail != null && rail.inSystemBar ? UiFrame.cover : UiFrame.phone;
    case LayoutTier.splitVertical:
      return UiFrame.spread;
    case LayoutTier.splitHorizontal:
      return layout.hinge == HingeStatus.halfOpen ? UiFrame.desk : UiFrame.stand;
  }
}

/// Geometry of the current frame, for shells and screens.
@immutable
class FrameGeometry {
  const FrameGeometry({
    required this.frame,
    required this.layout,
    required this.content,
    required this.strip,
    required this.left,
    required this.right,
    required this.fold,
  });

  factory FrameGeometry.of(AdaptiveLayout layout) {
    final frame = frameFor(layout);
    final size = layout.size;
    final pad = layout.padding;
    switch (frame) {
      case UiFrame.phone:
        final content = Rect.fromLTRB(
            pad.left, 0, size.width - pad.right, size.height);
        return FrameGeometry(
            frame: frame, layout: layout, content: content,
            strip: null, left: null, right: null, fold: null);
      case UiFrame.cover:
        final rail = layout.rail!;
        final strip = rail.column;
        final content = rail.edge == RailEdge.right
            ? Rect.fromLTRB(pad.left, 0, strip.left, size.height)
            : Rect.fromLTRB(strip.right, 0, size.width - pad.right, size.height);
        return FrameGeometry(
            frame: frame, layout: layout, content: content,
            strip: strip, left: null, right: null, fold: null);
      case UiFrame.spread:
        // The strip: the system's bar when it holds one (Duo), else an app
        // column of the same width at the rail's edge (iPad, wide windows:
        // the right edge). The pages stay physical: left and right of the
        // fold, whichever edge the bar is on (the other landscape
        // orientation, a right-to-left system).
        final rail = layout.rail;
        final stripW = rail?.column.width ?? 84.0;
        final onLeft = rail?.edge == RailEdge.left;
        final Rect strip;
        if (rail != null && rail.inSystemBar) {
          strip = rail.column;
        } else if (onLeft) {
          strip = Rect.fromLTRB(pad.left, 0, pad.left + stripW, size.height);
        } else {
          strip = Rect.fromLTRB(size.width - pad.right - stripW, 0,
              size.width - pad.right, size.height);
        }
        final seam = layout.seam!;
        final foldX = seam.center.dx;
        final content = onLeft
            ? Rect.fromLTRB(strip.right, 0, size.width - pad.right, size.height)
            : Rect.fromLTRB(pad.left, 0, strip.left, size.height);
        return FrameGeometry(
          frame: frame,
          layout: layout,
          content: content,
          strip: strip,
          left: Rect.fromLTRB(content.left, 0, foldX, size.height),
          right: Rect.fromLTRB(foldX, 0, content.right, size.height),
          fold: _band(layout, Rect.fromLTRB(foldX - DsSize.foldClear, 0,
              foldX + DsSize.foldClear, size.height)),
        );
      case UiFrame.stand:
      case UiFrame.desk:
        final seam = layout.seam!;
        final foldY = seam.center.dy;
        final clear =
            frame == UiFrame.desk ? DsSize.foldClearDesk : DsSize.foldClear;
        return FrameGeometry(
          frame: frame,
          layout: layout,
          content: Rect.fromLTRB(pad.left, 0, size.width - pad.right, size.height),
          strip: null,
          left: Rect.fromLTRB(pad.left, 0, size.width - pad.right, foldY),
          right: Rect.fromLTRB(pad.left, foldY, size.width - pad.right, size.height),
          fold: _band(layout,
              Rect.fromLTRB(0, foldY - clear, size.width, foldY + clear)),
        );
    }
  }

  /// The fold band: the clearance around the fold's centre, widened to the
  /// fold the bridge measured when that is wider (UIKit's division frame
  /// includes the margins it wants kept free, §8.2).
  static Rect _band(AdaptiveLayout layout, Rect clearance) {
    final seam = layout.seam;
    if (!layout.foldMeasured || seam == null) return clearance;
    return clearance.expandToInclude(seam);
  }

  final UiFrame frame;
  final AdaptiveLayout layout;

  /// Where app content may draw (window coordinates; strip excluded).
  final Rect content;

  /// The strip column (cover / spread), physical right edge normally.
  final Rect? strip;

  /// Spread: the left page; Stand/Desk: the top half (read zone).
  final Rect? left;

  /// Spread: the right page; Stand/Desk: the bottom half (decide zone).
  final Rect? right;

  /// The fold band: nothing tappable, no text (R8).
  final Rect? fold;

  /// The y where the strip's lanes may start: below the camera and the
  /// vertical status the system draws. DESIGN.md §4.2 draws that zone to
  /// 104 (lanes from 112); the bridge's measured rail top wins when lower.
  /// Never so low that the top lane ([DsSize.stripTopLane]) would pass
  /// [stripBottom]: the lane stays in the window.
  double get stripTop => math.min(math.max(layout.rail?.top ?? 112, 112),
      math.max(0.0, stripBottom - DsSize.stripTopLane));

  /// The y where the strip ends: the window's bottom safe edge, or above a
  /// camera at the bottom of the bar ([SideRail.bottom]: the cover in
  /// landscape with the camera edge down). The tab capsule sits on it.
  double get stripBottom =>
      layout.rail?.bottom ?? size.height - padding.bottom;

  Size get size => layout.size;
  EdgeInsets get padding => layout.padding;

  static FrameGeometry fromContext(BuildContext context) =>
      FrameGeometry.of(AdaptiveScope.of(context));
}
