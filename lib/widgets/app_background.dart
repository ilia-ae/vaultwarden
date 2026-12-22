// The scene under every route (plan RD-37): the flat `ground` colour of
// DESIGN.md §3.1 — no glows, no grain. Screens draw their own ground and
// page; this only shows where a route leaves the window bare.
import 'package:flutter/widgets.dart';

import '../theme/ds.dart';

class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: Ds.of(context).colors.ground, child: child);
}

/// The reach of the old scene's glows (kept for the old tests until they
/// are deleted with the three-style theme).
@visibleForTesting
double glowReach(Size size) => size.shortestSide;
