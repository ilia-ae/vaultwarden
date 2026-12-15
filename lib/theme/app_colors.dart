import 'package:flutter/material.dart';

import 'app_tokens.dart';

/// The app's accent: Apple's system blue, set explicitly (plan DUO-34)
/// instead of the tone Material derives from a seed colour. The design
/// system's accent rule: it marks the active top tab (its underline, and
/// the side rail's indicator that does the same job on wide windows) and
/// fills the Approve button. Everything else stays neutral: `appTheme`
/// makes Material's text, outlined and filled buttons, focused fields and
/// spinners neutral, and no other widget asks for `primary`.
///
/// Contrast, measured with the WCAG 2.x relative-luminance formula
/// (sRGB, 2026-12-12):
///
/// | pair                                       | ratio  | needs |
/// |--------------------------------------------|--------|-------|
/// | Approve label, white on #007AFF (light)    | 4.02:1 | 4.5   |
/// | Approve label, white on #0A84FF (dark)     | 3.65:1 | 4.5   |
/// | underline #007AFF on the light bar #F2F4FA | 3.65:1 | 3     |
/// | underline #0A84FF on the dark bar #12131A  | 5.08:1 | 3     |
/// | Increase Contrast, white on #0040DD (light)| 7.56:1 | 4.5   |
/// | Increase Contrast, black on #409CFF (dark) | 7.42:1 | 4.5   |
///
/// **Documented exception:** with the default contrast setting the
/// Approve label is below 4.5:1 (4.02 light, 3.65 dark). That is the
/// system's own filled-button pairing (white on systemBlue, as in UIKit's
/// `.borderedProminent`), kept on purpose so Approve looks like the
/// platform's primary action. The label is 14 pt medium, which is not
/// WCAG "large text" (that needs 18 pt, or 14 pt bold), so the 3:1 large-
/// text threshold does not cover it; it is an exception, not a pass. The
/// fill itself clears the 3:1 asked of non-text controls against the
/// card, and Approve is never the only cue: it is the labelled, filled one
/// of two labelled buttons. People who need
/// more contrast turn on Increase Contrast, and then the app switches to
/// Apple's accessible system-blue variants ([kAccentHighContrastLight],
/// [kAccentHighContrastDark]), which meet 4.5:1 with room to spare —
/// the same switch iOS makes for its own system colours.
const Color kAccentLight = Color(0xFF007AFF);

/// System blue in the dark appearance.
const Color kAccentDark = Color(0xFF0A84FF);

/// System blue under Increase Contrast, light appearance (white label
/// 7.56:1).
const Color kAccentHighContrastLight = Color(0xFF0040DD);

/// System blue under Increase Contrast, dark appearance. It is lighter than
/// [kAccentDark], so its label is black (7.42:1); white would be 2.83:1.
const Color kAccentHighContrastDark = Color(0xFF409CFF);

/// The accent for [brightness] (and Increase Contrast, [highContrast]).
Color accentFor(Brightness brightness, {bool highContrast = false}) =>
    switch ((brightness, highContrast)) {
      (Brightness.light, false) => kAccentLight,
      (Brightness.dark, false) => kAccentDark,
      (Brightness.light, true) => kAccentHighContrastLight,
      (Brightness.dark, true) => kAccentHighContrastDark,
    };

/// The label colour on an [accentFor] fill.
Color onAccentFor(Brightness brightness, {bool highContrast = false}) =>
    brightness == Brightness.dark && highContrast ? Colors.black : Colors.white;

/// Material's colour scheme for [palette]: the tonal scheme of its seed
/// (every neutral role Material derives keeps its tone), with the roles the
/// palette sets — accent, text, surfaces, outlines, danger — put in. For
/// Night Glass those roles are the seed's own tones (and the system blue
/// accent), so the result is exactly the scheme the app always had.
ColorScheme colorSchemeFor(AppPalette palette, Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: palette.seed,
    brightness: brightness,
    dynamicSchemeVariant: palette.schemeVariant,
  );
  final container = palette.surfaceContainer;
  return scheme.copyWith(
    primary: palette.accent,
    onPrimary: palette.onAccent,
    surface: palette.surface,
    onSurface: palette.textPrimary,
    onSurfaceVariant: palette.textSecondary,
    surfaceContainerHighest: palette.surfaceRaised,
    outline: palette.outline,
    outlineVariant: palette.outlineVariant,
    error: palette.danger,
    onError: palette.onDanger,
    surfaceContainerLowest: container,
    surfaceContainerLow: container,
    surfaceContainer: container,
    surfaceContainerHigh: container,
    surfaceTint: container == null ? null : Colors.transparent,
  );
}
