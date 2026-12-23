/// Tokens for the rows, navigation and faces of the kit (DESIGN.md §3.10,
/// §5.10–§5.16, §5.20–§5.26) that `ds.dart` does not carry. Read them through
/// [DsNavTokens] / [DsNavType] on the usual [Ds.of] result, and the plain
/// numbers through [DsNavSize], [DsNavRadius] and [DsNavMotion].
library;

import 'package:flutter/material.dart';

import 'ds.dart';

/// Colours and shadows of the kit's controls.
extension DsNavTokens on Ds {
  /// §3.10: the app mark is the same in both themes and in Increase
  /// Contrast (an icon, not a themed surface): fill #000000 …
  Color get markFill => _markFill;

  /// … with a 1 pt #2C2C2E edge …
  Color get markEdge => _markEdge;

  /// … and the `shield.check` glyph in the `approve` blue #0A68F0.
  Color get markGlyph => _markGlyph;

  /// §5.16 switch thumb: "white thumb 27 with shadow"
  /// (0 3px 8px rgba(0,0,0,0.15), 0 1px 1px rgba(0,0,0,0.16)).
  List<BoxShadow> get switchThumbShadow => _thumbShadow;
}

const _markFill = Color(0xFF000000);
const _markEdge = Color(0xFF2C2C2E);
const _markGlyph = Color(0xFF0A68F0);
const _thumbShadow = [
  BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 3)),
  BoxShadow(color: Color(0x29000000), blurRadius: 1, offset: Offset(0, 1)),
];

/// Text styles derived from §3.4 that [DsType] does not name.
extension DsNavType on DsType {
  /// `caption2` 600 (the DEMO pill, §5.13); the caller upper-cases.
  TextStyle get caption2Strong =>
      caption2.copyWith(fontWeight: FontWeight.w600);
}

/// Sizes of §5.10–§5.26 not in [DsSize].
abstract final class DsNavSize {
  /// §5.21: items 116×54 inside the 360×62 capsule (inset 4, gap 2).
  static const double tabItemW = 116, tabItemH = 54;

  /// §5.22: items 108×36 inside the 340×44 capsule (pad 4, gap 2).
  static const double standItemW = 108, standItemH = 36;

  /// §5.20: badge min 18×18.
  static const double badge = 18;

  /// §5.20: the badge sits 10 in from the symbol's trailing edge, 4 above
  /// its top.
  static const double badgeInset = 10, badgeRaise = 4;

  /// §5.16 switch: track 51×31, thumb 27 (inset 2).
  static const double switchW = 51, switchH = 31, switchThumb = 27;

  /// §5.16 account card avatar (44 on the phone, 36 compact).
  static const double avatar = 44, avatarCompact = 36;

  /// §5.16 account card height on the cover / spread.
  static const double rowAccount = 72, rowAccountCompact = 64;

  /// §5.13 DEMO pill height.
  static const double demoPill = 20;

  /// §5.10 selected-row wash inset.
  static const double selectInset = 4;

  /// Row chevron (§5.10, §5.16).
  static const double chevron = 13;

  /// §5.24 Touch ID cue capsule: 6 × 64.
  static const double cueThickness = 6, cueLength = 64;

  /// §5.24: the cue's top beside the side button — cover y 300, spread
  /// y 140 [U: measure on the device]; its glyph and label start 4 lower.
  static const double cueTopCover = 300, cueTopSpread = 140, cueLabelDrop = 4;

  /// §5.24 Stand / Desk: the 64×6 bar at x 40 on the top edge, "Touch ID"
  /// at x 40, y 10.
  static const double cueStandX = 40, cueStandLabelY = 10;

  /// §5.26 PIN plate height (compact box).
  static const double pinPlate = 127;

  /// §3.10 app mark sizes.
  static const List<double> markSizes = [28, 40, 48, 56];

  /// §5.23 status face subhead measure (mockups: max 330).
  static const double faceMeasure = 330;

  /// The status face tile (§5.23) and the numbered disc of a how-to step
  /// (§13 A10).
  static const double faceTile = 48;
  static const double stepDisc = 24;

  /// The how-to steps' widest line (the spread's right page: 392).
  static const double faceStepsMeasure = 392;
}

/// Radii of §5.20 not expressible as a capsule.
abstract final class DsNavRadius {
  /// Selected lozenge of a strip tab item (44×56, r 16).
  static const Radius stripTabLozenge = Radius.circular(16);

  /// Selected-row wash (§3.6: 12, with wells).
  static const Radius selectWash = DsRadius.well;
}

/// Motion of §3.8 used by the kit's controls.
abstract final class DsNavMotion {
  /// Touch ID cue: opacity 1 ↔ this, over [DsMotion.cuePulse].
  static const double cueLow = 0.4;

  /// The switch thumb's slide.
  static const Duration switchToggle = Duration(milliseconds: 200);
}
