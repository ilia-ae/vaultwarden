/// Sizes of the Setup flow (DESIGN.md §9.3 boards B17–B22, B38, B46) that
/// [DsSize] and the kit do not carry. Plain numbers only: every colour,
/// radius and text style still comes from [Ds].
library;

import 'package:flutter/painting.dart';

import 'ds.dart';

abstract final class DsSetupSize {
  /// B17: the app mark on Welcome (56); B46: on the spread's left page (40).
  static const double markWelcome = 56, markSpread = 40;

  /// B17: Welcome fact rows (tile 28 + body), 52 tall.
  static const double factRow = 52, factTile = 28;

  /// B18: server option rows (headline + footnote), 52 tall.
  static const double optionRow = 52;

  /// B21: two-step method rows (tile 36 + two lines), 56 tall.
  static const double methodRow = 56, methodTile = 36;

  /// B18: the certificate row (doc.badge 20 + name + chip line), 56 tall.
  static const double certRow = 56;

  /// B19: the certificate status row (tile 28 + two lines), 60 tall.
  static const double certStatusRow = 60;

  /// B46: the tagline under the name on the spread's left page wraps at
  /// 250 (two lines, 110–150), so the step rows start at 182.
  static const double spreadTagline = 250;

  /// B46: step rows on the spread's left page (44) and their marker: a
  /// filled `tint` dot (current) or a hollow `label2` ring (to come).
  static const double stepRow = DsSize.rowSettings, stepDot = 8;
  static const double stepRing = 1.5;

  /// The marker column of a step row (glyph 17 / dot 8, centred).
  static const double stepMarker = 20;

  /// B46: the spread primary is 200 wide (at least), trailing.
  static const double spreadPrimary = 200;

  /// Stand / Desk: one centred column at most this wide.
  static const double standColumn = 560;

  /// The Stand top bar under the status bar (§4.4: 40–92).
  static const double standBar = 52;

  /// The nav row on the phone (§4.1: 54–98).
  static const double navRow = 44;

  /// "rides 12 above the keyboard" (§9.3) and sits 8 above the home
  /// indicator otherwise.
  static const double keyboardGap = 12, bottomGap = 8;

  /// Status glyph before a footnote line (HTTPS line, error line).
  static const double lineGlyph = 14;

  /// The 5-tap version line: a 44 tall strip around the footnote.
  static const double versionStrip = DsSize.hit;

  /// The window in which five taps on the version open the demo.
  static const Duration demoTapWindow = Duration(seconds: 2);
}

/// The step marker ring of [DsSetupSize.stepDot] (radius = half).
BorderRadius get dsStepDotRadius => DsRadius.capsule(DsSetupSize.stepDot);
