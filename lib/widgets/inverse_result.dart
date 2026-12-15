import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/app_tokens.dart';

/// A PIN tool's result in a style that sets it on an inverse card
/// ([AppComponents.inverseResult], Daylight): [child] gets the style's
/// theme in the other brightness — a dark card on a light page, a light
/// one on a dark page — text and icons included. Other styles: [child]
/// unchanged.
///
/// A style switch restyles the result in place: its subtree keeps its
/// state (a revealed PIN, a scroll) whether or not a theme wraps it, and
/// the inverse theme is built once per style, brightness and contrast
/// ([inverseThemeFor]), not on every build.
class InverseResult extends StatefulWidget {
  const InverseResult({super.key, required this.child});

  final Widget child;

  @override
  State<InverseResult> createState() => _InverseResultState();
}

class _InverseResultState extends State<InverseResult> {
  /// Moves [InverseResult.child]'s subtree, state and all, in and out of
  /// the inverse [Theme].
  final _subtree = GlobalKey(debugLabel: 'inverse_result');

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final child = KeyedSubtree(key: _subtree, child: widget.child);
    if (!t.components.inverseResult) return child;
    final theme =
        inverseThemeFor(t, highContrast: MediaQuery.highContrastOf(context));
    final cs = theme.colorScheme;
    return Theme(
      data: theme,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: cs.onSurface),
        child: IconTheme.merge(
          data: IconThemeData(color: cs.onSurface),
          child: child,
        ),
      ),
    );
  }
}

/// The style of [tokens] in the other brightness (and [highContrast]), as a
/// theme: built once per combination.
ThemeData inverseThemeFor(AppTokens tokens, {bool highContrast = false}) {
  final brightness =
      tokens.brightness == Brightness.dark ? Brightness.light : Brightness.dark;
  return _inverseThemes.putIfAbsent((tokens.style, brightness, highContrast),
      () {
    final theme =
        appTheme(brightness, highContrast: highContrast, style: tokens.style);
    // The card's own surface as an inverse card ([AppPalette.inverseCard]).
    final inverse = theme.extension<AppTokens>()!;
    return theme.copyWith(extensions: [
      inverse.copyWith(palette: inverse.palette.asInverse()),
    ]);
  });
}

final Map<(AppStyle, Brightness, bool), ThemeData> _inverseThemes = {};
