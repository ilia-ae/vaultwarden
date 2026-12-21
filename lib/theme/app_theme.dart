import 'package:flutter/material.dart';

import '../glass.dart' show systemOverlayStyleFor;
import 'app_tokens.dart';
import 'ds.dart';

/// Floating, rounded, dark translucent SnackBar — same in light and dark so the
/// default Material 3 light bar never jars against the dark theme.
SnackBarThemeData _snackBarTheme(AppTokens t) => SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(t.shapes.snackBar)),
      ),
      backgroundColor: t.palette.snackBar,
      contentTextStyle:
          TextStyle(color: t.palette.onSnackBar, fontSize: t.text.body),
      elevation: t.elevation.snackBar,
      insetPadding: t.density.snackBarInset,
    );

/// Dialogs in a flat style ([AppChrome.glass] off): the overlay corner in
/// the style's geometry (Console's barely rounded 6, Daylight's 28), the
/// opaque card surface, and the chrome's hairline as their edge. Glass
/// (Night Glass) keeps Material's own dialogs, as before the styles.
DialogThemeData? _dialogTheme(AppTokens t) {
  if (t.chrome.glass) return null;
  final edge = t.chrome.flatEdge;
  return DialogThemeData(
    shape: t.shapes.rounded(
      t.shapes.overlay,
      side: edge == null ? BorderSide.none : BorderSide(color: edge),
    ),
    backgroundColor: t.palette.cardOpaque,
    surfaceTintColor: Colors.transparent,
  );
}

/// The app's theme for [brightness] in [style]. One definition for the light
/// and dark variants (and for widget tests that need the real dialog, snack
/// bar and app bar styling), built from the style's tokens ([tokensFor]),
/// which it carries as a theme extension ([AppTokens.of]).
///
/// The accent is the style's ([AppPalette.accent]; Night Glass: the system
/// blue, plan DUO-34);
/// [highContrast] picks its Increase Contrast variant (MaterialApp's
/// high-contrast themes).
///
/// The accent rule: the blue is only for the active top tab's underline
/// (and the side rail's indicator, which does the same job) and Approve,
/// which sets it itself ([requestDecisionButtons]) — plus, from the
/// mockups, the selected request's frame and tile in a two-pane list and
/// Night Glass's folded PIN result frame. Material would put
/// `primary` on every text, outlined and filled button, on a focused
/// field's border and label and on spinners, so those defaults are neutral
/// here. Blue text would also miss 4.5:1 on the dialog surface (#007AFF on
/// #E6E8EE is 3.28:1, #0A84FF on #272A2F is 3.95:1).
ThemeData appTheme(
  Brightness brightness, {
  bool highContrast = false,
  AppStyle style = AppStyle.nightGlass,
}) {
  final tokens = tokensFor(style, brightness, highContrast: highContrast);
  final cs = tokens.colorScheme;
  final focusedSide = BorderSide(color: cs.onSurface, width: 2);
  final filled = tokens.components.filledFields;
  InputBorder filledBorder(BorderSide side) => UnderlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.shapes.control),
        borderSide: side,
      );
  // Pill: Material's own stadium (null); rect: the style's corner.
  final buttonShape = tokens.shapes.buttonBorder(tokens.components.buttons);
  final theme = ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    // The AppBackground scene shows through every screen.
    scaffoldBackgroundColor: Colors.transparent,
    fontFamily: tokens.text.uiFamily,
    extensions: [tokens, Ds.resolve(brightness, highContrast: highContrast)],
    snackBarTheme: _snackBarTheme(tokens),
    dialogTheme: _dialogTheme(tokens),
    // A transparent AppBar would otherwise pick light icons (it reads
    // its see-through colour as dark): white on the light scene.
    appBarTheme: AppBarTheme(
      systemOverlayStyle: systemOverlayStyleFor(brightness),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: cs.onSurface,
        shape: buttonShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: cs.onSurface,
        shape: buttonShape,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: cs.onSurface,
        foregroundColor: cs.surface,
        shape: buttonShape,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: cs.onSurfaceVariant,
    ),
    inputDecorationTheme: InputDecorationTheme(
      // Every app field is outlined with the default radius; a field with
      // its own shape sets its own focusedBorder (PinTextField). A style
      // with filled fields (Daylight) draws soft boxes with the label
      // inside (Material's filled field), an underline when focused, and —
      // under Increase Contrast — a visible edge at rest.
      filled: filled ? true : null,
      fillColor: filled
          ? tokens.palette.fieldFill ?? cs.surfaceContainerHighest
          : null,
      enabledBorder: filled
          ? filledBorder(highContrast
              ? BorderSide(color: tokens.palette.hairlineHighContrast)
              : BorderSide.none)
          : null,
      border: filled ? filledBorder(BorderSide.none) : null,
      focusedBorder: filled
          ? filledBorder(focusedSide)
          : OutlineInputBorder(borderSide: focusedSide),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.error)
              ? cs.error
              : states.contains(WidgetState.focused)
                  ? cs.onSurface
                  : cs.onSurfaceVariant,
        ),
      ),
    ),
  );
  // A style with a larger type scale (Daylight) moves Material's text
  // geometry with it (every script's: English-like, dense, tall); 0 keeps
  // Material's own sizes.
  final delta = tokens.text.materialDelta;
  if (delta == 0) return theme;
  return theme.copyWith(
    typography: Typography.material2021(
      platform: theme.platform,
      colorScheme: cs,
      englishLike: Typography.englishLike2021.apply(fontSizeDelta: delta),
      dense: Typography.dense2021.apply(fontSizeDelta: delta),
      tall: Typography.tall2021.apply(fontSizeDelta: delta),
    ),
  );
}
