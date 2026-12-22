// The pieces of the PIN 24 page (DESIGN.md §9 B13, §5.3, §5.16, §5.26) that
// the shared kit does not have: the banner with actions under its text, the
// plate's value, the Output row, the full-password row and the engine-check
// row. Values come in as parameters; every visual value from the tokens.
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../ui/kit/controls.dart';
import '../../ui/kit/signal.dart';
import '../../ui/kit/surface.dart';
import '../../ui/pin/pin_kit.dart';
import 'pin24_engine.dart' show chunked, withVisibleSpaces;

/// A banner on ground (§5.3): caution (`cautionWash` + caution tile, the
/// "Recovery only" banner) or info (`page` + neutral `info.circle` tile).
/// [trailing] sits after the text (a short "Why"); [actions] go on a line
/// of their own under it, at the end, so a long label never squeezes the
/// text (first run: "Why" and "I understand").
class Pin24Banner extends StatelessWidget {
  const Pin24Banner({
    super.key,
    required this.text,
    this.kind = BannerKind.caution,
    this.trailing,
    this.actions = const [],
  });

  final String text;

  /// [BannerKind.caution] or [BannerKind.info].
  final BannerKind kind;
  final Widget? trailing;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => PinBannerBox(
      text: text, kind: kind, trailing: trailing, actions: actions);
}

/// A text action on a banner ("Why"): `subhead` 600 in `label` (R14: no
/// tint on washes), 44 hit, named for VoiceOver by [semanticLabel].
class Pin24BannerAction extends StatelessWidget {
  const Pin24BannerAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.identifier,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final button = Pressable(
      onTap: onPressed,
      semanticLabel: semanticLabel ?? label,
      excludeChildSemantics: true,
      child: ConstrainedBox(
        constraints:
            const BoxConstraints(minWidth: DsSize.hit, minHeight: DsSize.hit),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DsSize.s4),
          child: Center(
            widthFactor: 1,
            child: Text(label,
                style: ds.text.subheadStrong.copyWith(color: ds.colors.label)),
          ),
        ),
      ),
    );
    if (identifier == null) return button;
    return Semantics(identifier: identifier, container: true, child: button);
  }
}

/// Row 2 of the plate while there is no result: what is missing, "Deriving…"
/// or an error, in the reading direction of the page (the plate lays its
/// value out left-to-right).
class Pin24PlateMessage extends StatelessWidget {
  const Pin24PlateMessage({
    super.key,
    required this.direction,
    this.text,
    this.busy = false,
    this.child,
  });

  /// The page's own direction (the plate's value box is LTR).
  final TextDirection direction;
  final String? text;
  final bool busy;

  /// Replaces [text] (an error notice).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final shown = child ??
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (busy) ...[
            const DsSpinner(size: 17),
            const SizedBox(width: DsSize.s8),
          ],
          Flexible(
            child: Text(text ?? '',
                style: ds.text.body.copyWith(color: c.label2)),
          ),
        ]);
    return Directionality(
      textDirection: direction,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DsSize.hit),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: shown,
        ),
      ),
    );
  }
}

/// The derived value on the plate (§5.26 row 2): a PIN in groups of four
/// (`monoPin`, `monoPinSpread` on page) or the 20-character password
/// (`monoPhrase` 22, spaces shown as ␣), "•" per character while [hidden]
/// (`label2`). Lines of two (PIN) or three (password) groups, each scaled
/// down to fit rather than cut. A tap copies ([onTap]; the Copy button is
/// the accessible way).
class Pin24ResultValue extends StatelessWidget {
  const Pin24ResultValue({
    super.key,
    required this.value,
    required this.password,
    required this.hidden,
    this.onTap,
  });

  final String value;
  final bool password;
  final bool hidden;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final onPage = PinSurface.onPageOf(context);
    final base = password
        ? ds.text.monoPhrase(DsPin24Size.passwordSize)
        : (onPage ? ds.text.monoPinSpread : ds.text.monoPin);
    final style = base.copyWith(color: hidden ? c.label2 : c.label);
    final text = password ? withVisibleSpaces(value) : value;
    final groups = [
      for (final g in chunked(text, 4)) hidden ? '•' * g.length : g,
    ];
    final perLine = password ? 3 : 2;
    final lines = <Widget>[
      for (var i = 0; i < groups.length; i += perLine)
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var j = i; j < i + perLine && j < groups.length; j++) ...[
              if (j > i) const SizedBox(width: DsSize.s12),
              Text(groups[j], maxLines: 1, softWrap: false, style: style),
            ],
          ]),
        ),
    ];
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DsSize.hit),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: lines,
      ),
    );
    if (onTap == null) return content;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
      child: content,
    );
  }
}

/// The Output row of the Mode box (B13: row 52, label · segmented 168).
/// With large text the segmented control goes under the label.
class Pin24SegmentRow extends StatelessWidget {
  const Pin24SegmentRow({
    super.key,
    required this.label,
    required this.control,
  });

  final String label;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final pad = PinGroup.rowPadding(context);
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    // The segmented control names itself for VoiceOver.
    final title = ExcludeSemantics(
      child: Text(label, style: ds.text.body.copyWith(color: ds.colors.label)),
    );
    if (big) {
      return Padding(
        padding: pad.add(const EdgeInsets.symmetric(vertical: DsSize.s8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [title, const SizedBox(height: DsSize.s4), control],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DsPin24Size.segmentRow),
      child: Padding(
        padding: pad,
        child: Row(children: [
          Expanded(child: title),
          const SizedBox(width: DsSize.s8),
          SizedBox(width: DsPin24Size.segmentWidth, child: control),
        ]),
      ),
    );
  }
}

/// The full derived password under its switch (PIN mode): the 20 characters
/// with ␣ for spaces, Copy, and what the PIN is of it.
class Pin24FullPasswordRow extends StatelessWidget {
  const Pin24FullPasswordRow({
    super.key,
    required this.password,
    required this.length,
    required this.onCopy,
  });

  final String password;
  final int length;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    return Padding(
      padding: PinGroup.rowPadding(context)
          .add(const EdgeInsets.symmetric(vertical: DsSize.s8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The password and Copy share the line while they fit; with
          // large text Copy goes under it.
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: DsSize.s8,
            overflowSpacing: DsSize.s8,
            children: [
            SizedBox(
              child: Semantics(
                identifier: 'pin24_full_password',
                container: true,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(withVisibleSpaces(password),
                        maxLines: 1,
                        softWrap: false,
                        style: ds.text.monoData.copyWith(color: c.label)),
                  ),
                ),
              ),
            ),
            DsButton.inline(
              label: l.pinCopy,
              semanticLabel: l.pin24CopyFull,
              semanticsIdentifier: 'pin24_copy_full',
              onPressed: onCopy,
            ),
          ]),
          Text(l.pin24FullCaptionShort(length),
              style: ds.text.footnote.copyWith(color: c.label2)),
        ],
      ),
    );
  }
}

/// "Check engine" in the LEARN group: an action row (`tint` label) that
/// replays the official vectors in place and keeps the outcome under its
/// label (`success` / `danger` with a glyph).
class Pin24CheckRow extends StatelessWidget {
  const Pin24CheckRow({
    super.key,
    required this.label,
    required this.running,
    required this.onTap,
    this.result,
    this.ok = false,
  });

  final String label;
  final bool running;
  final VoidCallback onTap;
  final String? result;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final tone = ok ? c.success : c.danger;
    return Semantics(
      identifier: 'pin24_selftest',
      container: true,
      child: Pressable(
        onTap: running ? null : onTap,
        color: Colors.transparent,
        pressedColor: c.controlPressed,
        semanticLabel: [label, if (result != null) result!].join(', '),
        excludeChildSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DsSize.rowSettings),
          child: Padding(
            padding: PinGroup.rowPadding(context)
                .add(const EdgeInsets.symmetric(vertical: 10)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(label,
                        style: ds.text.body.copyWith(color: c.tint)),
                  ),
                  if (running) const DsSpinner(size: 17),
                ]),
                if (result != null) ...[
                  const SizedBox(height: DsSize.s4),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Glyph(ok ? AppGlyph.circleCheck : AppGlyph.octagonX,
                          size: 14, color: tone),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(result!,
                          style: ds.text.footnoteStrong.copyWith(color: tone)),
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A footnote inside a block (`footnote` `label2`, inset 16 like a section
/// footer), e.g. "The seed stays in memory…".
class Pin24Footnote extends StatelessWidget {
  const Pin24Footnote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16),
      child: Text(text, style: ds.text.footnote.copyWith(color: ds.colors.label2)),
    );
  }
}

/// The seed header's trailing "24 words ✓" (`footnote` 600 `success` and a
/// `checkmark` glyph — never the ✓ character), read as the full status.
class Pin24WordsOk extends StatelessWidget {
  const Pin24WordsOk({super.key, required this.text, required this.semanticLabel});

  final String text;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      identifier: 'pin24_seed_ok',
      container: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(text, style: ds.text.footnoteStrong.copyWith(color: c.success)),
        const SizedBox(width: DsSize.s4),
        Glyph(AppGlyph.checkmark, size: 13, color: c.success, strokeWidth: 2.25),
      ]),
    );
  }
}
