// Rows of the Setup flow (DESIGN.md §9.3): server options (B18), two-step
// methods (B21), the certificate row and page (B18, B19). Rows never draw
// their box: put them in a SetupGroup (box on ground, ruled on page).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/ds.dart';
import '../kit/rows.dart' show RowChevron;
import '../kit/surface.dart';
import 'setup_frame.dart' show setupInset;

/// A tappable row: leading · title over subtitle · trailing, at least
/// [minHeight] tall; `controlPressed` while pressed, one VoiceOver node with
/// [identifier]. [onTap] null = inactive (40 %, not a button target).
class SetupRow extends StatelessWidget {
  const SetupRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.minHeight = DsSize.rowSettings,
    this.identifier,
    this.selected,
    this.semanticLabel,
    this.selectionHaptic = false,
    this.dimWhenInactive = true,
    this.padding,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double minHeight;
  final String? identifier;

  /// A choice row: announced as selected / not selected.
  final bool? selected;
  final String? semanticLabel;

  /// A selection haptic on tap (pickers, §3.8).
  final bool selectionHaptic;

  /// An inactive row fades to 40 % (methods this app cannot use).
  final bool dimWhenInactive;

  /// Defaults to the surface's inset ([setupInset]).
  final EdgeInsetsDirectional? padding;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    final tap = onTap;
    Widget content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: (padding ??
                EdgeInsetsDirectional.symmetric(
                    horizontal: setupInset(context)))
            .add(const EdgeInsets.symmetric(vertical: 6)),
        child: Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: DsSize.s12)],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, if (subtitle != null) subtitle!],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: DsSize.s8),
            trailing!
          ],
        ]),
      ),
    );
    if (tap == null && dimWhenInactive) {
      content = Opacity(opacity: Ds.disabledOpacity, child: content);
    }
    return Semantics(
      container: true,
      identifier: identifier,
      selected: selected,
      child: Pressable(
        onTap: tap == null
            ? null
            : () {
                if (selectionHaptic && selected != true) {
                  HapticFeedback.selectionClick();
                }
                tap();
              },
        enabled: tap != null,
        color: Colors.transparent,
        pressedColor: c.controlPressed,
        semanticLabel: semanticLabel,
        excludeChildSemantics: semanticLabel != null,
        child: content,
      ),
    );
  }
}

/// The trailing `checkmark` 17 `tint` of a chosen option (§5.16).
class SetupCheck extends StatelessWidget {
  const SetupCheck({super.key, required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 17,
        child: visible
            ? Glyph(AppGlyph.checkmark,
                size: 17, color: Ds.of(context).colors.tint, strokeWidth: 2)
            : null,
      );
}

/// The row chevron, re-exported for the Setup rows.
class SetupChevron extends StatelessWidget {
  const SetupChevron({super.key});

  @override
  Widget build(BuildContext context) => const RowChevron();
}
