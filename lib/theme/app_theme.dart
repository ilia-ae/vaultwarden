import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'ds.dart';

/// Status-bar style for a theme [brightness]: dark icons and text on the
/// light theme, light ones on the dark theme, over a transparent bar (the
/// ground shows through). Status bar only, like AppBar's own default, so the
/// system navigation bar keeps its platform handling.
SystemUiOverlayStyle systemOverlayStyleFor(Brightness brightness) =>
    brightness == Brightness.dark
        ? const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            // Android: icon colour; iOS: the bar's background brightness.
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          )
        : const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
          );

/// Material's colour roles from the design's (DESIGN.md §3.1), for what
/// Material still draws itself: text selection, the selection handles and
/// a few framework defaults. The app's own widgets read [Ds.of] directly.
ColorScheme _colorScheme(Ds ds) {
  final c = ds.colors;
  return ColorScheme(
    brightness: ds.brightness,
    primary: c.tint,
    onPrimary: c.onApprove,
    secondary: c.tint,
    onSecondary: c.onApprove,
    error: c.danger,
    onError: c.onBadge,
    surface: c.page,
    onSurface: c.label,
    onSurfaceVariant: c.label2,
    surfaceContainerHighest: c.control,
    outline: c.separator,
    outlineVariant: c.separator,
    shadow: c.scrim,
    scrim: c.scrim,
  );
}

/// The app's theme for [brightness]: the "Cover & Signal" tokens ([Ds],
/// DESIGN.md §3) as a theme extension, with Material's own defaults
/// following them. [highContrast] picks the Increase Contrast tokens
/// (MaterialApp's high-contrast themes).
///
/// The accent rule: the blue is for the tint and Approve, which the kit
/// sets itself. Material would put `primary` on its own buttons, a focused
/// field and spinners; the app draws none of them, and the kit's fields
/// draw their own fill and focus ring (§5.17), so the theme adds no
/// outline, underline or fill of its own.
ThemeData appTheme(Brightness brightness, {bool highContrast = false}) {
  final ds = Ds.resolve(brightness, highContrast: highContrast);
  final cs = _colorScheme(ds);
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    // Screens draw their own ground (AppBackground under every route).
    scaffoldBackgroundColor: Colors.transparent,
    extensions: [ds],
    // A transparent AppBar would otherwise pick light icons (it reads its
    // see-through colour as dark): white on the light ground.
    appBarTheme: AppBarTheme(
      systemOverlayStyle: systemOverlayStyleFor(brightness),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
    ),
  );
}
