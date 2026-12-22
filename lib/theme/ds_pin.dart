/// Tokens of the PIN tools (DESIGN.md §5.26, §9 B11–B15, B36, B44, B53)
/// that `ds.dart` does not carry: the per-frame rhythm of the tool pages,
/// the tool rows of the list and the digit / word cells of the tools.
/// Everything else comes from [Ds] (colours, type, radii).
library;

import 'package:flutter/painting.dart';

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
