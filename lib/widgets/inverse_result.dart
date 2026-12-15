import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/app_tokens.dart';

/// A PIN tool's result in a style that sets it on an inverse card
/// ([AppComponents.inverseResult], Daylight): [child] gets the style's
/// theme in the other brightness — a dark card on a light page, a light
/// one on a dark page — text and icons included. Other styles: [child]
/// unchanged.
class InverseResult extends StatelessWidget {
  const InverseResult({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    if (!t.components.inverseResult) return child;
    final theme = appTheme(
      t.brightness == Brightness.dark ? Brightness.light : Brightness.dark,
      highContrast: MediaQuery.highContrastOf(context),
      style: t.style,
    );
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
