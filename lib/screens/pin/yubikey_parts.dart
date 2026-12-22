// The pieces of the YubiKey page (DESIGN.md §9 B14) that are only drawing:
// the context box that heads the page, a value row ("PIV PIN ••••••••" with
// its eye and Copy), a plain label · value row, a text-action row ("Copy
// all as CSV…") and the footnotes under them. The state and the logic live
// in yubikey_view.dart.
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../ui/kit/controls.dart' show DsSpinner;
import '../../ui/kit/signal.dart' show GlyphTile;
import '../../ui/kit/surface.dart' show Pressable;
import '../../ui/pin/pin_kit.dart';
import 'pin24_engine.dart' show chunked, withVisibleSpaces;
import 'pin_widgets.dart' show PinNotice, PinNoticeKind, ltrIsolate;

/// Fixed-width mask of a hidden value: never as long as the value itself.
const String ykHiddenValue = '••••••••';

/// [row] built with the row padding of the group it sits in (16 in a box
/// on ground, none when ruled on page — PinGroup.rowPadding), which only the
/// context under the page's PinSurface knows.
class YkPadded extends StatelessWidget {
  const YkPadded(this.row, {super.key});

  final Widget Function(EdgeInsetsDirectional padding) row;

  @override
  Widget build(BuildContext context) => row(PinGroup.rowPadding(context));
}

/// A footnote under a box or a control (§5.14: `footnote` `label2`, 16 in
/// from the box edge, ≤ 2 lines). It carries no gap of its own: a PinBlock
/// puts 8 above it.
class YkFootnote extends StatelessWidget {
  const YkFootnote(this.text, {super.key, this.identifier});

  final String text;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final note = Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16),
      child: Text(text, style: ds.text.footnote.copyWith(color: ds.colors.label2)),
    );
    if (identifier == null) return note;
    return Semantics(identifier: identifier, container: true, child: note);
  }
}

/// A [PinNotice] (glyph + footnote) lined up with the footnotes: 16 in.
class YkNotice extends StatelessWidget {
  const YkNotice(this.text,
      {super.key, this.kind = PinNoticeKind.info, this.identifier});

  final String text;
  final PinNoticeKind kind;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final notice = Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16),
      child: PinNotice(text, kind: kind),
    );
    if (identifier == null) return notice;
    return Semantics(identifier: identifier, container: true, child: notice);
  }
}

/// B14 context box: glyph tile 36 `usbkey` · `headline` ("2 keys · Ledger
/// seed") · the serials in `monoData` `label2` (an LTR isolate), or a
/// prompt while there are none; under them why nothing is computed yet.
/// While a computation runs the tile turns into a spinner (no jump).
class YkContextBox extends StatelessWidget {
  const YkContextBox({
    super.key,
    required this.headline,
    this.serials,
    this.prompt,
    this.status,
    this.busy = false,
    this.busyLabel,
  });

  final String headline;

  /// The serials, " · " apart; null shows [prompt] instead.
  final String? serials;
  final String? prompt;

  /// Why there are no values (a notice), or null.
  final Widget? status;
  final bool busy;
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final onPage = PinSurface.onPageOf(context);
    final tile = busy
        ? Semantics(
            identifier: 'yk_busy',
            label: busyLabel,
            liveRegion: true,
            child: const SizedBox.square(
              dimension: DsPinSize.toolTile,
              child: Center(child: DsSpinner()),
            ),
          )
        : const GlyphTile(AppGlyph.usbkey, size: DsPinSize.toolTile);
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(headline, style: ds.text.headline.copyWith(color: c.label)),
        if (serials != null)
          Text(ltrIsolate(serials!),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ds.text.monoData.copyWith(color: c.label2))
        else if (prompt != null)
          Text(prompt!, style: ds.text.subhead.copyWith(color: c.label2)),
        if (status != null) ...[
          const SizedBox(height: DsSize.s4),
          status!,
        ],
      ],
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DsPinYkSize.context),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(
            horizontal: onPage ? 0 : DsPinYkSize.contextPad,
            vertical: DsSize.s12),
        child: Row(children: [
          tile,
          const SizedBox(width: DsSize.s12),
          Expanded(child: text),
        ]),
      ),
    );
    return Semantics(
      identifier: 'yk_context',
      container: true,
      explicitChildNodes: true,
      child: PinGroup(children: [row]),
    );
  }
}

/// A row that only states something (§5.16 look of a value row without the
/// chevron): `body` label · `body` `label2` value. "PIV (PIN, PUK) · Always".
class YkStaticRow extends StatelessWidget {
  const YkStaticRow(
      {super.key, required this.label, required this.value, this.identifier});

  final String label;
  final String value;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      identifier: identifier,
      container: true,
      label: '$label, $value',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DsSize.rowSettings),
        child: Padding(
          padding: PinGroup.rowPadding(context)
              .add(const EdgeInsets.symmetric(vertical: 10)),
          // The value never takes more than half: the label keeps room.
          child: Row(children: [
            Expanded(
              child: Text(label, style: ds.text.body.copyWith(color: c.label)),
            ),
            const SizedBox(width: DsSize.s8),
            Flexible(
              child: Text(value,
                  textAlign: TextAlign.end,
                  style: ds.text.body.copyWith(color: c.label2)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A row that is one action, its label in `tint` (B14 "Copy all as CSV…").
class YkActionRow extends StatelessWidget {
  const YkActionRow(
      {super.key, required this.label, required this.onTap, this.identifier});

  final String label;
  final VoidCallback? onTap;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      identifier: identifier,
      container: true,
      child: Pressable(
        onTap: onTap,
        pressedColor: c.controlPressed,
        semanticLabel: label,
        excludeChildSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DsSize.rowSettings),
          child: Padding(
            padding: PinGroup.rowPadding(context)
                .add(const EdgeInsets.symmetric(vertical: 10)),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(label, style: ds.text.body.copyWith(color: c.tint)),
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon-only Copy (`doc.on.doc` 20 `label2` in a 44 hit area), named
/// for VoiceOver ("Copy PIV PIN"). Disabled: faded and not tappable.
class YkCopyButton extends StatelessWidget {
  const YkCopyButton(
      {super.key, required this.label, required this.onPressed, this.identifier});

  final String label;
  final VoidCallback? onPressed;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    Widget glyph = Glyph(AppGlyph.docOnDoc, size: 20, color: c.label2);
    if (onPressed == null) {
      glyph = Opacity(opacity: Ds.disabledOpacity, child: glyph);
    }
    final button = Pressable(
      onTap: onPressed,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: SizedBox.square(
          dimension: DsSize.hit, child: Center(child: glyph)),
    );
    if (identifier == null) return button;
    return Semantics(identifier: identifier, child: button);
  }
}

/// One value of a key (B14 rows): its name ("PIV PIN") over the field
/// number and name the CSV and the password manager use ("00 piv.pin") and
/// where it came from; the value hidden as "••••••••" (no length leak), the
/// eye and Copy. Shown, the value appears under the name in groups of four
/// (LTR) with its sha256_6 checksum. Problems (red) and warnings (orange)
/// follow; Copy is off while a value has a problem.
class YkValueRow extends StatelessWidget {
  const YkValueRow({
    super.key,
    required this.id,
    required this.name,
    required this.fieldId,
    required this.origin,
    required this.value,
    required this.shown,
    required this.onToggle,
    required this.onCopy,
    this.sha,
    this.problems = const [],
    this.warnings = const [],
    this.copied = false,
  });

  /// `<serial>_<field>`: the row is `yk_row_<id>`, its parts `yk_value_`,
  /// `yk_reveal_`, `yk_copy_`, `yk_sha_`, `yk_problem_`, `yk_warning_<id>`.
  final String id;
  final String name;
  final String fieldId;
  final String origin;
  final String value;
  final bool shown;
  final VoidCallback onToggle;
  final VoidCallback? onCopy;
  final String? sha;
  final List<String> problems;
  final List<String> warnings;

  /// Just copied: "Copied · clears in 60 s" under the row.
  final bool copied;

  /// The eye and Copy at the end of the first line.
  static const double _buttons = 2 * DsSize.hit;

  /// The name keeps at least this much room next to the hidden dots;
  /// otherwise the dots move under it, where a shown value goes.
  static const double _minName = 120;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final valueStyle =
        ds.text.monoData.copyWith(color: problems.isEmpty ? c.label : c.danger);
    final hiddenStyle = ds.text.monoData.copyWith(color: c.label2);
    return LayoutBuilder(builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      final dots = (TextPainter(
        text: TextSpan(text: ykHiddenValue, style: hiddenStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout())
          .width;
      final pad = PinGroup.rowPadding(context);
      final inner = box.maxWidth - pad.horizontal;
      final inline = inner - _buttons - DsSize.s8 - dots >= _minName;

      Widget hidden() => Semantics(
            identifier: 'yk_value_$id',
            label: l.pinYkValueHidden,
            excludeSemantics: true,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(ykHiddenValue, softWrap: false, style: hiddenStyle),
            ),
          );

      final nameText =
          Text(name, style: ds.text.body.copyWith(color: c.label));
      final head = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DsSize.rowSettings),
        child: Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: DsSize.s8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // B14: name · "••••••••" on the first line.
                  if (inline && !shown)
                    Row(children: [
                      Expanded(child: nameText),
                      const SizedBox(width: DsSize.s8),
                      hidden(),
                    ])
                  else
                    nameText,
                  const SizedBox(height: DsPinYkSize.metaGap),
                  // Number and name (as the password manager's field is
                  // called) at the start, origin at the end, at least 8
                  // apart (in RTL too); when narrow the origin moves to its
                  // own line.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: DsSize.s8,
                    runSpacing: 2,
                    children: [
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(fieldId,
                            style:
                                ds.text.monoDataRow.copyWith(color: c.label2)),
                      ),
                      Text(origin,
                          style: ds.text.footnote.copyWith(color: c.label2)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          PinEyeToggle(
            shown: shown,
            onPressed: onToggle,
            showLabel: l.pinShowField(name),
            hideLabel: l.pinHideField(name),
            identifier: 'yk_reveal_$id',
          ),
          YkCopyButton(
            label: l.pinCopyField(name),
            onPressed: onCopy,
            identifier: 'yk_copy_$id',
          ),
        ]),
      );

      final below = <Widget>[
        if (shown) ...[
          Semantics(
            identifier: 'yk_value_$id',
            container: true,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.centerLeft,
                // Groups of four: a long value wraps between groups, never
                // inside one.
                child: Wrap(
                  spacing: DsPinYkSize.groupGap,
                  runSpacing: 2,
                  children: [
                    for (final chunk in chunked(value, 4))
                      Text(withVisibleSpaces(chunk),
                          softWrap: false, style: valueStyle),
                  ],
                ),
              ),
            ),
          ),
          if (sha != null)
            Semantics(
              identifier: 'yk_sha_$id',
              container: true,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('sha256_6: $sha',
                      style: ds.text.monoDataRow.copyWith(color: c.label2)),
                ),
              ),
            ),
        ] else if (!inline)
          Align(alignment: AlignmentDirectional.centerStart, child: hidden()),
        if (problems.isNotEmpty)
          Semantics(
            identifier: 'yk_problem_$id',
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in problems)
                  PinNotice(p, kind: PinNoticeKind.error),
              ],
            ),
          ),
        if (warnings.isNotEmpty)
          Semantics(
            identifier: 'yk_warning_$id',
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final w in warnings)
                  PinNotice(w, kind: PinNoticeKind.warning),
              ],
            ),
          ),
        if (copied) PinNotice(l.pinCopiedClears, kind: PinNoticeKind.ok),
      ];

      return Semantics(
        identifier: 'yk_row_$id',
        container: true,
        explicitChildNodes: true,
        child: Padding(
          padding: pad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              if (below.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: DsSize.s12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < below.length; i++) ...[
                        if (i > 0) const SizedBox(height: DsSize.s4),
                        below[i],
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }
}
