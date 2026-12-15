import 'package:flutter/material.dart';

import '../../layout/adaptive.dart';
import '../../layout/panes.dart';

/// Marks the cards of a PIN tool that show its RESULT. In the two-pane
/// tiers they get their own pane beside (or under) the inputs, so the
/// result stays in view while the inputs scroll; on a phone this widget is
/// just its [child], in place.
class PinResultSlot extends StatelessWidget {
  const PinResultSlot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Set by the PIN section in the two-pane tiers: what goes above and below
/// a tool's inputs in the inputs pane (the tool picker and notes, the
/// legacy-tools switch).
/// Marks a supporting card (settings, notes, explanations) that belongs in
/// the results pane on two-pane windows, under the [PinResultSlot] cards, so
/// the second pane is not left mostly empty. On compact windows it stays in
/// place in the single column. Transparent otherwise.
class PinSideSlot extends StatelessWidget {
  const PinSideSlot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class PinPaneScope extends InheritedWidget {
  const PinPaneScope({
    super.key,
    required this.layout,
    required this.header,
    required this.footer,
    required super.child,
  });

  final AdaptiveLayout layout;
  final Widget header;
  final Widget footer;

  static PinPaneScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PinPaneScope>();

  @override
  bool updateShouldNotify(PinPaneScope oldWidget) => true;
}

/// A PIN tool's cards, in the order a phone shows them.
///
/// Without a [PinPaneScope] this is exactly the column the tools always
/// were. With one (the two-pane tiers) the tool fills the window: its
/// inputs (with the section's header and footer) in one pane and its
/// [PinResultSlot] cards in the other — side by side in landscape (inputs
/// on the reading side's start, mirrored in RTL), inputs above the result
/// in portrait. Each pane scrolls on its own and keeps clear of the fold.
class PinColumns extends StatelessWidget {
  const PinColumns({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scope = PinPaneScope.maybeOf(context);
    if (scope == null || scope.layout.isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    final inputs = _pane(
      'pin_inputs',
      [
        scope.header,
        for (final c in children)
          if (c is! PinResultSlot && c is! PinSideSlot) c,
        scope.footer,
      ],
    );
    final results = _pane(
      'pin_results',
      [
        for (final c in children)
          if (c is PinResultSlot) c,
        for (final c in children)
          if (c is PinSideSlot) c,
      ],
    );
    final layout = scope.layout;
    if (layout.tier == LayoutTier.splitVertical &&
        Directionality.of(context) == TextDirection.rtl) {
      return SplitPanes(layout: layout, first: results, second: inputs);
    }
    return SplitPanes(layout: layout, first: inputs, second: results);
  }

  /// One pane's scroll view: the centred content column (≤ 560 pt), the
  /// pane's own safe-area insets, room for the top bar where it has one.
  static Widget _pane(String id, List<Widget> children) => Semantics(
        identifier: id,
        container: true,
        explicitChildNodes: true,
        child: Builder(
          builder: (context) {
            final padding = MediaQuery.paddingOf(context);
            return LayoutBuilder(
              builder: (context, constraints) {
                final sides =
                    centeredColumnInsets(constraints.maxWidth, padding);
                return SingleChildScrollView(
                  key: PageStorageKey<String>(id),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    sides.left,
                    padding.top + 8,
                    sides.right,
                    padding.bottom + 40,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                );
              },
            );
          },
        ),
      );
}
