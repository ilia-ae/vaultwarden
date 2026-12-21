/// Tokens of the controls and overlays kit (DESIGN.md §5.16–§5.19) that
/// [Ds] does not carry yet: the action-sheet group fill, the sheet grabber,
/// the segmented thumb's and the switch thumb's shadows. Kept here so the
/// kit (lib/ui/kit/controls.dart, overlays.dart) holds no literal.
library;

import 'package:flutter/painting.dart';

import 'ds.dart';

extension DsOverlayTokens on Ds {
  /// Action sheet groups (§5.19): "page dark #2C2C2E · light #FFFFFF" —
  /// the same in Increase Contrast.
  Color get actionSheetFill =>
      isDark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF);

  /// The sheet grabber (§5.19): `label2` at 40 %.
  Color get grabber => colors.label2.withValues(alpha: 0.4);

  /// The segmented thumb (§5.17): 0 1px 3px rgba(0,0,0,0.25).
  List<BoxShadow> get segmentedThumbShadow => const [
        BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1)),
      ];

  /// The switch thumb (§5.16, sys-controls board):
  /// 0 3px 8px rgba(0,0,0,0.15), 0 1px 1px rgba(0,0,0,0.16).
  List<BoxShadow> get switchThumbShadow => const [
        BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 3)),
        BoxShadow(color: Color(0x29000000), blurRadius: 1, offset: Offset(0, 1)),
      ];
}
