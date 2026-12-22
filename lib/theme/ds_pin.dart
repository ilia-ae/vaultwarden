/// Tokens of the PIN tools (DESIGN.md §5.26, §9 B11–B15, B36, B44, B53)
/// that `ds.dart` does not carry: the per-frame rhythm of the tool pages,
/// the tool rows of the list and the digit / word cells of the tools.
/// Everything else comes from [Ds] (colours, type, radii).
library;

import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/physics.dart';

import 'ds.dart';

/// Measurements of the PIN area, per frame (all in pt).
abstract final class DsPinSize {
  /// B11: tool rows 64 with a 36 glyph tile (r 10, glyph 20).
  static const double toolRow = 64;
  static const double toolTile = 36;

  /// The text start of a tool row (12 + 36 + 12): its hairline indent.
  static const double toolRowIndent = 60;

  /// Phone nav row (§4.1: 54–98).
  static const double navRow = 44;

  /// Phone: content starts 8 under the nav row (plate at 106).
  static const double phoneTop = 8;

  /// Cover: the title row (`title3` at 12–37, 44 hit); content from 48.
  static const double coverHeader = 48;

  /// Spread left page header: title 16–41, Wipe circle 7–51; the intro
  /// starts at 49.
  static const double spreadHeader = 49;

  /// Spread right page: the plate's caps line starts at 24.
  static const double spreadRightTop = 24;

  /// Stand / Desk top bar (40–92 under the 40 status bar).
  static const double standBar = 52;

  /// Stand: the ruled plate block starts 12 under the top bar (104).
  static const double standTop = 12;

  /// Stand: the ground half's content starts 20 under the fold (515).
  static const double standBottomTop = 20;

  /// Gap between a block and the next section header: 24 on the phone,
  /// the spread and Stand; 16 on the cover (B36).
  static const double blockGap = 24;
  static const double blockGapTight = 16;

  /// Gap inside a block (header → box, field → attached box).
  static const double inner = 8;

  /// Phone root: room for the glass tab bar under the content.
  static const double phoneTabBarRoom = 104;

  /// Space left under the last block of a page.
  static const double pageEnd = 24;

  /// Learn and picker sheets: the widest their text column gets.
  static const double sheetMeasure = 560;

  /// Digit cells of the per-digit breakdown and the Legacy walk.
  static const double cell = 36, cellTall = 44;

  /// BIP39 word cells (PIN 24 mirror).
  static const double wordCell = 64, wordCellTall = 44;

  /// Ruled code blocks (paper template, worked examples).
  static const double codePad = 12;
}

/// Motion of the PIN area: `appSpring` (§3.8, response 0.40 s, damping
/// 0.80) as a curve, e.g. for scrolling a field into view.
abstract final class DsPinMotion {
  static const Curve spring = _PinSpring();
}

class _PinSpring extends Curve {
  const _PinSpring();

  static final SpringSimulation _sim =
      SpringSimulation(DsMotion.spring, 0, 1, 0);

  @override
  double transformInternal(double t) =>
      _sim.x(t * DsMotion.unfold.inMilliseconds / 1000);
}

/// Radii of the PIN area not in [DsRadius].
abstract final class DsPinRadius {
  /// Digit / word cells: as wells and fields.
  static const Radius cell = DsRadius.well;

  /// Code blocks on a Learn page.
  static const Radius code = DsRadius.well;
}

/// Colours of the PIN tools, read from the [Ds] roles (no new hex values).
extension DsPinTokens on Ds {
  /// A digit or word cell: recessed like a well.
  Color get pinCellFill => colors.well;
  Color get pinCellEdge => colors.wellEdge;

  /// A cell that failed a check (invalid word, non-digit).
  Color get pinCellError => colors.danger;

  /// A cell still being typed / needing confirmation.
  Color get pinCellPending => colors.caution;

  /// Code blocks on Learn pages: `control` on page.
  Color get pinCodeFill => colors.control;
}

// ── PIN Shift ──

/// PIN Shift's measurements (B12, B36, B44).
abstract final class DsPinShift {
  /// Options: the "Direction" row is 52 with a 168 wide segmented control.
  static const double directionRow = 52;
  static const double directionSegmented = 168;

  /// Above this text scale the segmented control goes under its label.
  static const double stackedTextScale = 1.35;
}

// ── PIN 24 ──

/// Measurements of the PIN 24 page (§9 B13) not in [DsPinSize].
abstract final class DsPin24Size {
  /// Banners (§5.3): at least 56 tall, 10 above and below the text line.
  static const double bannerMin = 56;
  static const double bannerPadV = 10;

  /// The Output row of the Mode box: 52 tall, segmented 168 wide.
  static const double segmentRow = 52;
  static const double segmentWidth = 168;

  /// The derived password on the plate: `monoPhrase` 22/28 (the Legacy
  /// plate's 20-character size, B15).
  static const double passwordSize = 22;

  /// The long secure field of the seed (§5.17): at least 96 tall.
  static const double seedField = 96;
}

// ── YubiKey · Legacy mask ──

/// Measurements of the YubiKey (B14) and Legacy mask (B15) pages.
abstract final class DsPinYkSize {
  /// B14 context box: 64 tall, padding 12, glyph tile 36, gap 12.
  static const double context = 64;
  static const double contextPad = 12;

  /// A value row's second line (field number · origin) under its name.
  static const double metaGap = 2;

  /// Space between groups of four characters of a shown value (§3.4:
  /// PIN groups split by 12).
  static const double groupGap = 12;

  /// Legacy walk cells (positions 1–20): at least 44 wide and 50 tall, 4
  /// apart.
  static const double walkCell = DsPinSize.cellTall;
  static const double walkCellTall = 50;
  static const double walkGap = 4;
}

/// Colours and styles of the YubiKey and Legacy mask pages (from [Ds]
/// roles; no new hex values).
extension DsPinYkTokens on Ds {
  /// B15 output plate value: `monoData` 22/28 600.
  TextStyle get pinLegacyOutput => text.monoPhrase(22);

  /// The step numbers of a walk cell ("→2,5"): `caption2` 600.
  TextStyle get pinWalkSteps =>
      text.caption2.copyWith(fontWeight: FontWeight.w600);

  /// A visited walk cell: recessed like a well, `label2` edge; a cell
  /// visited twice (its output forced to 0) has a `caution` edge; an
  /// unvisited one only a `separator` edge.
  Color get pinWalkVisitedFill => colors.well;
  Color get pinWalkVisitedEdge => colors.label2;
  Color get pinWalkRevisitEdge => colors.caution;
  Color get pinWalkIdleEdge => colors.separator;
}
